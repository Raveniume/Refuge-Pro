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

/** Keep one GPU scene for the visible ship. A warm request and an immediate
 * tap share the same decode, buffer upload, shader program and first frame. */
internal class ShipSurface(private val context: Context, private val registry: TextureRegistry) {
    private val thread = HandlerThread("Ship preview").apply { start() }
    private val worker = Handler(thread.looper)
    private val main = Handler(context.mainLooper)
    private var texture: TextureRegistry.SurfaceTextureEntry? = null
    private var renderer: Scene? = null // GL worker only
    private var ship = -1
    private var paint = 0
    private var opening: MethodChannel.Result? = null
    private var aspect = 1f
    private var ready = false
    private var moved = false
    @Volatile private var active = false
    @Volatile private var generation = 0
    private var frame: Runnable? = null
    private val expire = Runnable { trimIdle() }

    fun prepare(id: Int,color: Int,ratio: Float) {
        if (active || id <= 0) return
        if (ship != id || paint != color) start(id,color,ratio)
        idleTimeout()
    }

    fun open(id: Int, color: Int, ratio: Float, result: MethodChannel.Result) {
        main.removeCallbacks(expire)
        if (ship != id || paint != color || active) start(id,color,ratio)
        active = true
        opening = result
        if (moved || aspect != ratio) {
            moved = false
            aspect = ratio
            worker.post { renderer?.home(ratio) }
        } else if (ready) {
            worker.post { renderer?.flushPaint() }
        }
        deliver()
    }

    private var requestDetail: (() -> Unit)? = null

    private fun deliver() {
        val entry = texture ?: return
        if (!ready || !active) return
        opening?.success(entry.id())
        opening = null
        requestDetail?.invoke()
        requestDetail = null
    }

    private fun idleTimeout() {
        main.removeCallbacks(expire)
        main.postDelayed(expire,60_000L)
    }

    private fun start(id: Int, color: Int, ratio: Float) {
        clear()
        ship = id
        paint = color
        aspect = ratio
        val ticket = generation
        val entry = registry.createSurfaceTexture()
        texture = entry
        val metrics = context.resources.displayMetrics
        val low = context.getSystemService(android.app.ActivityManager::class.java).isLowRamDevice
        val short = min(metrics.widthPixels,metrics.heightPixels).coerceAtLeast(1)
        val long = max(metrics.widthPixels,metrics.heightPixels).coerceAtLeast(short)
        // The GPU always writes in portrait orientation. Flutter rotates the
        // texture back in landscape, so the long axis retains all its pixels.
        val scale = min(if (low) 1f else 1.43f, min((if (low) 2048f else 3712f)/long,
            kotlin.math.sqrt((if (low) 1900000f else 5400000f)/(short.toFloat()*long))))
        val width = (short*scale).toInt().coerceAtLeast(1)
        val height = (long*scale).toInt().coerceAtLeast(1)
        entry.surfaceTexture().setDefaultBufferSize(width,height)
        val model = HoloMesh.load(context,id)
        model.thenCompose { data ->
            java.util.concurrent.CompletableFuture.allOf(*data.paint.toTypedArray()).thenApply { data }
        }.whenComplete { data, failure ->
            main.post launch@{
                if (ticket != generation) return@launch
                if (failure != null) { clear(); return@launch }
                val surface = Surface(entry.surfaceTexture())
                val currentAspect = aspect
                worker.post {
                    try {
                        if (ticket == generation) {
                            val scene = Scene()
                            renderer = scene
                            scene.init(surface,width,height,data,color,id)
                            data.paint.forEachIndexed { index, future ->
                                future.getNow(null)?.let { scene.replacePaint(index,it) }
                            }
                            if (ticket == generation) {
                                scene.home(currentAspect)
                                main.post {
                                    if (ticket == generation) {
                                        requestDetail = { upgradePaint(ticket,data,scene) }
                                        ready = true
                                        deliver()
                                    }
                                }
                            }
                        }
                    } catch (_: Exception) {
                        main.post { if (ticket == generation) clear() }
                    } finally { surface.release() }
                }
            }
        }
    }

