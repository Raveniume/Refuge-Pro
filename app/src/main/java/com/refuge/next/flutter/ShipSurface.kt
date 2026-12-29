package com.refuge.next.flutter

import android.content.Context
import android.graphics.Bitmap
import android.opengl.EGL14.*
import android.opengl.GLES30.*
import android.opengl.GLUtils
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import com.refuge.next.BuildConfig
import com.refuge.next.data.FlightScenes
import com.refuge.next.data.HoloMesh
import com.refuge.next.data.ShipFrame
import com.refuge.next.data.ShipFrames
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.nio.ByteBuffer
import java.util.concurrent.CompletableFuture
import kotlin.math.max
import kotlin.math.min

/** One preview texture per visible ship. Fullscreen only changes the camera. */
internal class ShipSurface(private val context: Context, private val registry: TextureRegistry) {
    private val thread = HandlerThread("Ship preview").apply { start() }
    private val worker = Handler(thread.looper)
    private val main = Handler(context.mainLooper)
    private var texture: TextureRegistry.SurfaceTextureEntry? = null
    // Owned on the main thread. EGL teardown may still be queued when the
    // activity detaches the Flutter engine, including textures from onStop.
    private val retiring = mutableSetOf<TextureRegistry.SurfaceTextureEntry>()
    private var renderer: Scene? = null // GL worker only
    private var ship = -1
    private var paint = 0
    private var opening: MethodChannel.Result? = null
    private var source: FlightScenes.Scene? = null
    private var framing: List<Double>? = null
    private var ready = false
    private var retryRefinement = false
    private var request: Long? = null
    @Volatile private var active = false
    @Volatile private var generation = 0
    private var frame: Runnable? = null
    private val expire = Runnable { trimIdle() }

    fun open(
        token: Long, id: Int, color: Int, ratio: Float, scene: FlightScenes.Scene?,
        yaw: Float, pitch: Float, result: MethodChannel.Result,
    ) {
        main.removeCallbacks(expire)
        // A push can arrive before the previous route's disposal message.
        // Only the request that owns a texture is allowed to retire it.
        val reuse = !active && ready && ship == id && paint == color && source == scene
        if (!reuse) start(id, color, ratio, scene, yaw, pitch)
        request = token
        active = true
        opening = result
        if (reuse) {
            if (retryRefinement) detail(checkNotNull(texture).id())
            val ticket = generation
            worker.post {
                if (ticket == generation) {
                    renderer?.render(yaw, pitch, 1f, ratio)
                    main.post { if (ticket == generation) deliver() }
                }
            }
        }
    }

    private var requestDetail: (() -> Unit)? = null

    private fun deliver() {
        val entry = texture ?: return
        if (!ready || !active) return
        opening?.success(mapOf(
            "texture" to entry.id(), "frame" to framing
        ))
        opening = null
    }

    fun detail(id: Long) {
        if (!active || texture?.id() != id) return
        val action = requestDetail
        requestDetail = null
        action?.invoke()
    }

    private fun idleTimeout() {
        main.removeCallbacks(expire)
        main.postDelayed(expire,60_000L)
    }

