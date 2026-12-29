package com.refuge.next.data

import android.content.Context
import com.refuge.next.BuildConfig
import android.graphics.BitmapFactory
import android.graphics.Bitmap
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executors
import okhttp3.OkHttpClient
import java.io.ByteArrayInputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.TimeUnit
import kotlin.math.*

/** Every ship has onboard paint. Only the larger mesh library and optional HD maps use the cache. */
internal object HoloMesh {
    private val client by lazy {
        OkHttpClient.Builder().recordNetwork().followRedirects(false)
            .connectTimeout(8, TimeUnit.SECONDS).readTimeout(10, TimeUnit.SECONDS)
            .callTimeout(45, TimeUnit.SECONDS).build()
    }

    class Geometry(val vertices: ByteBuffer, val indices: ByteBuffer, val baked: Boolean, val packed: Boolean = false,
        val uv: Boolean = false, val glassIndices: Int = 0, val materialCounts: IntArray? = null)
    class Model(val geometry: Geometry, val paint: List<CompletableFuture<Bitmap?>>,
        val preview: Boolean = false,
        requestDetail: () -> List<CompletableFuture<Bitmap?>> = { emptyList() }) {
        val upgrades by lazy(requestDetail)
    }

    @Volatile private var cropTable: org.json.JSONObject? = null

    private fun cropPaint(context: Context, key: String, source: Bitmap): Bitmap {
        val table = cropTable ?: context.assets.open("ships/paint/crop.json").bufferedReader().use {
            org.json.JSONObject(it.readText())
        }.also { cropTable = it }
        val crop = table.optJSONArray(key) ?: return source
        // Same registration as the packaged paint, including transparent overscan.
        val width = source.width
        val height = source.height
        val left = (width*crop.getDouble(0)).roundToInt()
        val top = (height*crop.getDouble(1)).roundToInt()
        val w = (width*crop.getDouble(2)).roundToInt()
        val h = (height*crop.getDouble(3)).roundToInt()
        val result = Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
        android.graphics.Canvas(result).drawBitmap(source, -left.toFloat(), -top.toFloat(), null)
        return result
    }

    private fun download(
        url: String, limit: Int, seconds: Long,
        transfer: ShipLoadQueue.Transfer = ShipLoadQueue.Transfer(),
    ): ByteArray {
        val call = client.newCall(ShipAsset.request(url))
        call.timeout().timeout(seconds, TimeUnit.SECONDS)
        val start = android.os.SystemClock.elapsedRealtime()
        return transfer.fetch(call) {
            call.execute().use { response ->
                if (!response.isSuccessful) throw java.io.IOException("HTTP ${response.code}")
                val body = requireNotNull(response.body)
                if (body.contentLength() > limit || body.source().request(limit + 1L)) {
                    throw java.io.IOException("Asset size exceeds limit")
                }
                body.source().readByteArray().also { bytes ->
                    if (BuildConfig.BUILD_TYPE != "release") android.util.Log.i("RefugeShip",
                        "host=${call.request().url.host} bytes=${bytes.size} transferMs=${android.os.SystemClock.elapsedRealtime()-start}")
                }
            }
        }
    }

    private fun buffer(size: Int) = ByteBuffer.allocateDirect(size).order(ByteOrder.LITTLE_ENDIAN)

    private fun bakedMesh(bytes: ByteArray, glass: ByteArray): Geometry {
        return java.util.zip.GZIPInputStream(ByteArrayInputStream(bytes)).use { zip ->
            val input = ByteBuffer.wrap(zip.readBytes()).order(ByteOrder.LITTLE_ENDIAN)
            val n = input.int
            require(n in 3..1100000 && input.remaining() > n*20 && (input.remaining()-n*20)%12 == 0)
            val end = input.limit()
            input.limit(4+n*20)
            val vertices = buffer(n*20).apply { put(input); rewind() }
            input.limit(end)
            val indices = buffer(input.remaining()).apply { put(input); rewind() }
            // Optional baked face IDs identify glazing, without classifying dark hull paint.
            val ids = glass.let { ByteBuffer.wrap(it).order(ByteOrder.LITTLE_ENDIAN).asIntBuffer() }
            var last = indices.limit()
            for (index in ids.limit()-1 downTo 0) {
                val face = ids.get(index)
                last -= 12
                require(face in 0..last/12)
                for (k in 0..8 step 4) {
                    val source = face*12 + k
                    val tmp = indices.getInt(source)
                    indices.putInt(source,indices.getInt(last+k))
                    indices.putInt(last+k,tmp)
                }
            }
            Geometry(vertices,indices,true, glassIndices = (indices.limit()-last)/4)
        }
    }

    @Volatile private var fleet: org.json.JSONObject? = null

    @Synchronized
    private fun fleetIndex(context: Context): org.json.JSONObject {
        fleet?.let { return it }
        return context.assets.open("data/ship_models.json").bufferedReader()
            .use { org.json.JSONObject(it.readText()) }.also { fleet = it }
    }

