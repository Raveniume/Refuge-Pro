package com.refuge.next.flutter

import android.content.Context
import android.graphics.Bitmap
import android.opengl.EGL14.*
import android.opengl.GLES30.*
import android.opengl.GLUtils
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import com.refuge.next.data.HoloMesh
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min

/** One GL context per open preview. Flutter owns all gestures and compositing. */
internal class ShipSurface(private val context: Context, private val registry: TextureRegistry) {
    private val thread = HandlerThread("Ship preview").apply { start() }
    private val worker = Handler(thread.looper)
    private val main = Handler(context.mainLooper)
    private var texture: TextureRegistry.SurfaceTextureEntry? = null
    private var renderer: Scene? = null
    @Volatile private var generation = 0
    fun open(id: Int, color: Int, aspect: Float, result: MethodChannel.Result) {
        close()
        val ticket = generation
        val entry = registry.createSurfaceTexture()
        texture = entry
        val size = if (context.getSystemService(android.app.ActivityManager::class.java).isLowRamDevice) 960 else 1536
        entry.surfaceTexture().setDefaultBufferSize(size,size)
        HoloMesh.load(context,id).whenComplete { model, failure ->
            main.post {
                if (ticket != generation || failure != null) {
                    if (ticket == generation) close()
                    result.error("preview","暂时无法载入模型",null)
                    return@post
                }
                val surface = Surface(entry.surfaceTexture())
                worker.post {
                    try {
                        check(ticket == generation)
                        val scene = Scene()
                        renderer = scene
                        scene.init(surface, size, model, color)
                        scene.render(if (aspect > 1f) 1.5708f else 2.29f, if (aspect > 1f) .20f else .57f, 1f, aspect)
                        result.success(entry.id())
                        // Late textures update the current angle without blocking first interaction.
                        model.paint.forEachIndexed { index, future ->
                            future.thenAccept { bitmap ->
                                if (bitmap != null && ticket == generation) worker.post {
                                    if (ticket == generation && scene === renderer) scene.replacePaint(index,bitmap)
                                }
                            }
                        }
                    } catch (e: Exception) {
                        main.post { if (ticket == generation) close() }
                        result.error("preview","暂时无法载入模型",null)
                    } finally { surface.release() }
                }
            }
        }
    }

    private var frame: Runnable? = null
    fun rotate(id: Long, yaw: Float, pitch: Float, zoom: Float, aspect: Float) {
        if (texture?.id() != id) return
        frame?.let { worker.removeCallbacks(it) }
        frame = Runnable { renderer?.render(yaw,pitch,zoom,aspect) }.also { worker.post(it) }
    }

    fun close(id: Long? = null) {
        val old = texture ?: return
        if (id != null && id != old.id()) return
        generation++
        texture = null
        frame?.let { worker.removeCallbacks(it) }
        worker.post {
            renderer?.close()
            renderer = null
            main.post { old.release() }
        }
    }
    fun dispose() { close(); thread.quitSafely() }
}

