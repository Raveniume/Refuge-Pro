package com.refuge.next.data

import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.Bitmap
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executors
import java.lang.ref.SoftReference
import okhttp3.OkHttpClient
import okhttp3.Request
import org.tukaani.xz.LZMAInputStream
import java.io.ByteArrayInputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.TimeUnit
import kotlin.math.*

/** Every ship has onboard paint. Only the larger mesh library and optional HD maps use the cache. */
internal object HoloMesh {
    private const val LIMIT = 16 * 1024 * 1024
    private val client by lazy {
        OkHttpClient.Builder().recordNetwork().followRedirects(false).callTimeout(45, TimeUnit.SECONDS).build()
    }

    class Geometry(val vertices: ByteBuffer, val indices: ByteBuffer, val baked: Boolean, val packed: Boolean = false,
        val uv: Boolean = false, val glassIndices: Int = 0)
    class Model(val geometry: Geometry, val paint: List<CompletableFuture<Bitmap?>>,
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

    private fun download(url: String, limit: Int, seconds: Long): ByteArray {
        val call = client.newCall(Request.Builder().url(url).build())
        call.timeout().timeout(seconds, TimeUnit.SECONDS)
        return call.execute().use { response ->
            require(response.isSuccessful)
            val body = requireNotNull(response.body)
            require(body.contentLength() <= limit && !body.source().request(limit + 1L))
            body.source().readByteArray()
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

    private fun packed(bytes: ByteArray, painted: Boolean = false): Geometry {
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
                val n = header.int
                val count = header.int
                require(n in 3..1580000 && count in 3..5100000 && count % 3 == 0)
                val vertices = read(n * if (painted) 12 else 10)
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
                Geometry(vertices, indices, baked = painted, packed = true)
            }
        }
    }

    private fun textured(context: Context,id: Int): Model? {
        if (id !in 162..164) return null
        val geo = context.assets.open("ships/$id.uvmesh").use { source ->
            val input = java.io.DataInputStream(source)
            fun int() = Integer.reverseBytes(input.readInt())
            require(int() == 0x31565552) // RUV1
            val n = int()
            val count = int()
            val glass = int()
            require(n in 3..1100000 && count in 3..5100000 && count%3 == 0 && glass in 0..count && glass%3 == 0)
            val scratch = ByteArray(65536)
            fun block(length: Int): ByteBuffer {
                val out = buffer(length)
                while (out.hasRemaining()) {
                    val bytes = min(out.remaining(),scratch.size)
                    input.readFully(scratch,0,bytes)
                    out.put(scratch,0,bytes)
                }
                out.rewind()
                return out
            }
            Geometry(block(n*28),block(count*4),true,uv = true,glassIndices = glass)
                .also { require(input.read() == -1) }
        }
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
    private var recent: SoftReference<Pair<Int,Model>>? = null

    // Prepare the packaged model off the GL queue.
    private val downloads = Executors.newFixedThreadPool(2)
    private val pending = mutableMapOf<Int, CompletableFuture<Model>>()
    private var requested = 0

    @Synchronized
    fun load(context: Context, id: Int): CompletableFuture<Model> {
        requested = id
        recent?.get()?.takeIf { it.first == id }?.let { return CompletableFuture.completedFuture(it.second) }
        pending[id]?.let { return it }
        val app = context.applicationContext
        val task = CompletableFuture.supplyAsync({ read(app, id) }, downloads)
        pending[id] = task
        task.whenComplete { model, failure ->
            synchronized(this) {
                if (pending[id] === task) {
                    pending.remove(id)
                    if (requested == id && failure == null) recent = SoftReference(id to model)
                }
            }
        }
        return task
    }

    fun warm(context: Context, id: Int): Boolean {
        val metered = context.getSystemService(android.net.ConnectivityManager::class.java).isActiveNetworkMetered
        if (id !in flightHulls && id !in 162..164 && id !in 7..10 && metered && !File(context.cacheDir,"ship-mesh").listFiles().orEmpty().any {
                it.name.startsWith("v5-$id-mesh-") || it.name.startsWith("v4-$id-model-") }) return false
        load(context,id)
        return true
    }

    private val decodeLock = Any()
    private fun onboardPaint(context: Context, id: Int) = listOf("top", "side").map { angle ->
        CompletableFuture.supplyAsync<Bitmap?>({
            context.assets.open("ships/paint/$id-$angle.webp").use { BitmapFactory.decodeStream(it) }
        }, paintPool)
    }

    private const val ASSET_BASE = "https://raw.githubusercontent.com/Raveniume/Refuge-Pro/3a8266d5c30dcf123a186c761767060288db5885/model_data/"

    private fun read(context: Context, id: Int): Model {
        if (id in flightHulls) {
            val raw = context.assets.open("ships/flight/$id.hull").use { it.readBytes() }
            // The fixed Wolf assembly has its own surface colors. The registered
            // hulls use the exact top/profile plates used to calibrate their vertices.
            return Model(packed(raw, painted = true), if (id == 302 || id == 305) emptyList() else onboardPaint(context, id))
        }
        textured(context,id)?.let { return it }
        val gallery = ShipGallery.read(context)
        val official = gallery.model(id).getString("url")
        require((official.startsWith("https://media.robertsspaceindustries.com/") ||
            official.startsWith("https://robertsspaceindustries.com/media/")) && official.endsWith(".ctm"))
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
            if (id in 7..10) return context.assets.open("ships/" + name.removeSuffix(".gz")).use { it.readBytes() }
            val file = File(directory,"v5-$id-$key-$digest")
            fun valid(raw: ByteArray) = java.security.MessageDigest.getInstance("SHA-256")
                .digest(raw).joinToString("") { "%02x".format(it) } == digest
            if (file.length() in 1..LIMIT.toLong()) {
                val saved = file.readBytes()
                if (valid(saved)) { file.setLastModified(System.currentTimeMillis()); return saved }
                file.delete()
            }
            val bytes = download(ASSET_BASE + name,LIMIT,18)
            require(valid(bytes))
            val tmp = File.createTempFile("asset-", ".tmp", directory)
            try { tmp.writeBytes(bytes); tmp.renameTo(file) } finally { tmp.delete() }
            return bytes
        }
        // A data-saving connection must never leave a blue/grey unpainted hull.
        // Decode the local maps on a separate queue so a stalled CDN can't block them.
        val views = listOf("top","side")
        val sources = onboardPaint(context, id)
        // Only an explicit 3D open starts the optional high resolution transfer.
        // A metered connection can still use both views; first paint never waits on it.
        fun upgrades(): List<CompletableFuture<Bitmap?>> = if (id in 7..10 || id in setOf(140,141,217,223,315,327)) emptyList() else views.map { angle ->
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
        val entry = fleetIndex(context).optJSONObject(id.toString())
        val geometry = try {
            if (entry == null) null else {
                val name = entry.getString("file")
                val bytes = verified(name,entry.getString("digest"),"mesh")
                if (name.endsWith(".pack")) packed(bytes)
                else bakedMesh(bytes,verified("$id.panes",entry.getString("glass"),"glass"))
            }
        } catch (_: Exception) { null } ?: synchronized(decodeLock) {
            try { decode(cached("model",official,LIMIT,40)) }
            catch (failure: Exception) {
                File(directory,"v4-$id-model-"+official.hashCode()).delete()
                throw failure
            }
        }
        var space = 0L
        directory.listFiles()?.sortedByDescending { it.lastModified() }?.forEach {
            space += it.length()
            if (!it.name.endsWith(".tmp") && (space > 160L*1024*1024 || !it.name.startsWith("v4-") && !it.name.startsWith("v5-"))) it.delete()
        }
        return Model(geometry,sources + CompletableFuture.completedFuture(underside), ::upgrades)
    }

    internal fun decode(bytes: ByteArray): Geometry {
        val b = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        fun marker(label: String) {
            require(label.all { it.code == b.get().toInt() })
        }
        marker("OCTM")
        require(b.int == 5)
        val mode = b.int
        val count = b.int.also { require(it in 3..1100000) }
        val faces = b.int.also { require(it in 1..1700000) }
        b.position(32)
        val comment = b.int.also { require(it in 0..65536) }
        b.position(b.position()+comment)

        fun unpack(label: String, n: Int, stride: Int): IntArray {
            marker(label)
            val size = b.int
            val property = b.get()
            val dict = b.int
            require(size in 1..b.remaining() && dict in 1..LIMIT)
            val input = ByteArrayInputStream(bytes, b.position(), size)
            b.position(b.position()+size)
            val words = IntArray(n)
            // CTM uses raw LZMA without an end marker. Byte planes are stored MSB first.
            LZMAInputStream(input, 4L*n, property, dict).use { stream ->
                stream.enableRelaxedEndCondition()
                val plane = ByteArray(n / stride)
                for (shift in 24 downTo 0 step 8) for (channel in 0 until stride) {
                    var pos = 0
                    while (pos < plane.size) {
                        val read = stream.read(plane, pos, plane.size-pos)
                        require(read > 0)
                        pos += read
                    }
                    var i = channel
                    for (value in plane) {
                        words[i] = words[i] or ((value.toInt() and 255) shl shift)
                        i += stride
                    }
                }
            }
            return words
        }
        val pts: FloatArray
        val idx: IntArray
        when (mode) {
            0x32474D -> {
                marker("MG2H")
                val precision = b.float
                b.float
                val low = FloatArray(3) { b.float }
                val high = FloatArray(3) { b.float }
                val div = IntArray(3) { b.int.also { require(it in 1..65536) } }
                val step = FloatArray(3) { (high[it]-low[it])/div[it] }
                val values = unpack("VERT", count*3, 3)
                val grid = unpack("GIDX", count, 1)
                var cell = 0
                var x = 0
                pts = FloatArray(count*3)
                for (i in grid.indices) {
                    cell += grid[i]
                    x = values[i*3] + if (grid[i] == 0) x else 0
                    var pos = cell
                    for (axis in 0..2) {
                        val coordinate = if (axis == 0) x else values[i*3+axis]
                        pts[i*3+axis] = low[axis] + pos % div[axis] * step[axis] + precision * coordinate
                        pos /= div[axis]
                    }
                }
                idx = unpack("INDX", faces*3, 3)
            }
            0x31474D -> {
                idx = unpack("INDX", faces*3, 3)
                val xyz = unpack("VERT", count*3, 1)
                pts = FloatArray(xyz.size) { Float.fromBits(xyz[it]) }
            }
            0x574152 -> {
                marker("INDX")
                idx = IntArray(faces*3) { b.int }
                marker("VERT")
                pts = FloatArray(count*3) { b.float }
            }
            else -> error("Unsupported CTM compression")
        }
        if (mode != 0x574152) for (i in idx.indices step 3) {
            if (i > 0) idx[i] += idx[i-3]
            idx[i+1] += if (i > 0 && idx[i] == idx[i-3]) idx[i-2] else idx[i]
            idx[i+2] += idx[i]
        }
        require(idx.all { it in 0 until count })
        val lo = FloatArray(3) { Float.MAX_VALUE }
        val hi = FloatArray(3) { -Float.MAX_VALUE }
        for (i in pts.indices) {
            val v = pts[i]
            require(v.isFinite())
            lo[i%3] = min(lo[i%3],v)
            hi[i%3] = max(hi[i%3],v)
        }
        val extent = (0..2).maxOf { hi[it]-lo[it] }
        require(extent.isFinite() && extent > 0)
        for (i in pts.indices) pts[i] = ((pts[i]-lo[i%3]) - (hi[i%3]-lo[i%3])*.5f)/extent

        return surface(pts,idx)
    }

    // A UV seam often has two vertex IDs with identical coordinates. Share the
    // shading normal across such seams, but split the index again at hard edges.
    // Positions are never moved. Cap extra vertices on very dense assets.
    internal fun surface(pts: FloatArray, idx: IntArray): Geometry {
        val count = pts.size / 3
        val maxGroups = count + min(count + 2048, 480000)
        val heads = IntArray(Integer.highestOneBit(count)*2) { -1 }
        val source = IntArray(maxGroups)
        val next = IntArray(maxGroups)
        val normals = FloatArray(maxGroups*3)
        val lengths = FloatArray(maxGroups)
        var groups = 0
        var splits = 0
        var written = 0
        for (i in idx.indices step 3) {
            val a = idx[i]*3
            val b = idx[i+1]*3
            val c = idx[i+2]*3
            val x = pts[b]-pts[a]; val y = pts[b+1]-pts[a+1]; val z = pts[b+2]-pts[a+2]
            val u = pts[c]-pts[a]; val v = pts[c+1]-pts[a+1]; val w = pts[c+2]-pts[a+2]
            val nx = y*w-z*v; val ny = z*u-x*w; val nz = x*v-y*u
            val area = sqrt(nx*nx+ny*ny+nz*nz)
            if (area < 1e-12f) continue
            // Square-root area weights suppress small slivers without letting
            // large panels dominate smooth highlights along a curved hull.
            val weight = 1f/sqrt(area)
            for (j in i..i+2) {
                val original = idx[j]*3
                val hash = ((pts[original]*1000000).roundToInt()*73856093 xor
                    ((pts[original+1]*1000000).roundToInt()*19349663) xor
                    ((pts[original+2]*1000000).roundToInt()*83492791)) and (heads.size-1)
                var g = heads[hash]
                var previous = -1
                var closest = -Float.MAX_VALUE
                val capped = splits >= maxGroups-count
                while (g>=0) {
                    val at = source[g]
                    if (pts[at]==pts[original] && pts[at+1]==pts[original+1] && pts[at+2]==pts[original+2]) {
                        val k = 3*g
                        val dot = normals[k]*nx+normals[k+1]*ny+normals[k+2]*nz
                        if (dot >= .707107f*area*lengths[g]) break
                        if (capped) {
                            val alignment = dot / lengths[g]
                            if (alignment > closest) {
                                closest = alignment
                                previous = g
                            }
                        } else previous = g
                    }
                    g = next[g]
                }
                if (g < 0 && previous >= 0 && capped) {
                    // Reuse the closest available normal without averaging
                    // opposing faces to zero when the split budget is exhausted.
                    g = previous
                    if (closest <= 0f) {
                        idx[written++] = g
                        continue
                    }
                }
                if (g<0) {
                    if (previous>=0) splits++
                    g = groups++
                    source[g] = original
                    next[g] = heads[hash]
                    heads[hash] = g
                }
                val k = 3*g
                normals[k]+=nx*weight; normals[k+1]+=ny*weight; normals[k+2]+=nz*weight
                lengths[g]=sqrt(normals[k]*normals[k]+normals[k+1]*normals[k+1]+normals[k+2]*normals[k+2])
                idx[written++] = g
            }
        }
        require(written>0)
        val vertices = buffer(groups*20)
        for (i in 0 until groups) {
            val pos = source[i]
            for (k in pos..pos+2) vertices.putFloat(pts[k])
            val length = max(.0000001f,lengths[i])
            for (k in 3*i..3*i+2) vertices.put((127*normals[k]/length).roundToInt().toByte())
            vertices.put(0).putInt(-1)
        }
        vertices.rewind()
        val indices = buffer(written*4)
        indices.asIntBuffer().put(idx,0,written)
        return Geometry(vertices,indices,false)
    }
}