    private fun start(id: Int, color: Int, ratio: Float, flight: FlightScenes.Scene?,
                      yaw: Float, pitch: Float) {
        clear()
        source = flight
        ship = id
        paint = color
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
        val started = android.os.SystemClock.elapsedRealtime()
        fun elapsed() = android.os.SystemClock.elapsedRealtime() - started
        fun load() = HoloMesh.load(context, id, flight)
        val full = load()
        HoloMesh.firstView(context, flight, full).whenComplete { data, failure ->
            val readyMs = elapsed()
            main.post launch@{
                if (ticket != generation) return@launch
                if (failure != null) {
                    if (BuildConfig.BUILD_TYPE != "release") android.util.Log.w("RefugeShip",
                        "id=$id loadMs=$readyMs error=${(failure.cause ?: failure).javaClass.simpleName}")
                    clear()
                    return@launch
                }
                val surface = Surface(entry.surfaceTexture())
                worker.post {
                    try {
                        if (ticket == generation) {
                            val scene = Scene()
                            renderer = scene
                            val bounds = checkNotNull(ShipFrames.read(context).frame(id,flight))
                            scene.init(context,surface,width,height,data,color,id,bounds)
                            data.paint.forEachIndexed { index, future ->
                                future.getNow(null)?.let { scene.replacePaint(index,it) }
                            }
                            if (ticket == generation) {
                                scene.render(yaw, pitch, 1f, ratio)
                                val frame = scene.cameraFrame
                                main.post {
                                    if (ticket == generation) {
                                        if (BuildConfig.BUILD_TYPE != "release") android.util.Log.i("RefugeShip",
                                            "id=$id loadMs=$readyMs firstFrameMs=${elapsed()} triangles=${data.geometry.indices.limit()/12} preview=${data.preview}")
                                        framing = frame
                                        ready = true
                                        deliver()
                                        if (data.preview) {
                                            fun refine(task: CompletableFuture<HoloMesh.Model>) {
                                                retryRefinement = false
                                                upgradeMesh(ticket, id, width, height, scene, task, started) {
                                                    retryRefinement = true
                                                    requestDetail = { refine(load()) }
                                                }
                                            }
                                            refine(full)
                                        } else {
                                            requestDetail = { upgradePaint(ticket, data, scene) }
                                        }
                                    }
                                }
                            }
                        }
                    } catch (error: Exception) {
                        if (BuildConfig.BUILD_TYPE != "release") android.util.Log.w("RefugeShip",
                            "id=$id renderMs=${elapsed()} error=${error.javaClass.simpleName}")
                        main.post { if (ticket == generation) clear() }
                    } finally { surface.release() }
                }
            }
        }
    }

