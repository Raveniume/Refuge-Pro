package com.refuge.next.data

import java.io.ByteArrayOutputStream
import java.io.File
import java.security.MessageDigest
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class FlightScenesTest {
    @get:Rule val folder = TemporaryFolder()

    private fun container(prefix: String): ByteArray {
        val out = ByteArrayOutputStream()
        ZipOutputStream(out).use { zip ->
            for (tag in listOf(".hull", "-seams.webp", "-marks.webp", "-logo.webp")) {
                val value = tag.toByteArray()
                val header = ZipEntry(prefix + tag)
                header.method = ZipEntry.STORED
                header.size = value.size.toLong()
                header.crc = CRC32().apply { update(value) }.value
                zip.putNextEntry(header)
                zip.write(value)
                zip.closeEntry()
            }
        }
        return out.toByteArray()
    }

    private fun catalog(bytes: ByteArray): FlightScenes {
        val digest = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        return FlightScenes.parse(JSONObject().put("version","live").put("revision","f".repeat(40))
            .put("scenes", JSONObject().put("93", JSONObject().put("entity","test_request")
                .put("bytes",bytes.size).put("sha256",digest))))
    }

    @Test fun downloadAndVerifiedCacheAreSpecificToTheBuildAndVariant() {
        val bytes = container("93")
        val repo = catalog(bytes)
        assertNull(repo.approved(93, "test_request", "other"))
        assertNull(repo.approved(93, "test_request_lux", "live"))
        assertNull(repo.approved(39, "test_request", "live"))
        val model = checkNotNull(repo.approved(93,"TEST_REQUEST","live"))
        val dir = folder.newFolder("meshes")
        assertFalse(model.present(dir))
        assertEquals("93-${model.digest.take(16)}.hull", model.firstViewName)
        val next = model.copy(digest = "0".repeat(64))
        assertNotEquals(model.firstViewName, next.firstViewName)
        assertArrayEquals(bytes, model.resolve(dir) { url,size ->
            assertTrue(url.endsWith("/model_data/flight/93.flight"))
            assertEquals(bytes.size,size)
            bytes
        })
        assertTrue(model.present(dir))
        assertFalse(next.present(dir))
        val cached = model.resolve(dir) { _,_-> error("already cached") }
        assertArrayEquals(bytes, cached)
        assertEquals(".hull",model.unpack(cached).first().decodeToString())
        assertTrue(runCatching { model.unpack(container("94")) }.isFailure)
        val file = dir.listFiles()!!.single()
        file.writeBytes(ByteArray(bytes.size))
        assertTrue(runCatching { model.resolve(dir){_,_-> bytes.copyOf(13) } }.isFailure)
        assertArrayEquals(bytes,model.resolve(dir){_,_->bytes})
        assertEquals(1,dir.listFiles()!!.size)
    }

    @Test fun secondHostMustDeliverExactlyTheSamePublishedScene() {
        val raw = container("93")
        val scene = checkNotNull(catalog(raw).approved(93,"test_request","live"))
        for (offline in listOf(true,false)) {
            val dir = folder.newFolder()
            val urls = mutableListOf<String>()
            val result = scene.resolve(dir) { link, size ->
                urls.add(link)
                assertTrue(link.contains(scene.revision))
                assertTrue(link.endsWith("/model_data/flight/93.flight"))
                if (urls.size == 1) {
                    if (offline) throw java.io.IOException("unreachable")
                    ByteArray(size)
                } else raw
            }
            assertArrayEquals(raw,result)
            assertEquals(listOf("raw.githubusercontent.com","cdn.jsdelivr.net"),
                urls.map { java.net.URI(it).host })
            assertArrayEquals(raw,scene.resolve(dir) { _,_ -> error("already cached") })
        }
        val noSpace = folder.newFile()
        assertArrayEquals(raw,scene.resolve(noSpace) { _,_ -> raw })
    }

    @Test fun contentsFallbackRequestsThePinnedBinaryWithoutAccountHeaders() {
        val bytes = container("93")
        val scene = checkNotNull(catalog(bytes).approved(93,"test_request","live"))
        val dir = folder.newFolder()
        val hosts = mutableListOf<String>()
        val result = scene.resolve(dir) { link, limit ->
            val request = ShipAsset.request(link)
            hosts += request.url.host
            assertNull(request.header("Authorization"))
            assertNull(request.header("Cookie"))
            assertEquals(bytes.size, limit)
            if (request.url.host != "api.github.com") {
                assertNull(request.header("Accept"))
                throw java.io.IOException("HTTP 403")
            }
            assertEquals("/repos/Raveniume/Refuge-Pro/contents/model_data/flight/93.flight",
                request.url.encodedPath)
            assertEquals(scene.revision, request.url.queryParameter("ref"))
            assertEquals("application/vnd.github.raw+json", request.header("Accept"))
            bytes
        }
        assertEquals(listOf("raw.githubusercontent.com","cdn.jsdelivr.net","api.github.com"), hosts)
        assertArrayEquals(bytes,result)
        assertArrayEquals(bytes,scene.resolve(dir) { _,_-> error("cache miss") })
        val empty = folder.newFolder()
        val invalid = runCatching { scene.resolve(empty) { _, limit -> ByteArray(limit) } }
        assertTrue(invalid.isFailure)
        assertTrue(empty.listFiles()!!.isEmpty())
    }

    @Test fun newestPbrAndLegacyMeshesShareOneBudget() {
        val dir = folder.newFolder("budget")
        fun part(name: String, time: Long) = dir.resolve(name).apply {
            writeBytes(ByteArray(6))
            setLastModified(time)
        }
        val old = part("v5-12-mesh-a", 10000)
        val active = part("v4-13-model-a", 30000)
        val scene = part("v5-23-scene-b", 60000)
        val transfer = part("scene-test.tmp", 70000)
        FlightScenes.trim(dir, 12)
        assertFalse(old.exists())
        assertTrue(active.exists() && scene.exists() && transfer.exists())
    }

    @Test fun centaurusKeepsFourSeparateEngineBanksInBothResolutions() {
        val assets = File("src/main/assets")
        val catalog = FlightScenes.parse(JSONObject(assets.resolve("data/flight_scenes.json").readText()))
        val current = JSONObject(assets.resolve("data/flight_scenes.json").readText()).getString("version")
        val scene = checkNotNull(catalog.approved(325, "rsi_constellation_mk5_centaurus", current))
        val full = scene.unpack(File("../model_data/flight/325.flight").readBytes()).first()
        val small = assets.resolve("flight_previews/${scene.firstViewName}").readBytes()
        for (bytes in listOf(full, small)) {
            val g = HoloMesh.packed(bytes, painted = true, layered = true)
            // Count referenced blue exhaust vertices only in the four aft
            // sockets. The lower pair sit farther outboard than the upper.
            val indices = g.indices.asIntBuffer()
            val v = g.vertices
            val banks = List(4) { mutableSetOf<Int>() }
            repeat(g.materialCounts!!.first()) {
                val base = indices.get() * 16
                val z = v.getShort(base + 4) / 64000f
                if (z !in .12f..0.37f) return@repeat
                val x = v.getShort(base) / 64000f
                val y = v.getShort(base + 2) / 64000f
                val upper = y in 0.05f..0.095f && kotlin.math.abs(x) in 0.09f..0.20f
                val lower = y in -0.075f..-0.02f && kotlin.math.abs(x) in 0.16f..0.265f
                if (!upper && !lower) return@repeat
                if ((v.get(base+11).toInt() and 255) - (v.get(base+9).toInt() and 255) > 49)
                    banks[(if (upper) 0 else 2) + (if (x < 0) 0 else 1)].add(base)
            }
            for (bank in banks) assertTrue("Engine vertices: ${banks.map { it.size }}", bank.size > 40)
        }
    }

    @Test fun eachApprovedHullMatchesAWikiIdAndItsShippedRangeTable() {
        val data = File("src/main/assets/data")
        val doc = JSONObject(data.resolve("flight_scenes.json").readText())
        val catalog = FlightScenes.parse(doc)
        val wiki = JSONObject(data.resolve("wiki_directory.json").readText()).getJSONArray("vehicles")
        val records = (0 until wiki.length()).map { wiki.getJSONObject(it) }
        val gallery = JSONObject(data.resolve("holoviews.json").readText())
            .objects("models").associate { it.getInt("id") to it.getString("name") }
        val list = doc.getJSONObject("scenes")
        for (key in list.keys()) {
            val code = key.toInt()
            val name = list.getJSONObject(key).getString("entity")
            val row = records.single {
                it.optString("class_name").equals(name,true) && it.optString("version") == doc.getString("version")
            }
            val scene = checkNotNull(catalog.approved(code,name,row.getString("version")))
            val matrixId = row.optInt("id")
            when {
                matrixId == code || matrixId in gallery -> assertEquals(name, matrixId, scene.gallery)
                code < 500000 -> {
                    // Retaliator and ATLS IKTI Akuma have different (or
                    // missing) RSI matrix IDs. Check the actual gallery name.
                    val published = row.getString("name").lowercase().removePrefix(name.substringBefore('_') + " ")
                    assertEquals(name, published, gallery.getValue(code).lowercase())
                }
                else -> assertEquals(name, code, scene.gallery)
            }
            if (scene.bundled) continue
            val bytes = File("../model_data/flight/$code.flight").readBytes()
            val hull = scene.unpack(scene.resolve(folder.root) { _,_->bytes }).first()
            val geometry = HoloMesh.packed(hull,painted=true,layered=true)
            assertTrue(geometry.materialCounts!!.first()>0)
            assertEquals(geometry.materialCounts.sum()*4,geometry.indices.limit())
        }
    }
}