    private fun upgradePaint(ticket: Int, data: HoloMesh.Model, scene: Scene) {
        data.upgrades.forEachIndexed { index, future ->
            future.thenAccept { bitmap ->
                if (bitmap != null && ticket == generation) worker.post {
                    if (ticket == generation && scene === renderer) {
                        scene.replacePaint(index, bitmap)
                        if (active) scene.flushPaint()
                    }
                }
            }
        }
    }

    fun rotate(id: Long,yaw: Float,pitch: Float,zoom: Float,ratio: Float,dx: Float,dy: Float) {
        if (!active || texture?.id() != id) return
        moved = true
        aspect = ratio
        frame?.let { worker.removeCallbacks(it) }
        frame = Runnable { renderer?.render(yaw,pitch,zoom,ratio,dx,dy) }.also { worker.post(it) }
    }

    fun close(id: Long) {
        if (texture?.id() != id) return
        active = false
        frame?.let { worker.removeCallbacks(it) }
        idleTimeout()
    }

    fun trimIdle() { if (!active) clear() }

    private fun clear() {
        main.removeCallbacks(expire)
        generation++
        requestDetail = null
        opening?.error("preview","暂时无法载入模型",null)
        opening = null
        ready = false
        moved = false
        active = false
        ship = -1
        val old = texture ?: return
        texture = null
        frame?.let { worker.removeCallbacks(it) }
        worker.post {
            renderer?.close()
            renderer = null
            main.post { old.release() }
        }
    }

