package com.refuge.next.data

import android.content.Context
import android.graphics.BitmapFactory
import okhttp3.OkHttpClient
import okhttp3.Request
import org.tukaani.xz.LZMAInputStream
import java.io.ByteArrayInputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.TimeUnit
import kotlin.math.*

/** Read only the geometry streams of the public OpenCTM v5 files. All buffers
 * are bounded. Texture maps and normals are unused by the phone renderer. */
internal object HoloMesh {
    private const val LIMIT = 16 * 1024 * 1024
    private val client by lazy {
        OkHttpClient.Builder().followRedirects(false).callTimeout(45, TimeUnit.SECONDS).build()
    }

    @Synchronized
    fun load(context: Context, model: org.json.JSONObject, paintUrl: String?): ByteArray {
        val id = model.getInt("id")
        val url = model.getString("url")
        require(id > 0 && (url.startsWith("https://media.robertsspaceindustries.com/") || url.startsWith("https://robertsspaceindustries.com/media/")) && url.endsWith(".ctm"))
        val directory = File(context.cacheDir, "ship-mesh").apply { mkdirs() }
        val file = File(directory, "v3-$id-" + url.hashCode())
        if (file.length() in 48..480000 && file.length()%48 == 0L) return file.readBytes()
        val bytes = client.newCall(Request.Builder().url(url).build()).execute().use { response ->
            require(response.isSuccessful)
            val body = requireNotNull(response.body)
            require(body.contentLength() <= LIMIT)
            val stream = body.source()
            require(!stream.request(LIMIT + 1L)) { "模型过大" }
            stream.readByteArray()
        }
        val small = paint(decode(bytes), paintUrl, id)
        file.writeBytes(small)
        directory.listFiles()?.sortedByDescending { it.lastModified() }?.drop(16)?.forEach { it.delete() }
        return small
    }

    // Bake a top-view palette into the simplified mesh. This is a projection,
    // not a UV texture. The caller supplies a trusted thumbnail from the index.
    private fun paint(raw: ByteArray, url: String?, modelId: Int): ByteArray {
        val image = if (url == null) null else runCatching {
            val request = client.newCall(Request.Builder().url(url).build())
            request.timeout().timeout(6, TimeUnit.SECONDS)
            request.execute().use { response ->
                if (response.isSuccessful) BitmapFactory.decodeStream(response.body?.byteStream()) else null
            }
        }.getOrNull()
        val source = ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN)
        val n = raw.size / 12
        val out = ByteBuffer.allocate(n*16).order(ByteOrder.LITTLE_ENDIAN).put(raw)
        var minX = 1f
        var maxX = -1f
        var minZ = 1f
        var maxZ = -1f
        for (i in 0 until n) {
            val x = source.getFloat(i*12)
            val z = source.getFloat(i*12+8)
            minX = min(minX,x)
            maxX = max(maxX,x)
            minZ = min(minZ,z)
            maxZ = max(maxZ,z)
        }
        for (i in 0 until n) {
            val pixel = if (image != null && maxX > minX && maxZ > minZ) {
                val u = (source.getFloat(i*12+8)-minZ)/(maxZ-minZ)
                val v = (source.getFloat(i*12)-minX)/(maxX-minX)
                image.getPixel((u*(image.width-1)).roundToInt(),(v*(image.height-1)).roundToInt())
            } else 0
            // The M80 has a graphite finish, unlike the usual Origin pearl white.
            val fallback = if (modelId == 315 && maxX > minX && maxZ > minZ) {
                val span = abs((source.getFloat(i*12+8)-minZ)/(maxZ-minZ) - .5f) * 2
                val station = (source.getFloat(i*12)-minX)/(maxX-minX)
                when {
                    span in 0.58f..0.64f && station in 0.15f..0.65f -> 0xffda7224.toInt()
                    span < .13f && station in 0.55f..0.77f -> 0xff142937.toInt()
                    else -> 0xff444956.toInt()
                }
            } else 0
            out.putInt(if (pixel ushr 24 > 128) pixel else fallback)
        }
        image?.recycle()
        return out.array()
    }

    internal fun decode(bytes: ByteArray): ByteArray {
        val b = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        fun marker(label: String) {
            require(label.all { it.code == b.get().toInt() })
        }
        marker("OCTM")
        require(b.int == 5)
        val mode = b.int
        val count = b.int.also { require(it in 3..850000) }
        val faces = b.int.also { require(it in 1..1500000) }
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

        // Merge each occupied cell at its centroid, preserving connectivity.
        // Use a separate output array so subsequent passes see the same vertices.
        var resolution = 64
        val ids = IntArray(count)
        while (resolution >= 4) {
            val pitch = resolution+1
            val cells = IntArray(pitch*pitch*pitch) { -1 }
            val centers = FloatArray(pts.size)
            val countAt = IntArray(count)
            for (i in ids.indices) {
                var key = 0
                for (axis in 0..2) key = key*pitch + ((pts[3*i+axis]+.5f)*resolution).toInt().coerceIn(0,resolution)
                if (cells[key] < 0) cells[key] = i
                val id = cells[key]
                ids[i] = id
                countAt[id]++
                for (axis in 0..2) centers[3*id+axis] += pts[3*i+axis]
            }
            val out = ByteBuffer.allocate(360000).order(ByteOrder.LITTLE_ENDIAN)
            val seen = HashSet<Long>()
            for (i in idx.indices step 3) {
                val a = ids[idx[i]]
                val c = ids[idx[i+1]]
                val d = ids[idx[i+2]]
                if (a == c || a == d || c == d) continue
                val first = minOf(a,c,d)
                val last = maxOf(a,c,d)
                val mid = a+c+d-first-last
                if (!seen.add((first.toLong() shl 40) or (mid.toLong() shl 20) or last.toLong())) continue
                if (seen.size > 10000) break
                for (k in intArrayOf(a,c,d)) for (axis in 0..2) out.putFloat(centers[k*3+axis]/countAt[k])
            }
            if (seen.size in 1..10000) return out.array().copyOf(out.position())
            resolution = (resolution * .76).toInt()
        }
        error("Empty CTM")
    }
}