    // Inflate directly into GL-ready buffers in bounded
    // chunks. Neither CTM reconstruction nor a second copy of a capital ship is needed.
    // Wolf assemblies and pose-matched hulls with independent gallery plates.
    internal val flightHulls = setOf(35, 174, 222, 244, 265, 301, 302, 305)

    internal val layeredHulls = setOf(244, 301)

    internal fun packed(bytes: ByteArray, painted: Boolean = false, layered: Boolean = false): Geometry {
        return ByteArrayInputStream(bytes).use { stream ->
            java.util.zip.GZIPInputStream(stream, 65536).use { input ->
                val scratch = ByteArray(65536)
                fun read(length: Int): ByteBuffer {
                    val out = buffer(length)
                    while (out.hasRemaining()) {
                        val count = input.read(scratch,0,min(scratch.size,out.remaining()))
                        require(count > 0)
                        out.put(scratch,0,count)
                    }
                    out.rewind()
                    return out
                }
                val header = read(8)
                if (layered) require(painted && header.int == 0x33554652) // RFU3
                val n = header.int
                val batches = if (layered) {
                    // Opaque hull, recessed panel lines, markings, emblems, glass.
                    val ranges = read(5 * 4)
                    IntArray(5) { ranges.int.also { require(it in 0..5100000 && it % 3 == 0) } }
                        .also { require(it.first() >= 3) }
                } else null
                val count = batches?.sum() ?: header.int
                require(n in 3..1580000 && count in 3..5100000 && count % 3 == 0)
                val vertices = read(n * when { layered -> 16; painted -> 12; else -> 10 })
                val indices = read(count * 4)
                require(input.read() == -1)
                if (painted) {
                    val values = indices.asIntBuffer()
                    var index = 0
                    for (i in 0 until count) {
                        index += values.get(i)
                        require(index in 0 until n)
                        values.put(i, index)
                    }
                }
                Geometry(vertices, indices, baked = painted, packed = true,
                    glassIndices = batches?.last() ?: 0, materialCounts = batches)
            }
        }
    }

    private fun textured(context: Context,id: Int): Model? {
        if (id !in 162..164) return null
        val geo = StarlifterMesh.read(id) { context.assets.open("ships/$it.uvmesh") }
        val lowRam = context.getSystemService(android.app.ActivityManager::class.java).isLowRamDevice
        val layers = listOf("paint","normals","finish").map { layer ->
            CompletableFuture.supplyAsync<Bitmap?>({
                val opts = BitmapFactory.Options().apply { inSampleSize = if (lowRam) 2 else 1 }
                val name = "hercules_$layer.webp"
                context.assets.open("ships/$name")
                    .use { BitmapFactory.decodeStream(it,null,opts) }
            },paintPool)
        }
        return Model(geo,layers)
    }

    private val paintPool = Executors.newFixedThreadPool(2)
    private val upgradesPool = Executors.newFixedThreadPool(2)
    private val models = ShipLoadQueue<Model>()

    fun load(context: Context, id: Int, scene: FlightScenes.Scene? = null): CompletableFuture<Model> {
        require(scene == null || scene.id == id)
        val key = ShipLoadQueue.Key(id, scene?.takeUnless { it.bundled }?.digest)
        val app = context.applicationContext
        return models.load(key) { transfer ->
            val model = if (scene == null || scene.bundled) read(app, id, transfer)
                else loadScene(app, scene, transfer)
            // A failed texture must not poison the next visit via the memory cache.
            CompletableFuture.allOf(*model.paint.toTypedArray()).thenApply { model }
        }
    }

    @Volatile private var previews: Set<String>? = null

    // A preview is reduced from this exact RFU3 asset. The source digest in
    // its name prevents a replaced pose or livery from appearing even once.
    fun firstView(
        context: Context,
        scene: FlightScenes.Scene?,
        full: CompletableFuture<Model>,
    ): CompletableFuture<Model> {
        if (scene == null || scene.bundled || (full.isDone && !full.isCompletedExceptionally)) return full
        val app = context.applicationContext
        return CompletableFuture.supplyAsync({
            try {
                val names = previews ?: app.assets.list("flight_previews").orEmpty().toSet().also { previews = it }
                if (scene.firstViewName !in names || scene.present(File(app.cacheDir,"ship-mesh"))) null
                else app.assets.open("flight_previews/${scene.firstViewName}").use {
                    Model(packed(it.readBytes(), painted = true, layered = true), emptyList(), preview = true)
                }
            } catch (_: Exception) { null }
        }, paintPool).thenCompose { first ->
            if (first == null || (full.isDone && !full.isCompletedExceptionally)) full
            else CompletableFuture.completedFuture(first)
        }
    }