    fun dispose() { clear(); thread.quitSafely() }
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
    private var glassIndices = 0
    private var uv = false
    private val names = IntArray(3)
    private val loaded = FloatArray(3)
    private var dirty = false
    fun init(surface: Surface, width: Int, height: Int, model: HoloMesh.Model, color: Int, id: Int) {
        check(eglInitialize(display,null,0,null,0))
        val configs = arrayOfNulls<android.opengl.EGLConfig>(1)
        val attrs = intArrayOf(EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,
            EGL_DEPTH_SIZE,24,EGL_RENDERABLE_TYPE,0x40,EGL_SURFACE_TYPE,EGL_WINDOW_BIT,EGL_NONE)
        check(eglChooseConfig(display,attrs,0,configs,0,1,IntArray(1),0) && configs[0]!=null)
        ctx = eglCreateContext(display,configs[0],EGL_NO_CONTEXT,intArrayOf(EGL_CONTEXT_CLIENT_VERSION,3,EGL_NONE),0)
        target = eglCreateWindowSurface(display,configs[0],surface,intArrayOf(EGL_NONE),0)
        check(eglMakeCurrent(display,target,target,ctx))
        glViewport(0,0,width,height)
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
        uv = geo.uv
        glassIndices = geo.glassIndices
        val stride = when { uv -> 28; geo.packed && geo.baked -> 12; geo.packed -> 10; else -> 20 }
        if (geo.packed) {
            glVertexAttribPointer(0,3,GL_SHORT,true,stride,0)
            glVertexAttribPointer(1,3,GL_BYTE,true,stride,6)
            glVertexAttribPointer(2,if (geo.baked) 3 else 1,GL_UNSIGNED_BYTE,true,stride,9)
        } else {
            glVertexAttribPointer(0,3,GL_FLOAT,false,stride,0)
            glVertexAttribPointer(1,3,GL_BYTE,true,stride,12)
            glVertexAttribPointer(2,3,GL_UNSIGNED_BYTE,true,stride,16)
        }
        if (uv) {
            glVertexAttribPointer(3,2,GL_UNSIGNED_SHORT,true,stride,20)
            glVertexAttribPointer(4,4,GL_BYTE,true,stride,24)
            glEnableVertexAttribArray(3)
            glEnableVertexAttribArray(4)
        }
        glUniform1f(loc("variant"),when (id) { 164 -> 2f; 163 -> 1f; else -> 0f })
        glUniform1f(loc("uvSkin"), if (uv) 1f else 0f)
        glUniform1f(loc("packedMesh"), if (!geo.packed) 0f else if (geo.baked) 2f else 1f)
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
        glGenTextures(names.size,names,0)
        names.indices.forEach { index ->
            glActiveTexture(GL_TEXTURE0+index)
            glBindTexture(GL_TEXTURE_2D,names[index])
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR_MIPMAP_LINEAR)
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR)
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE)
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE)
            glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA,1,1,0,GL_RGBA,GL_UNSIGNED_BYTE,ByteBuffer.allocateDirect(4))
            glGenerateMipmap(GL_TEXTURE_2D)
            glUniform1i(loc(listOf("plan","profile","finish")[index]),index)
        }
        check(glGetError()==GL_NO_ERROR)
        bakeShadows(width,height,geo.baked && geo.packed && model.paint.isEmpty())
    }

    // The sun stays in hull space as the camera orbits. Only the opaque
    // geometry casts. Build once, never allocate or read back on a gesture.
    private fun bakeShadows(width: Int, height: Int, intrinsic: Boolean) {
        val shadow = IntArray(1)
        val fbo = IntArray(1)
        val res = if (width < 1100) 1024 else 1536
        glGenTextures(1,shadow,0)
        glActiveTexture(GL_TEXTURE3)
        glBindTexture(GL_TEXTURE_2D,shadow[0])
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)
        glTexImage2D(GL_TEXTURE_2D,0,GL_DEPTH_COMPONENT24,res,res*2,0,GL_DEPTH_COMPONENT,GL_UNSIGNED_INT,null)
        glBindTexture(GL_TEXTURE_2D,0)
        glGenFramebuffers(1,fbo,0)
        glBindFramebuffer(GL_FRAMEBUFFER,fbo[0])
        glFramebufferTexture2D(GL_FRAMEBUFFER,GL_DEPTH_ATTACHMENT,GL_TEXTURE_2D,shadow[0],0)
        glDrawBuffers(1,intArrayOf(GL_NONE),0)
        glReadBuffer(GL_NONE)
        val ready = fbo[0]!=0 && glCheckFramebufferStatus(GL_FRAMEBUFFER)==GL_FRAMEBUFFER_COMPLETE
        if (ready) {
            glViewport(0,0,res,res)
            glClear(GL_DEPTH_BUFFER_BIT)
            glUniform1f(loc("depthPass"),1f)
            glDrawElements(GL_TRIANGLES,count-glassIndices,GL_UNSIGNED_INT,0)
            // Record the actual nearest surface in each direction. A folded
            // wing on one side must not cast a paint mask on the other.
            if (!uv && !intrinsic) {
                for (tile in 0..3) {
                    glViewport(tile%2*res/2,res+tile/2*(res/2),res/2,res/2)
                    glUniform1f(loc("depthPass"),2f+tile)
                    glDrawElements(GL_TRIANGLES,count-glassIndices,GL_UNSIGNED_INT,0)
                }
            }
            glUniform1f(loc("depthPass"),0f)
        }
        glBindFramebuffer(GL_FRAMEBUFFER,0)
        glDeleteFramebuffers(1,fbo,0)
        glViewport(0,0,width,height)
        if (ready && glGetError()==GL_NO_ERROR) {
            glBindTexture(GL_TEXTURE_2D,shadow[0])
            glUniform1i(loc("sunMap"),3)
            glUniform1f(loc("shadowPixel"),1f/res)
        } else glDeleteTextures(1,shadow,0)
    }
    private fun loc(name: String) = glGetUniformLocation(program,name)
    fun replacePaint(index: Int, bitmap: Bitmap) {
        glActiveTexture(GL_TEXTURE0+index)
        glBindTexture(GL_TEXTURE_2D,names[index])
        GLUtils.texImage2D(GL_TEXTURE_2D,0,bitmap,0)
        glGenerateMipmap(GL_TEXTURE_2D)
        loaded[index] = 1f
        glUniform3fv(loc("layers"),1,loaded,0)
        dirty = true
    }
    fun flushPaint() { if (dirty) draw() }
    fun home(aspect: Float) = render(if (aspect > 1f) 1.5708f else 2.29f,
        if (aspect > 1f) .20f else .57f,1f,aspect)
    fun render(yaw: Float,pitch: Float,zoom: Float,aspect: Float,dx: Float = 0f,dy: Float = 0f) {
        // Match the displayed viewport. Keep the same GPU surface throughout
        // rotation, including intermediate aspect ratios and zoomed gestures.
        val height = .981f * profileHeight + .199f * profileWidth
        val framing = if (aspect > 1f) min(fit, .97f / max(.01f, aspect * height)) else fit
        glUniform2f(loc("offsetNdc"),dx,dy)
        glUniform1f(loc("aspect"),aspect)
        glUniform3f(loc("turn"),yaw,pitch,zoom*framing)
        draw()
    }
    private fun draw() {
        dirty = false
        glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)
        glUniform1f(loc("windowPass"),0f)
        glDrawElements(GL_TRIANGLES,count-glassIndices,GL_UNSIGNED_INT,0)
        if (glassIndices > 0) {
            // Test the pane against the completed cockpit. The nearest pane
            // attenuates the cabin but does not cut holes in the opaque shell.
            glEnable(GL_BLEND)
            glBlendFuncSeparate(GL_SRC_ALPHA,GL_ONE_MINUS_SRC_ALPHA,GL_ONE,GL_ONE_MINUS_SRC_ALPHA)
            glUniform1f(loc("windowPass"),1f)
            glDrawElements(GL_TRIANGLES,glassIndices,GL_UNSIGNED_INT,(count-glassIndices)*4)
            glDisable(GL_BLEND)
        }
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
layout(location=3) in vec2 texcoord;
layout(location=4) in vec4 tangent;
out vec2 st;
out vec4 frame;
uniform vec3 lower,span,turn;
uniform float packedMesh,aspect;
uniform vec2 offsetNdc;
out vec3 uvw,albedo,n,vn,sunPosition;
uniform float depthPass;
vec3 orbit(vec3 p) {
    vec2 c=cos(turn.xy),s=sin(turn.xy);
    float d=p.z*c.x-p.x*s.x;
    return vec3(p.x*c.x+p.z*s.x,p.y*c.y-d*s.y,p.y*s.y+d*c.y);
}
void main() {
    vec3 point=position*mix(1.,32767./64000.,min(1.,packedMesh));
    vec3 light=normalize(vec3(-.44,.89,-.37));
    vec3 across=normalize(cross(vec3(0.,0.,1.),light));
    vec3 up=cross(light,across);
    vec3 sun=vec3(dot(point,across),dot(point,up),-dot(point,light))*1.32;
    sunPosition=sun*.5+.5;
    if(depthPass>1.5){
        vec3 q=(point-lower)/span;
        vec3 projected=depthPass<3.5 ? vec3(q.z,1.-q.y,depthPass<2.5?q.x:1.-q.x)
                                      : vec3(q.z,1.-q.x,depthPass<4.5?1.-q.y:q.y);
        gl_Position=vec4(projected*2.-1.,1.);
        return;
    }
    if(depthPass>.5){ gl_Position=vec4(sun,1.); return; }
    vec3 p=orbit(point);
    vec2 pointOnScreen=p.xy*vec2(1.,aspect)*1.84*turn.z+offsetNdc;
    if(aspect>1.) pointOnScreen=vec2(-pointOnScreen.y,pointOnScreen.x);
    gl_Position=vec4(pointOnScreen,-p.z,1.);
    n=normal;
    vn=orbit(normal);
    st=texcoord;
    frame=vec4(orbit(tangent.xyz),tangent.w);
    uvw=(point-lower)/span;
    albedo=packedMesh==1. ? vec3(paint.r) : paint;
}
"""
        private const val FRAG = """#version 300 es