private class Scene {
    private val display = eglGetDisplay(EGL_DEFAULT_DISPLAY)
    private var ctx = EGL_NO_CONTEXT
    private var target = EGL_NO_SURFACE
    private var program = 0
    private var count = 0
    private var fit = 1f
    private var profileHeight = 1f
    private var profileWidth = 1f
    private val names = IntArray(2)
    fun init(surface: Surface, size: Int, model: HoloMesh.Model, color: Int) {
        check(eglInitialize(display,null,0,null,0))
        val configs = arrayOfNulls<android.opengl.EGLConfig>(1)
        val attrs = intArrayOf(EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,
            EGL_DEPTH_SIZE,24,EGL_RENDERABLE_TYPE,0x40,EGL_SURFACE_TYPE,EGL_WINDOW_BIT,EGL_NONE)
        check(eglChooseConfig(display,attrs,0,configs,0,1,IntArray(1),0) && configs[0]!=null)
        ctx = eglCreateContext(display,configs[0],EGL_NO_CONTEXT,intArrayOf(EGL_CONTEXT_CLIENT_VERSION,3,EGL_NONE),0)
        target = eglCreateWindowSurface(display,configs[0],surface,intArrayOf(EGL_NONE),0)
        check(eglMakeCurrent(display,target,target,ctx))
        glViewport(0,0,size,size)
        glEnable(GL_DEPTH_TEST)
        glClearColor(0f,0f,0f,0f)
        program = glCreateProgram()
        for ((type,source) in listOf(GL_VERTEX_SHADER to VERT, GL_FRAGMENT_SHADER to FRAG)) {
            val shader = glCreateShader(type)
            glShaderSource(shader,source)
            glCompileShader(shader)
            val ok = IntArray(1)
            glGetShaderiv(shader,GL_COMPILE_STATUS,ok,0)
            check(ok[0]==1) { glGetShaderInfoLog(shader) }
            glAttachShader(program,shader)
            glDeleteShader(shader)
        }
        glLinkProgram(program)
        val ok = IntArray(1)
        glGetProgramiv(program,GL_LINK_STATUS,ok,0)
        check(ok[0]==1)
        glUseProgram(program)
        val geo = model.geometry
        val buffers = IntArray(2)
        glGenBuffers(2,buffers,0)
        glBindBuffer(GL_ARRAY_BUFFER,buffers[0])
        glBufferData(GL_ARRAY_BUFFER,geo.vertices.remaining(),geo.vertices,GL_STATIC_DRAW)
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,buffers[1])
        glBufferData(GL_ELEMENT_ARRAY_BUFFER,geo.indices.remaining(),geo.indices,GL_STATIC_DRAW)
        count = geo.indices.remaining()/4
        val stride = if (geo.packed) 10 else 20
        if (geo.packed) {
            glVertexAttribPointer(0,3,GL_SHORT,true,stride,0)
            glVertexAttribPointer(1,3,GL_BYTE,true,stride,6)
            glVertexAttribPointer(2,1,GL_UNSIGNED_BYTE,true,stride,9)
        } else {
            glVertexAttribPointer(0,3,GL_FLOAT,false,stride,0)
            glVertexAttribPointer(1,3,GL_BYTE,true,stride,12)
            glVertexAttribPointer(2,3,GL_UNSIGNED_BYTE,true,stride,16)
        }
        glUniform1f(loc("packedMesh"), if (geo.packed) 1f else 0f)
        for (i in 0..2) glEnableVertexAttribArray(i)
        val lo = FloatArray(3) { 1f }
        val hi = FloatArray(3) { -1f }
        var radius2 = 0f
        for (i in 0 until geo.vertices.limit() step stride) {
            var distance2 = 0f
            for (j in 0..2) {
                val v = if (geo.packed) geo.vertices.getShort(i+2*j)/64000f else geo.vertices.getFloat(i+4*j)
                distance2 += v*v
                lo[j] = min(lo[j],v); hi[j] = max(hi[j],v)
            }
            radius2 = max(radius2,distance2)
        }
        profileHeight = hi[1] - lo[1]
        profileWidth = hi[0] - lo[0]
        fit = min(1f, .52f / kotlin.math.sqrt(radius2))
        glUniform3fv(loc("lower"),1,lo,0)
        glUniform3fv(loc("span"),1,FloatArray(3){max(.001f,hi[it]-lo[it])},0)
        glUniform3f(loc("base"),(color shr 16 and 255)/255f,(color shr 8 and 255)/255f,(color and 255)/255f)
        glUniform1f(loc("baked"),if (geo.baked) 1f else 0f)
        glGenTextures(2,names,0)
        model.paint.indices.forEach { index ->
            glActiveTexture(GL_TEXTURE0+index)
            glBindTexture(GL_TEXTURE_2D,names[index])
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR_MIPMAP_LINEAR)
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR)
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE)
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE)
            glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA,1,1,0,GL_RGBA,GL_UNSIGNED_BYTE,ByteBuffer.allocateDirect(4))
            glGenerateMipmap(GL_TEXTURE_2D)
            glUniform1i(loc(if (index==0) "plan" else "profile"),index)
        }
        check(glGetError()==GL_NO_ERROR)
    }
    private fun loc(name: String) = glGetUniformLocation(program,name)
    fun replacePaint(index: Int, bitmap: Bitmap) {
        glActiveTexture(GL_TEXTURE0+index)
        glBindTexture(GL_TEXTURE_2D,names[index])
        GLUtils.texImage2D(GL_TEXTURE_2D,0,bitmap,0)
        glGenerateMipmap(GL_TEXTURE_2D)
        draw()
    }
    fun render(yaw: Float,pitch: Float,zoom: Float,aspect: Float) {
        // Match the displayed viewport. Keep the same GPU surface throughout
        // rotation, including intermediate aspect ratios and zoomed gestures.
        val height = .981f * profileHeight + .199f * profileWidth
        val framing = if (aspect > 1f) min(fit, .97f / max(.01f, aspect * height)) else fit
        glUniform1f(loc("aspect"),aspect)
        glUniform3f(loc("turn"),yaw,pitch,zoom*framing)
        draw()
    }
    private fun draw() {
        glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
        glDrawElements(GL_TRIANGLES,count,GL_UNSIGNED_INT,0)
        eglSwapBuffers(display,target)
    }
    fun close() {
        eglMakeCurrent(display,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT)
        if (target!=EGL_NO_SURFACE) eglDestroySurface(display,target)
        if (ctx!=EGL_NO_CONTEXT) eglDestroyContext(display,ctx)
        eglReleaseThread()
        eglTerminate(display)
    }

    companion object {
        private const val VERT = """#version 300 es
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec3 paint;
uniform vec3 lower,span,turn;
uniform float packedMesh,aspect;
out vec3 uvw,albedo,n,vn;
vec3 orbit(vec3 p) {
    vec2 c=cos(turn.xy),s=sin(turn.xy);
    float d=p.z*c.x-p.x*s.x;
    return vec3(p.x*c.x+p.z*s.x,p.y*c.y-d*s.y,p.y*s.y+d*c.y);
}
void main() {
    vec3 point=position*mix(1.,32767./64000.,packedMesh);
    vec3 p=orbit(point);
    gl_Position=vec4(p.xy*vec2(1.,aspect)*1.84*turn.z,-p.z,1.);
    n=normal;
    vn=orbit(normal);
    uvw=(point-lower)/span;
    albedo=mix(paint,vec3(paint.r),packedMesh);
}
"""
        private const val FRAG = """#version 300 es
precision highp float;
in vec3 uvw,albedo,n,vn;
uniform vec3 base;
uniform float baked;
uniform sampler2D plan,profile;
out vec4 frag;
// Preserve fine paintwork on grazing angles without darkening translucent borders.
vec4 panel(sampler2D photo,vec2 uv) {
    vec4 detail=texture(photo,uv,-.42);
    vec4 broad=texture(photo,uv,1.15);
    float opaque=smoothstep(.8,.99,min(detail.a,broad.a));
    detail.rgb+=clamp(detail.rgb-broad.rgb,vec3(-.115),vec3(.115))*.58*opaque;
    return detail;
}
void main() {
    vec3 N=normalize(vn+vec3(0.,0.,.000001));
    // CTM winding varies across models. Face forward in both coordinate spaces.
    vec3 localNormal=normalize(n+vec3(0.,0.,.000001));
    if(N.z<0.) { N=-N; localNormal=-localNormal; }
    vec4 a=panel(plan,vec2(uvw.z,1.-uvw.x));
    vec4 b=panel(profile,vec2(uvw.z,1.-uvw.y));
    // There is no bottom photograph. Keep the baked skin on the belly
    // instead of projecting the roof canopy through the hull.
    float f=smoothstep(.22,.78,abs(localNormal.y));
    float planWeight=f*smoothstep(.12,.62,localNormal.y)*smoothstep(.08,.32,uvw.y);
    float sideWeight=(1.-f)*smoothstep(.03,.45,abs(localNormal.x));
    float coverage=planWeight*a.a+sideWeight*b.a;
    // GLUtils supplies premultiplied bitmaps. Use available views only.
    vec3 photo=(a.rgb*planWeight+b.rgb*sideWeight)/max(.001,coverage);
    // Recover a cooler lower hull from the profile and local surface slope.
    // Use the measured ambient visibility in packed assets, never a mirrored roof.
    float underside=(1.-smoothstep(-.58,.12,localNormal.y))*(1.-smoothstep(.40,.71,uvw.y));
    float ao=albedo.r;
    float facing=clamp(dot(localNormal,normalize(vec3(.26,-.82,.50))),0.,1.);
    vec3 shell=mix(base*.81,vec3(.32,.395,.49)+base*.17,underside);
    vec4 skirt=panel(profile,vec2(uvw.z,1.-clamp(uvw.y,.13,.38)));
    shell=mix(shell,skirt.rgb/max(.01,skirt.a),.30*underside*smoothstep(.55,.96,skirt.a));
    shell*=mix(1.,.68+.34*facing,underside);
    vec3 pigment=mix(shell*ao,albedo,baked);
    float weight=smoothstep(.10,.95,coverage)*mix(.96,.79,baked);
        pigment=mix(pigment,photo,weight);
    pigment*=1.-.14*underside*baked;
    float lum=dot(pigment,vec3(.2126,.7152,.0722));
    float chroma=max(max(pigment.r,pigment.g),pigment.b)-min(min(pigment.r,pigment.g),pigment.b);
    // Lift saturated lacquer separately from bare metal and neutral whites.
    pigment=vec3(lum)+(pigment-vec3(lum))*(1.36-.28*smoothstep(.2,.85,chroma));
    pigment=max(vec3(0.),(pigment-.26)*1.105+.26);
    vec3 L=normalize(vec3(-.42,.72,.66));
    float key=.71+.37*max(dot(N,L),0.)+.064*max(N.y,0.);
    float rim=pow(1.-clamp(N.z,0.,1.),3.);
    float spec=pow(max(0.,dot(N,normalize(L+vec3(0.,0.,1.)))),66.);
    vec3 reflectDir=reflect(vec3(0.,0.,-1.),N);
    float strip=1.-smoothstep(.01,.16,abs(dot(reflectDir,normalize(vec3(.18,.94,.28)))-.72));
    float gloss=1.-smoothstep(.22,.9,lum);
    vec3 col=pigment*key;
    float horizon=smoothstep(.24,.86,reflectDir.y)-smoothstep(.87,.99,reflectDir.y);
    col+=vec3(.08,.105,.13)*horizon*underside;
    col+=vec3(.72,.86,1.)*(.109*rim+.14*spec+.070*strip*(.20+gloss));
    col+=vec3(.08,.126,.168)*max(0.,dot(N,normalize(vec3(1.,.3,-.35))));
    col+=vec3(.065,.038,.018)*max(0.,dot(N,normalize(vec3(-.85,-.45,-.22))));
    // Roll off highlights instead of clipping the seams in white paint.
    vec3 high=max(col-.87,vec3(0.));
    col=min(col,vec3(.87))+.13*(1.-exp(-high/.13));
    frag=vec4(col,1.);
}
"""
    }
}