    private fun upgradeMesh(
        ticket: Int, id: Int, width: Int, height: Int, scene: Scene,
        task: CompletableFuture<HoloMesh.Model>, started: Long, retry: () -> Unit,
    ) {
        task.whenComplete { model, failure ->
            if (ticket != generation) return@whenComplete
            if (failure != null) {
                // Keep the interactive first view. Retry on the next explicit
                // fullscreen request or visit, without resetting its camera.
                main.post { if (ticket == generation) retry() }
                return@whenComplete
            }
            worker.post {
                if (ticket != generation || renderer !== scene) return@post
                scene.refine(model, width, height)
                if (active) scene.flushPaint()
                if (BuildConfig.BUILD_TYPE != "release") android.util.Log.i("RefugeShip",
                    "id=$id highMs=${android.os.SystemClock.elapsedRealtime()-started} triangles=${model.geometry.indices.limit()/12}")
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
        frame?.let { worker.removeCallbacks(it) }
        frame = Runnable { renderer?.render(yaw,pitch,zoom,ratio,dx,dy) }.also { worker.post(it) }
    }

    fun close(token: Long) {
        if (request != token) return
        request = null
        active = false
        if (opening != null) {
            clear()
            return
        }
        frame?.let { worker.removeCallbacks(it) }
        idleTimeout()
    }

    fun trimIdle() { if (!active) clear() }

    private fun clear() {
        main.removeCallbacks(expire)
        generation++
        source = null
        framing = null
        requestDetail = null
        opening?.error("preview","暂时无法载入模型",null)
        opening = null
        ready = false
        retryRefinement = false
        request = null
        active = false
        ship = -1
        val old = texture ?: return
        texture = null
        retiring.add(old)
        frame?.let { worker.removeCallbacks(it) }
        frame = null
        worker.post {
            renderer?.close()
            renderer = null
            main.post { if (retiring.remove(old)) old.release() }
        }
    }

    fun dispose() {
        clear()
        // Unregister before cleanUpFlutterEngine returns. Never block the UI
        // waiting for the GL producer or call FlutterJNI after its detachment.
        retiring.forEach { it.release() }
        retiring.clear()
        thread.quitSafely()
    }
}

/** Linear HDR prefiltered studio cube and two-channel split-sum response.
 * Upload on the GL worker. Each new context has its own handles, but the
 * half-megabyte source can be reused across neighboring ship previews. */
private object StudioLight {
    private const val width = 128
    private const val lut = 64
    private const val byteCount = 532472
    @Volatile private var cached: ByteBuffer? = null

    @Synchronized private fun load(context: Context): ByteBuffer {
        val shared = cached ?: context.assets.open("lighting/studio.bin").use { raw ->
            java.util.zip.GZIPInputStream(raw).use { input ->
                val pixels = input.readBytes()
                require(pixels.size == byteCount)
                ByteBuffer.allocateDirect(byteCount).apply { put(pixels); rewind() }
            }
        }.also { cached = it }
        return shared.duplicate()
    }

    fun bind(context: Context, program: Int) {
        val pixels = load(context)
        val textures = IntArray(2)
        glGenTextures(2, textures, 0)
        glActiveTexture(GL_TEXTURE4)
        glBindTexture(GL_TEXTURE_CUBE_MAP, textures[0])
        glTexParameteri(GL_TEXTURE_CUBE_MAP,GL_TEXTURE_MIN_FILTER,GL_LINEAR_MIPMAP_LINEAR)
        glTexParameteri(GL_TEXTURE_CUBE_MAP,GL_TEXTURE_MAG_FILTER,GL_LINEAR)
        for (axis in intArrayOf(GL_TEXTURE_WRAP_S, GL_TEXTURE_WRAP_T, GL_TEXTURE_WRAP_R))
            glTexParameteri(GL_TEXTURE_CUBE_MAP,axis,GL_CLAMP_TO_EDGE)
        for (level in 0..7) {
            val dim = width shr level
            for (face in 0..5) {
                glTexImage2D(GL_TEXTURE_CUBE_MAP_POSITIVE_X + face, level, GL_RGBA8,
                    dim, dim, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels)
                pixels.position(pixels.position() + 4 * dim * dim)
            }
        }
        glUniform1i(glGetUniformLocation(program, "studio"), 4)
        glActiveTexture(GL_TEXTURE5)
        glBindTexture(GL_TEXTURE_2D, textures[1])
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)
        require(pixels.remaining() == 2 * lut * lut)
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RG8, lut, lut, 0, GL_RG, GL_UNSIGNED_BYTE, pixels)
        glUniform1i(glGetUniformLocation(program, "splitSum"), 5)
        check(glGetError() == GL_NO_ERROR)
    }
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
    lateinit var cameraFrame: List<Double>
        private set
    private var glassIndices = 0
    private var materialCounts: IntArray? = null
    private var materialPass = -1
    private var uv = false
    private val buffers = IntArray(2)
    private val shadow = IntArray(1)
    private val names = IntArray(3)
    private val loaded = FloatArray(3)
    private var dirty = false
    fun init(context: Context, surface: Surface, width: Int, height: Int, model: HoloMesh.Model, color: Int, id: Int, bounds: ShipFrame) {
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
        glGenBuffers(2,buffers,0)
        uploadGeometry(geo)
        materialPass = loc("materialPass")
        val stride = when { geo.materialCounts != null -> 16; uv -> 28; geo.packed && geo.baked -> 12; geo.packed -> 10; else -> 20 }
        if (geo.packed) {
            glVertexAttribPointer(0,3,GL_SHORT,true,stride,0)
            glVertexAttribPointer(1,3,GL_BYTE,true,stride,6)
            glVertexAttribPointer(2,if (geo.baked) 3 else 1,GL_UNSIGNED_BYTE,true,stride,9)
        } else {
            glVertexAttribPointer(0,3,GL_FLOAT,false,stride,0)
            glVertexAttribPointer(1,3,GL_BYTE,true,stride,12)
            glVertexAttribPointer(2,3,GL_UNSIGNED_BYTE,true,stride,16)
        }
        if (geo.materialCounts != null) {
            // Tiled authoring UVs may exceed [0,1] on a single panel.
            glVertexAttribPointer(3,2,GL_HALF_FLOAT,false,stride,12)
            glEnableVertexAttribArray(3)
        } else if (uv) {
            glVertexAttribPointer(3,2,GL_UNSIGNED_SHORT,true,stride,20)
            glVertexAttribPointer(4,4,GL_BYTE,true,stride,24)
            glEnableVertexAttribArray(3)
            glEnableVertexAttribArray(4)
        }
        glUniform1f(loc("variant"),when (id) { 164 -> 2f; 163 -> 1f; else -> 0f })
        glUniform1f(loc("matchedPaint"), when {
            geo.materialCounts == null -> 0f
            id == 302 || id == 305 -> 2f
            id in HoloMesh.layeredHulls -> 0f
            else -> 1f
        })
        glUniform1f(loc("uvSkin"), if (uv) 1f else 0f)
        glUniform1f(loc("packedMesh"), if (!geo.packed) 0f else if (geo.baked) 2f else 1f)
        for (i in 0..2) glEnableVertexAttribArray(i)
        val lo = bounds.low
        val hi = bounds.high
        profileHeight = hi[1] - lo[1]
        profileWidth = hi[0] - lo[0]
        fit = bounds.fit
        cameraFrame = List(3) { (hi[it] - lo[it]).toDouble() } + fit.toDouble()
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
            val wrap = if (geo.materialCounts != null) GL_REPEAT else GL_CLAMP_TO_EDGE
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,wrap)
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,wrap)
            glTexImage2D(GL_TEXTURE_2D,0,GL_RGBA,1,1,0,GL_RGBA,GL_UNSIGNED_BYTE,ByteBuffer.allocateDirect(4))
            glGenerateMipmap(GL_TEXTURE_2D)
            glUniform1i(loc(listOf("plan","profile","finish")[index]),index)
        }
        check(glGetError()==GL_NO_ERROR)
        StudioLight.bind(context,program)
        bakeShadows(width,height,geo.materialCounts != null || geo.baked && geo.packed && model.paint.isEmpty())
    }

    private fun uploadGeometry(geo: HoloMesh.Geometry) {
        glBindBuffer(GL_ARRAY_BUFFER,buffers[0])
        glBufferData(GL_ARRAY_BUFFER,geo.vertices.remaining(),geo.vertices,GL_STATIC_DRAW)
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,buffers[1])
        glBufferData(GL_ELEMENT_ARRAY_BUFFER,geo.indices.remaining(),geo.indices,GL_STATIC_DRAW)
        count = geo.indices.remaining()/4
        uv = geo.uv
        glassIndices = geo.glassIndices
        materialCounts = geo.materialCounts
    }

    // Both levels share one vertex layout, projection, lighting, and surface.
    // Swap buffers before presenting, without touching the camera uniforms.
    fun refine(model: HoloMesh.Model, width: Int, height: Int) {
        if (materialCounts == null || model.geometry.materialCounts == null) return
        uploadGeometry(model.geometry)
        model.paint.forEachIndexed { index, map ->
            map.getNow(null)?.let { replacePaint(index,it) }
        }
        glUniform1f(loc("windowPass"),0f)
        bakeShadows(width,height,true)
        dirty = true
    }

    // The sun stays in hull space as the camera orbits. Only the opaque
    // geometry casts. Build once, never allocate or read back on a gesture.
    private fun bakeShadows(width: Int, height: Int, intrinsic: Boolean) {
        val fbo = IntArray(1)
        val res = if (width < 1100) 1024 else 1536
        if (shadow[0] == 0) glGenTextures(1,shadow,0)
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
            glDrawElements(GL_TRIANGLES,materialCounts?.first() ?: (count-glassIndices),GL_UNSIGNED_INT,0)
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
        } else {
            glDeleteTextures(1,shadow,0)
            shadow[0] = 0
            glUniform1f(loc("shadowPixel"),0f)
        }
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
        val batches = materialCounts
        glUniform1f(materialPass, if (batches == null) 0f else 1f)
        glDrawElements(GL_TRIANGLES,batches?.first() ?: (count-glassIndices),GL_UNSIGNED_INT,0)
        if (batches != null) {
            // Geometry decals have their own authoring UVs. Keep them clipped
            // by the actual shell, independent of top and profile previews.
            glEnable(GL_BLEND)
            glBlendFuncSeparate(GL_SRC_ALPHA,GL_ONE_MINUS_SRC_ALPHA,GL_ONE,GL_ONE_MINUS_SRC_ALPHA)
            glDepthMask(false)
            glEnable(GL_POLYGON_OFFSET_FILL)
            glPolygonOffset(-.65f, -3f)
            var start = batches.first()
            for (i in 1..3) {
                if (batches[i] == 0) continue
                glUniform1f(materialPass, i+1f)
                glDrawElements(GL_TRIANGLES,batches[i],GL_UNSIGNED_INT,start*4)
                start += batches[i]
            }
            glDisable(GL_POLYGON_OFFSET_FILL)
            glDepthMask(true)
            glDisable(GL_BLEND)
            glUniform1f(materialPass, 1f)
        }
        if (glassIndices > 0) {
            // Opaque smoked glazing writes depth, so only the nearest pane
            // survives, independent of mesh order or underlying cabin layers.
            glUniform1f(loc("windowPass"),1f)
            glDepthFunc(GL_LEQUAL)
            glDrawElements(GL_TRIANGLES,glassIndices,GL_UNSIGNED_INT,(count-glassIndices)*4)
            glDepthFunc(GL_LESS)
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
out vec3 uvw,albedo,n,vn,sunPosition,eyePoint;
flat out vec3 keyDir;
uniform float depthPass;
vec3 orbit(vec3 p) {
    vec2 c=cos(turn.xy),s=sin(turn.xy);
    float d=p.z*c.x-p.x*s.x;
    return vec3(p.x*c.x+p.z*s.x,p.y*c.y-d*s.y,p.y*s.y+d*c.y);
}
void main() {
    vec3 point=position*mix(1.,32767./64000.,min(1.,packedMesh));
    vec3 light=normalize(vec3(.28,.82,-.46));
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
    // Rotate the same key used to build sunMap into camera space.
    keyDir=orbit(light);
    // Keep the mesh's bounding volume centered on the same pivot as the
    // Flutter rulers, including an asymmetric hull or an extended gun.
    vec3 p=orbit(point-(lower+.5*span));
    eyePoint=p;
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
    vec3 light=normalize(vec3(.28,.82,-.46));
    float cosine=max(0.,dot(localNormal,light));
    if (cosine<=.016) return 1.;
    float bias=shadowPixel*mix(3.8,.7,smoothstep(.06,.90,cosine));
    float blocked=0.;
    for(int i=-1;i<=1;i++) for(int j=-1;j<=1;j++){
        float depth=texture(sunMap,(sunPosition.xy+vec2(float(i),float(j))*shadowPixel)*vec2(1.,.5)).r;
        blocked+=smoothstep(bias,bias+shadowPixel*1.8,sunPosition.z-depth);
    }
    return 1.-blocked*(.67/9.)*smoothstep(.016,.26,cosine);
}
uniform vec3 base;
uniform float baked;
uniform sampler2D plan,profile,finish;
uniform vec3 layers;
uniform float windowPass,uvSkin,variant,materialPass,matchedPaint;
in vec2 st;
in vec4 frame;
out vec4 frag;
// Linear-light GGX. The studio cube is prefiltered at eight roughness
// levels and the Smith visibility/Fresnel integral is shared by all hulls.
uniform highp samplerCube studio;
uniform highp sampler2D splitSum;
in vec3 eyePoint;
flat in vec3 keyDir;

vec3 linearColor(vec3 c) {
    c=clamp(c,0.,1.);
    return c*(c*(c*.305306011+.682171111)+.012522878);
}
vec3 displayColor(vec3 hdr) {
    // Soft shoulder for bright enamel and emitter reflections.
    vec3 extra=max(hdr-.38,vec3(0.));
    vec3 c=max(vec3(0.),min(hdr,vec3(.38)) + .62*extra/(extra+.62));
    return clamp(1.055*pow(c,vec3(.4166667))-.055,0.,1.);
}
vec3 studioReflection(vec3 ray, float r) {
    // The softboxes have finite distance, so a long flat wing receives
    // a gradient as the viewer turns it instead of a constant highlight.
    vec3 s=textureLod(studio,ray+eyePoint*.47,r*6.6).rgb;
    return s*s*4.17;
}
vec3 shadeMetal(vec3 paint,vec3 N,float rough,float metal,float ao,float shadow,float heightNormal) {
    vec3 c=linearColor(paint);
    vec3 v=normalize(vec3(-eyePoint.xy*.33,1.));
    vec3 L=keyDir;
    vec3 h=normalize(v+L+vec3(0.,0.,.000001));
    float NoV=max(.024,dot(N,v));
    float NoL=max(0.,dot(N,L));
    float NoH=max(0.,dot(N,h));
    float VoH=clamp(dot(v,h),0.,1.);
    float r=clamp(rough*.89,.205,.91);
    float a2=r*r*r*r;
    float denom=NoH*NoH*(a2-1.)+1.;
    float D=a2/(3.14159265*denom*denom);
    float Gv=NoL*sqrt(NoV*NoV*(1.-a2)+a2);
    float Gl=NoV*sqrt(NoL*NoL*(1.-a2)+a2);
    float Vis=.5/max(.00001,Gv+Gl);
    vec3 f0=mix(vec3(.04),c,metal);
    vec3 F=f0+(1.-f0)*pow(1.-VoH,5.);
    vec3 diffuse=c*(1.-metal);
    vec3 direct=(diffuse*(1.-F)*.31830989+D*Vis*F)*NoL*vec3(3.82,3.75,3.68)*shadow;
    float fill=max(0.,dot(N,normalize(vec3(.76,-.38,.61))));
    vec3 dome=mix(vec3(.067,.069,.08),vec3(.162,.18,.21),N.y*.5+.5);
    vec3 sky=diffuse*(dome+vec3(.119,.128,.142)*fill)*ao;
    vec2 coeff=texture(splitSum,vec2(NoV,r)).rg;
    vec3 reflectance=f0*coeff.x+coeff.y;
    vec3 refl=studioReflection(reflect(-v,N),r)*reflectance;
    // Apply visibility to ambient reflections as well as the direct source.
    vec3 hdr=direct+sky+refl*mix(.28,1.,ao)*(.45+.55*shadow);
    float edge=max(0.,dot(N,normalize(vec3(.74,.68,-.69))));
    float portrait=max(0.,dot(N,normalize(vec3(-.68,.65,.31))));
    hdr+=diffuse*(vec3(.33,.42,.53)*edge*edge+vec3(.16,.19,.24)*portrait)*ao;
    // A broad return from below lights the belly as it turns toward the
    // camera. It has no effect on the sunlit upper paint.
    float bottom=smoothstep(.08,.68,-heightNormal);
    float returnLight=max(0.,dot(N,normalize(vec3(-.66,.52,.56))));
    float glaze=pow(max(0.,dot(N,normalize(vec3(-.25,.30,.92)))),9.);
    hdr+=bottom*ao*(c*(.135+.73*returnLight)+vec3(.124,.135,.15)*glaze*mix(.26,.93,metal));
    // These swatches have already been measured on a lit reference plate.
    // Return the neutral studio bounce separately from the GGX reflection.
    if(matchedPaint>1.5) {
        // The Wolf's bare silver has a strong grazing reflection. Keep broad
        // softbox highlights apart from its red lacquer and inset metal.
        hdr+=c*(.045+.025*NoV+.027*N.y)*ao;
        hdr+=refl*(.12*metal)*ao;
    } else if(matchedPaint>.5) {
        hdr+=c*(.115+.034*NoV+.039*N.y)*(1.-.42*metal)*ao*(.55+.45*shadow);
    }
    hdr+=c*edge*edge*vec3(.045,.073,.125)*ao;
    float luma=dot(hdr,vec3(.2126,.7152,.0722));
    return displayColor(mix(vec3(luma),hdr,1.084));
}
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
        vec3 v=normalize(vec3(-eyePoint.xy*.33,1.));
        float edge=pow(1.-clamp(dot(N,v),0.,1.),5.);
        vec3 reflected=studioReflection(reflect(-v,N),.105);
        // Dark exterior coating, with the rig-specific visor tint where
        // available. Keep softbox highlights independent of the cabin color.
        vec3 tint=materialPass>.5 ? linearColor(albedo) : vec3(.009,.023,.039);
        vec3 glass=tint*(.57+.26*max(N.y,0.)) + vec3(.002,.004,.007);
        glass+=reflected*(.061+.17*edge)*(vec3(.82,.94,1.)+tint*.86);
        frag=vec4(displayColor(glass),1.);
        return;
    }
    if (materialPass>.5) {
        vec3 baseCoat=albedo;
        float alpha=1.;
        float r=st.x;
        float m=st.y;
        if (materialPass>1.5) {
            vec4 pattern=materialPass<2.5 ? texture(plan,st,-.32) :
                         materialPass<3.5 ? texture(profile,st,-.25) : texture(finish,st);
            // Decals use source-over blending with depth writes off. A
            // transparent source keeps the destination unchanged and lets
            // the opaque pass reject hidden fragments before shading.
            if (pattern.a<.045) { frag=vec4(0.); return; }
            // Android uploads the transparent markings as premultiplied RGBA.
            baseCoat*=pattern.rgb/pattern.a;
            alpha=pattern.a*.96;
            r=materialPass<2.5 ? .57 : .35;
            m=materialPass<2.5 ? .19 : .025;
            // Shared hull seam atlases are relief masks. White rivet texels
            // mark raised detail, not white paint on graphite and bronze hulls.
            if (matchedPaint>.5 && matchedPaint<1.5 && materialPass<2.5) {
                float relief=dot(baseCoat,vec3(.2126,.7152,.0722));
                baseCoat=mix(vec3(.033,.040,.047),vec3(.31,.34,.37),relief);
                alpha*=mix(.79,.30,smoothstep(.13,.69,relief));
                m=.32;
            }
        }
        if (m>1.5) {
            // The film changes hue with the view angle on iridescent paint
            // only. Leave the adjacent ribs, panes and decals alone.
            float edge = 1. - smoothstep(.05,.90,clamp(N.z,0.,1.));
            float teal = step(baseCoat.b,baseCoat.g);
            vec3 sheen = mix(vec3(.30,.42,.91),vec3(.10,.52,.86),teal);
            float level = max(max(baseCoat.r,baseCoat.g),baseCoat.b);
            baseCoat = mix(baseCoat,sheen*(1.35*level),edge);
            m=.63;
        }
        if (m<0.) {
            frag=vec4(displayColor(linearColor(baseCoat)*1.6),1.);
            return;
        }
        // The authored roughness and metalness remain attached to the hull
        // vertices. Their coordinate pair is reused as UVs only on overlays.
        float lower=1.-smoothstep(-.79,.02,localNormal.y);
        float dark=1.-smoothstep(.09,.36,dot(baseCoat,vec3(.2126,.7152,.0722)));
        if(matchedPaint>.5) {
            baseCoat*=mix(.985,1.07,lower)+dark*.08;
        } else {
            baseCoat*=mix(.87,1.16,lower)+dark*(.145+.09*lower);
        }
        if (materialPass<1.5 && matchedPaint<.5) {
            float lacquer=1.-smoothstep(.22,.39,r);
            baseCoat*=mix(vec3(1.),vec3(.63,.68,.71),lacquer*(1.-.72*lower)*(1.-smoothstep(.65,.86,m)));
        }
        float shade=contact(localNormal);
        float occlusion=.65+.35*shade;
        vec3 lit=shadeMetal(baseCoat,N,r,m,occlusion,shade,localNormal.y);
        frag=vec4(lit*(matchedPaint>.5 ? 1. : mix(.86,1.02,lower)),alpha);
        return;
    }
    float shade=contact(localNormal);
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
        float ao=mix(.54,1.,material.g);
        float rough=clamp(1.-material.b,.23,.85);
        frag=vec4(shadeMetal(tint,N,rough,material.r,ao,shade,localNormal.y),1.);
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
    // Legacy hulls carry paint and occlusion but no authored PBR channels.
    // Use a satin coating for paint and a glossier layer on tinted glazing.
    float glass=smoothstep(.05,.16,pigment.b-pigment.r)*(1.-smoothstep(.2,.44,lum));
    float metal=(1.-smoothstep(.055,.21,chroma))*(1.-smoothstep(.14,.51,lum))*.29;
    float satin=mix(.41,.57,1.-smoothstep(.08,.38,lum));
    float rough=mix(satin,.19,glass);
    float dark=1.-smoothstep(.19,.52,lum);
    float ao=mix(.68,1.,smoothstep(.55,.99,visibility));
    pigment+=vec3(.038,.049,.063)*dark*(.83+underside)*ao;
    pigment+=pigment*dark*underside*.32;
    frag=vec4(shadeMetal(pigment,N,rough,metal,ao,shade,localNormal.y),1.);
}
"""
    }
}