precision highp float;
in vec3 uvw,albedo,n,vn,sunPosition;
uniform float depthPass,shadowPixel;
uniform highp sampler2D sunMap;
float contact(vec3 localNormal) {
    if(shadowPixel<=0.) return 1.;
    vec3 light=normalize(vec3(-.44,.89,-.37));
    float cosine=abs(dot(localNormal,light));
    float bias=shadowPixel*mix(3.8,.7,smoothstep(.06,.90,cosine));
    float blocked=0.;
    for(int i=-1;i<=1;i++) for(int j=-1;j<=1;j++){
        float depth=texture(sunMap,(sunPosition.xy+vec2(float(i),float(j))*shadowPixel)*vec2(1.,.5)).r;
        blocked+=smoothstep(bias,bias+shadowPixel*1.8,sunPosition.z-depth);
    }
    return 1.-blocked*(.26/9.)*smoothstep(.05,.36,cosine);
}
uniform vec3 base;
uniform float baked;
uniform sampler2D plan,profile,finish;
uniform vec3 layers;
uniform float windowPass,uvSkin,variant;
in vec2 st;
in vec4 frame;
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
    if(depthPass>.5){frag=vec4(1.);return;}
    vec3 N=normalize(vn+vec3(0.,0.,.000001));
    // CTM winding varies across models. Face forward in both coordinate spaces.
    vec3 localNormal=normalize(n+vec3(0.,0.,.000001));
    if(N.z<0.) { N=-N; localNormal=-localNormal; }
    if (windowPass>.5) {
        // The sky, overhead light and rim move with the camera, while the
        // cockpit stays in object space. More light reflects at grazing angles.
        vec3 R=reflect(vec3(0.,0.,-1.),N);
        float fresnel=pow(1.-clamp(N.z,0.,1.),5.);
        float key=dot(R,normalize(vec3(.32,.90,-.19)));
        float streak=1.-smoothstep(.01,.11,abs(key-.46));
        float sun=pow(max(dot(R,normalize(vec3(-.36,.82,.42))),0.),110.);
        vec3 sky=mix(vec3(.012,.037,.070),vec3(.135,.32,.46),smoothstep(-.25,.93,R.y));
        sky+=vec3(.32,.50,.61)*streak+vec3(.85,.93,1.)*sun;
        float film=mix(.74,.41,uvSkin);
        frag=vec4(sky+vec3(.12,.25,.38)*fresnel,
            min(.97,film+(.97-film)*fresnel+.21*streak+.32*sun));
        return;
    }
    float shade=contact(localNormal);
    vec3 bounce=normalize(vec3(.72,.41,-.55));
    float fill=max(0.,dot(N,bounce));
    if (uvSkin>.5) {
        vec3 tint=albedo;
        vec3 material=vec3(.26,.88,.38);
        if(abs(frame.w)>.5) {
            if(layers.x>.5) tint=panel(plan,st).rgb;
            float lightness=dot(tint,vec3(.2126,.7152,.0722));
            tint=max(vec3(.012),mix(vec3(lightness),tint,1.18));
            if(layers.z>.5) material=texture(finish,st).rgb;
            // The three transports share one UV atlas. Refinish pale painted
            // armour only, leaving red markings, labels, weapons and glass intact.
            if(variant>.5) {
                float lightPaint=smoothstep(.30,.58,min(tint.r,min(tint.g,tint.b)));
                vec3 finishColor=variant>1.5 ? vec3(.29,.33,.375) : vec3(.52,.56,.59);
                tint=mix(tint,tint*finishColor,lightPaint);
                if(variant>1.5) tint.r+=.135*smoothstep(.14,.33,tint.r-max(tint.g,tint.b));
            }
            if(layers.y>.5) {
                vec3 t=normalize(frame.xyz-N*dot(N,frame.xyz)+vec3(.000001));
                vec3 b=cross(N,t)*frame.w;
                vec3 bump=texture(profile,st).rgb*2.-1.;
                N=normalize(N*max(.5,bump.z)+.77*(t*bump.x+b*bump.y));
            }
        }
        vec3 key=normalize(vec3(-.52,.68,.70));
        float lit=.70+.36*max(dot(N,key),0.)+.065*max(N.y,0.);
        float ao=mix(.55,1.,material.g);
        float spec=pow(max(0.,dot(N,normalize(key+vec3(0.,0.,1.)))),mix(14.,100.,material.b));
        vec3 r=reflect(vec3(0.,0.,-1.),N);
        float band=1.-smoothstep(.04,.25,abs(dot(r,normalize(vec3(.24,.93,.3)))-.65));
        vec3 metal=mix(vec3(.77,.89,1.),tint,material.r);
        float paintLift=1.-smoothstep(.14,.53,dot(tint,vec3(.2126,.7152,.0722)));
        vec3 body=tint*((lit+.22*paintLift)*shade+.14*fill)*ao+metal*(.03+.19*material.b+.11*material.r)*(.88*spec+.44*band);
        body+=vec3(.037,.043,.052)*paintLift*(.6+.4*max(0.,N.y))*ao;
        body+=vec3(.09,.14,.19)*pow(1.-clamp(N.z,0.,1.),3.);
        vec3 excess=max(body-.88,vec3(0.));
        frag=vec4(min(body,vec3(.88))+.12*(1.-exp(-excess/.12)),1.);
        return;
    }
    vec4 a=panel(plan,vec2(uvw.z,1.-uvw.x));
    vec4 b=panel(profile,vec2(uvw.z,1.-uvw.y));
    // Reserve the underside for the ship-specific lower projection.
    float f=smoothstep(.22,.78,abs(localNormal.y));
    float planWeight=f*smoothstep(.12,.62,localNormal.y)*smoothstep(.08,.32,uvw.y);
    float sideWeight=(1.-f)*smoothstep(.03,.45,abs(localNormal.x));
    float lowerVisible=1.;
    if(shadowPixel>0.) {
        vec2 sideUV=clamp(vec2(uvw.z,1.-uvw.y),.003,.997)*vec2(.5,.25);
        vec2 topUV=clamp(vec2(uvw.z,1.-uvw.x),.003,.997)*vec2(.5,.25);
        bool left=localNormal.x<0.;
        float sx=texture(sunMap,sideUV+vec2(left?0.:.5,.5)).r;
        float sy=texture(sunMap,topUV+vec2(0.,.75)).r;
        float bottomDepth=texture(sunMap,topUV+vec2(.5,.75)).r;
        float sideGap=(left?uvw.x:1.-uvw.x)-sx;
        // A narrow bias tolerates raster quantization, without sending a
        // bright vent onto recessed decks or the underside of a raised cabin.
        sideWeight*=1.-smoothstep(.006,.035,sideGap);
        planWeight*=1.-smoothstep(.009,.045,1.-uvw.y-sy);
        lowerVisible=1.-smoothstep(.009,.045,uvw.y-bottomDepth);
    }
    float coverage=planWeight*a.a+sideWeight*b.a;
    // GLUtils supplies premultiplied bitmaps. Use available views only.
    vec3 photo=(a.rgb*planWeight+b.rgb*sideWeight)/max(.001,coverage);
    // Never stretch one row of the profile across the belly. Sample both
    // hull coordinates even in gaps, using only low-frequency paint there.
    vec2 lowerUV=vec2(uvw.z,1.-uvw.x);
    vec4 bottom=panel(finish,lowerUV);
    vec4 broad=texture(plan,lowerUV,4.5);
    vec3 neutral=mix(vec3(.38,.39,.40),base,.18);
    vec3 shell=mix(neutral,broad.rgb/max(.01,broad.a),smoothstep(.35,.96,broad.a)*.56);
    float underside=(1.-smoothstep(-.72,.03,localNormal.y))*(1.-smoothstep(.55,.90,uvw.y));
    float lowerCoverage=smoothstep(.18,.83,bottom.a)*layers.z*underside*lowerVisible*smoothstep(.18,.62,-localNormal.y);
    float visibility=mix(albedo.r,1.,baked);
    vec3 pigment=mix(shell,albedo,baked);
    // Keep dark cut-outs and cockpits in the local mesh. Avoid projecting
    // stripes across a thin tail or transparent border into a recessed panel.
    float inset=mix(1.,smoothstep(.08,.30,max(albedo.r,max(albedo.g,albedo.b))),baked);
    float weight=(1.-lowerCoverage)*smoothstep(.07,.78,coverage)*mix(.98,.85,baked)*mix(.34,1.,inset);
    pigment=mix(pigment,photo,weight);
    vec3 lowerPaint=bottom.rgb/max(.01,bottom.a);

    // Retain the baked ambient occlusion under the lower projection.
    float lowerMix=mix(1.,.51,baked)*lowerCoverage;
    pigment=mix(pigment,lowerPaint,lowerMix);
    float relief=clamp(length(fwidth(localNormal))*.35,0.,.19);
    pigment*=mix(.56,1.,smoothstep(.52,1.,visibility))*(1.-relief*.65);
    float lum=dot(pigment,vec3(.2126,.7152,.0722));
    float chroma=max(max(pigment.r,pigment.g),pigment.b)-min(min(pigment.r,pigment.g),pigment.b);
    // Lift saturated lacquer separately from bare metal and neutral whites.
    pigment=vec3(lum)+(pigment-vec3(lum))*(1.49-.36*smoothstep(.20,.80,chroma));
    pigment=max(vec3(0.),(pigment-.26)*1.105+.26);
    vec3 L=normalize(vec3(-.42,.72,.66));
    float key=.64+.40*max(dot(N,L),0.)+.086*max(N.y,0.);
    float rim=pow(1.-clamp(N.z,0.,1.),3.);
    float spec=pow(max(0.,dot(N,normalize(L+vec3(0.,0.,1.)))),66.);
    vec3 reflectDir=reflect(vec3(0.,0.,-1.),N);
    float strip=1.-smoothstep(.01,.16,abs(dot(reflectDir,normalize(vec3(.18,.94,.28)))-.72));
    float gloss=1.-smoothstep(.22,.9,lum);
    // A broad fill reveals etched details on dark hulls without bleaching white paint.
    vec3 col=pigment*(key*shade+.095*fill);
    float dark=1.-smoothstep(.16,.47,lum);
    col+=.29*pigment*dark*max(0.,N.z);
    col+=vec3(.044,.051,.062)*dark*(.44+.56*max(N.y,0.))*shade;
    col+=vec3(.031,.030,.028)*underside*(.6+.4*max(0.,N.z));
    // Registered flight hulls have no underside photograph. A broad
    // reflected key reveals geometry there without copying upper decals.
    if (baked>.5 && layers.x>.5 && layers.z<.5) {
        float bounce = max(0.,dot(N,normalize(vec3(.47,-.68,.56))));
        col += underside*(.33*max(pigment,vec3(.11))+.075*vec3(.93,.97,1.))*(.4+.6*bounce)*shade;
    }
    float polished=smoothstep(.045,.34,lum)*(1.-smoothstep(.60,.91,lum));
    col+=vec3(.79,.89,1.)*(.106*rim+.16*spec+.084*strip*(.20+gloss)*(1.-.86*underside))*(.41+.78*polished);
    // Studio bounce is neutral on enamel, cooler only at grazing angles.
    col+=vec3(.062,.057,.051)*smoothstep(.26,.89,reflectDir.y)*polished*(1.-.65*underside);
    col*=1.-.058*smoothstep(.20,.95,-reflectDir.y);
    col+=vec3(.076,.098,.133)*fill;
    col+=vec3(.065,.038,.018)*max(0.,dot(N,normalize(vec3(-.85,-.45,-.22))));
    // Sealed public meshes have no interior. Reflect light on blue-tinted
    // glazing only, preserving opacity where there is nothing behind it.
    float film=smoothstep(.045,.14,pigment.b-pigment.r)*(1.-smoothstep(.21,.42,lum));
    col+=film*vec3(.19,.28,.36)*(.65*strip+.54*rim+.31*spec);
    // Roll off highlights instead of clipping the seams in white paint.
    vec3 high=max(col-.78,vec3(0.));
    col=min(col,vec3(.78))+.22*(1.-exp(-high/.22));
    frag=vec4(col,1.);
}
"""
    }
}
