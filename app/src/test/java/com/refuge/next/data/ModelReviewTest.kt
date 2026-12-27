package com.refuge.next.data

import org.junit.Test
import java.io.File
import java.nio.channels.FileChannel
import java.nio.file.StandardOpenOption.*

/** Optional local render audit. Only compressed public inputs under ignored QA are read. */
class ModelReviewTest {
    @Test fun reviewAvailablePublicInputs() {
        if (System.getenv("REFUGE_MESH_REVIEW")!="1") return
        val root = File("../qa/current/meshcheck")
        if (!root.isDirectory) return
        val keys = System.getenv("REFUGE_MESH_KEYS")?.split(',')?.toSet()
        for (file in root.listFiles().orEmpty().filter { it.extension=="ctm" }) {
            if (keys != null && file.nameWithoutExtension !in keys) continue
            val target = File(root,file.nameWithoutExtension+".bin")
            if (target.exists() && target.lastModified()>maxOf(file.lastModified(),File("src/main/java/com/refuge/next/data/HoloMesh.kt").lastModified())) continue
            val model = try { HoloMesh.decode(file.readBytes()) } catch (e: Exception) {
                throw AssertionError("Could not decode ${file.name}",e)
            }
            val vertices = model.vertices
            val indices = model.indices
            require(vertices.remaining() % 20 == 0 && indices.remaining() % 12 == 0)
            val header = java.nio.ByteBuffer.allocate(4).order(java.nio.ByteOrder.LITTLE_ENDIAN)
            header.putInt(vertices.remaining()/20)
            header.rewind()
            FileChannel.open(target.toPath(),CREATE,WRITE,TRUNCATE_EXISTING).use {
                for (part in listOf(header,vertices,indices)) while (part.hasRemaining()) it.write(part)
            }
        }
    }
}
