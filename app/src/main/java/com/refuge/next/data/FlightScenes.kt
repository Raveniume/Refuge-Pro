package com.refuge.next.data

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream

/** Opt-in by gallery ID, game class and LIVE build. No family or skin aliases. */
internal class FlightScenes private constructor(
    private val build: String,
    private val entries: Map<Int, Scene>,
) {
    internal data class Scene(
        val id: Int,
        val entity: String,
        val bytes: Int,
        val digest: String,
        val revision: String,
        val gallery: Int = id,
    ) {
        val bundled get() = bytes == 0
        val firstViewName get() = "$id-${digest.take(16)}.hull"

        private fun asset(): ShipAsset {
            require(!bundled)
            return ShipAsset(id, "scene", "flight/$id.flight", revision, digest, bytes)
        }

        fun present(directory: File) = bundled || asset().present(directory)

        fun resolve(directory: File, get: (String, Int) -> ByteArray): ByteArray =
            asset().resolve(directory, get)

        fun unpack(data: ByteArray): List<ByteArray> = ZipInputStream(data.inputStream()).use { zip ->
            val parts = listOf(".hull", "-seams.webp", "-marks.webp", "-logo.webp").map { suffix ->
                val entry = requireNotNull(zip.nextEntry)
                require(entry.name == "$id$suffix" && entry.method == ZipEntry.STORED &&
                    entry.size in 1..bytes.toLong())
                val contents = ByteArray(entry.size.toInt())
                java.io.DataInputStream(zip).readFully(contents)
                require(zip.read() == -1)
                contents
            }
            require(zip.nextEntry == null)
            parts
        }
    }

    private val byClass = entries.values.associateBy { it.entity.lowercase() }

    // Game classes identify playable variants even without an RSI gallery ID.
    fun forItem(item: TerminalItem, galleryId: Int?): Scene? {
        if (item.sourceVersion != build) return null
        val scene = byClass[item.className?.lowercase()] ?: return null
        return scene.takeIf { galleryId == null || galleryId == it.gallery }
    }

    // Store rows have an RSI ship-matrix ID but no build or game class.
    // A variant that only shares artwork cannot supply its own dimensions here.
    fun forMatrix(id: Int): Scene? = entries[id]?.takeIf { it.gallery == id && id in 1 until 500000 }

    fun approved(id: Int, entity: String?, version: String?) = entries[id]?.takeIf {
        build == version && it.entity.equals(entity, ignoreCase = true)
    }

    companion object {
        private const val CAPACITY = 160L * 1024 * 1024
        private val commit = Regex("[0-9a-f]{40}")
        private val sha256 = Regex("[0-9a-f]{64}")
        @Volatile private var cached: FlightScenes? = null

        fun read(context: Context): FlightScenes = cached ?: synchronized(this) {
            cached ?: runCatching {
                context.assets.open("data/flight_scenes.json").bufferedReader().use { parse(JSONObject(it.readText())) }
            }.getOrElse { FlightScenes("", emptyMap()) }.also { cached = it }
        }

        internal fun parse(doc: JSONObject): FlightScenes {
            val build = doc.getString("version")
            val revision = doc.optString("revision")
            val items = doc.getJSONObject("scenes")
            val models = items.keys().asSequence().associate { key ->
                val entry = items.getJSONObject(key)
                val id = key.toInt()
                val size = entry.optInt("bytes")
                val hash = entry.optString("sha256")
                val entity = entry.getString("entity")
                require(id > 0 && entity.isNotBlank())
                if (size == 0) require(id in HoloMesh.layeredHulls)
                else require(size in 1..8 * 1024 * 1024 && sha256.matches(hash) && commit.matches(revision))
                val gallery = entry.optInt("gallery", id)
                require(gallery == id || (id >= 500000 && gallery in 1 until 500000))
                id to Scene(id, entity, size, hash, revision, gallery)
            }
            require(models.values.distinctBy { it.entity.lowercase() }.size == models.size)
            return FlightScenes(build, models)
        }

        @Synchronized
        internal fun trim(directory: File, limit: Long = CAPACITY) {
            var used = 0L
            directory.listFiles()?.sortedByDescending { it.lastModified() }?.forEach { item ->
                if (!item.isFile || item.name.endsWith(".tmp")) return@forEach
                if ((!item.name.startsWith("v4-") && !item.name.startsWith("v5-")) || item.length() > limit - used) {
                    item.delete()
                } else {
                    used += item.length()
                }
            }
        }
    }
}
