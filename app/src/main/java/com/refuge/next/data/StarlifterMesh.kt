package com.refuge.next.data

import java.io.DataInputStream
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Lossless, ordered subsets of a single UV pool. C2 drops the chin mount.
 * M2 retains it. The additional ventral batteries belong only to A2. */
internal object StarlifterMesh {
    private data class Range(val vertices: Int, val indices: Int, val glass: Int)

    private fun DataInputStream.range(signature: Int): Range {
        fun little() = Integer.reverseBytes(readInt())
        require(little() == signature)
        return Range(little(),little(),little()).also {
            require(it.vertices in 3..1100000 && it.indices in 3..5100000 && it.indices % 3 == 0)
            require(it.glass in 3..it.indices && it.glass % 3 == 0)
        }
    }

    private fun ByteArray.keeps(i: Int) =
        (this[i ushr 3].toInt() and (1 shl (i and 7))) != 0

    private fun buffer(length: Int) =
        ByteBuffer.allocateDirect(length).order(ByteOrder.LITTLE_ENDIAN)

    fun read(id: Int, open: (Int) -> InputStream): HoloMesh.Geometry {
        require(id in 162..164)
        DataInputStream(open(164)).use { source ->
            val full = source.range(0x31565552)
            val points = ByteArray((full.vertices + 7) / 8)
            val faces = ByteArray((full.indices / 3 + 7) / 8)
            val selected = if (id == 164) full else DataInputStream(open(id)).use { mask ->
                val r = mask.range(0x32565552)
                require(r.vertices <= full.vertices && r.indices <= full.indices)
                // The build verifier checks the reconstructed stream's digest.
                mask.readFully(ByteArray(32))
                mask.readFully(points)
                mask.readFully(faces)
                require(mask.read() == -1)
                r
            }
            val vertices = buffer(selected.vertices * 28)
            val indices = buffer(selected.indices * 4)
            val scratch = ByteArray(28 * 2048)
            if (id == 164) {
                for (target in listOf(vertices,indices)) {
                    while (target.hasRemaining()) {
                        val size = minOf(scratch.size,target.remaining())
                        source.readFully(scratch,0,size)
                        target.put(scratch,0,size)
                    }
                }
            } else {
                val remap = IntArray(full.vertices) { -1 }
                var rank = 0
                for (start in 0 until full.vertices step 2048) {
                    val n = minOf(2048,full.vertices - start)
                    source.readFully(scratch,0,n*28)
                    var run = 0
                    for (i in 0 until n) {
                        if (points.keeps(start+i)) {
                            remap[start+i] = rank++
                        } else {
                            if (i > run) vertices.put(scratch,run*28,(i-run)*28)
                            run = i+1
                        }
                    }
                    if (n > run) vertices.put(scratch,run*28,(n-run)*28)
                }
                val words = ByteBuffer.wrap(scratch).order(ByteOrder.LITTLE_ENDIAN).asIntBuffer()
                val batch = IntArray(3 * 4096)
                val out = indices.asIntBuffer()
                for (start in 0 until full.indices/3 step 4096) {
                    val n = minOf(4096,full.indices/3-start)
                    source.readFully(scratch,0,n*12)
                    words.rewind()
                    words.get(batch,0,n*3)
                    var written = 0
                    for (i in 0 until n) {
                        if (!faces.keeps(start+i)) continue
                        for (j in 0..2) {
                            val value = remap[batch[3*i+j]]
                            require(value >= 0)
                            batch[written++] = value
                        }
                    }
                    out.put(batch,0,written)
                }
                require(!out.hasRemaining())
                indices.position(indices.limit())
            }
            require(!vertices.hasRemaining() && !indices.hasRemaining() && source.read() == -1)
            vertices.rewind()
            indices.rewind()
            return HoloMesh.Geometry(vertices,indices,baked=true,uv=true,glassIndices=selected.glass)
        }
    }
}
