package com.refuge.next.data

import com.refuge.next.data.HoloMesh.Geometry
import java.io.ByteArrayInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.*
import org.tukaani.xz.LZMAInputStream

/** Offline conversion only. Android reads the checked, preprocessed model. */
internal object OpenCtm {
    private const val LIMIT = 16 * 1024 * 1024
    private fun buffer(size: Int) = ByteBuffer.allocateDirect(size).order(ByteOrder.LITTLE_ENDIAN)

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