    private fun loadScene(
        context: Context, scene: FlightScenes.Scene, transfer: ShipLoadQueue.Transfer,
    ): Model {
        val bytes = scene.resolve(File(context.cacheDir, "ship-mesh")) { uri, expected ->
            download(uri, expected, if (expected >= 2 * 1024 * 1024) 45 else 24, transfer)
        }
        transfer.checkActive()
        val parts = scene.unpack(bytes)
        val geometry = packed(parts.first(), painted = true, layered = true)
        val maps = parts.drop(1).map { data ->
            CompletableFuture.supplyAsync<Bitmap?>({
                val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(data, 0, data.size, options)
                require(options.outWidth in 1..2048 && options.outHeight in 1..2048)
                requireNotNull(BitmapFactory.decodeByteArray(data, 0, data.size))
            }, paintPool)
        }
        return Model(geometry, maps)
    }

    fun plateDirectory(id: Int) = if (id in flightHulls) "flutter_assets/assets/flight_views" else "ships/paint"

    private fun onboardPaint(context: Context, id: Int) = listOf("top", "side").map { angle ->
        CompletableFuture.supplyAsync<Bitmap?>({
            context.assets.open("${plateDirectory(id)}/$id-$angle.webp").use { BitmapFactory.decodeStream(it) }
        }, paintPool)
    }

    private const val FLEET_REVISION = "3a8266d5c30dcf123a186c761767060288db5885"

    private fun read(context: Context, id: Int, transfer: ShipLoadQueue.Transfer): Model {
        if (id in layeredHulls) {
            val raw = context.assets.open("ships/flight/$id.hull").use { it.readBytes() }
            val materials = listOf("seams", "marks", "logo").map { key ->
                CompletableFuture.supplyAsync<Bitmap?>({
                    context.assets.open("ships/flight/$id-$key.webp").use {
                        requireNotNull(BitmapFactory.decodeStream(it))
                    }
                }, paintPool)
            }
            return Model(packed(raw, painted = true, layered = true), materials)
        }
        textured(context,id)?.let { return it }
        val directory = File(context.cacheDir, "ship-mesh").apply { mkdirs() }
        fun cached(key: String, uri: String, limit: Int, seconds: Long): ByteArray {
            val file = File(directory,"v4-$id-$key-" + uri.hashCode())
            if (file.length() in 1..limit.toLong()) return file.readBytes()
            val bytes = download(uri,limit,seconds)
            val tmp = File.createTempFile("asset-", ".tmp", directory)
            try { tmp.writeBytes(bytes); tmp.renameTo(file) } finally { tmp.delete() }
            return bytes
        }
        fun verified(name: String, digest: String, key: String): ByteArray {
            return ShipAsset(id,key,name,FLEET_REVISION,digest).resolve(directory) { url, limit ->
                download(url, limit, 18, transfer)
            }
        }
        // A data-saving connection must never leave a blue/grey unpainted hull.
        // Decode the local maps on a separate queue so a stalled CDN can't block them.
        val gallery by lazy { ShipGallery.read(context) }
        val views = listOf("top","side")
        val sources = onboardPaint(context, id)
        // Only an explicit 3D open starts the optional high resolution transfer.
        // A metered connection can still use both views; first paint never waits on it.
        fun upgrades(): List<CompletableFuture<Bitmap?>> = if (id in setOf(140,141,217,223,315,327)) emptyList() else views.map { angle ->
            CompletableFuture.supplyAsync<Bitmap?>({
                val link = gallery.modelPaint(id,angle) ?: return@supplyAsync null
                val cache = File(directory,"v4-$id-$angle-" + link.hashCode())
                runCatching {
                    val bytes = cached(angle,link,6*1024*1024,8)
                    val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true; inSampleSize = 1 }
                    BitmapFactory.decodeByteArray(bytes,0,bytes.size,opts)
                    if (opts.outWidth <= 0 || opts.outHeight <= 0) {
                        cache.delete()
                        return@runCatching null
                    }
                    while (max(opts.outWidth,opts.outHeight)/opts.inSampleSize > 2560)
                        opts.inSampleSize *= 2
                    opts.inJustDecodeBounds = false
                    val bitmap = BitmapFactory.decodeByteArray(bytes,0,bytes.size,opts)
                    if (bitmap == null) { cache.delete(); null }
                    else if (max(bitmap.width,bitmap.height) <= 768) null
                    else cropPaint(context,"$id-$angle",bitmap)
                }.getOrNull()
            },upgradesPool)
        }
        val underside = try {
            context.assets.open("ships/underside/$id.webp").use { BitmapFactory.decodeStream(it) }
        } catch (_: java.io.FileNotFoundException) { null }
        val entry = fleetIndex(context).getJSONObject(id.toString())
        val name = entry.getString("file")
        val bytes = verified(name,entry.getString("digest"),"mesh")
        val geometry = if (name.endsWith(".pack")) packed(bytes)
            else bakedMesh(bytes,verified("$id.panes",entry.getString("glass"),"glass"))
        return Model(geometry,sources + CompletableFuture.completedFuture(underside), requestDetail = ::upgrades)
    }
}
