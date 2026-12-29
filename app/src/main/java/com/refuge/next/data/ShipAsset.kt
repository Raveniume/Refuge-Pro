package com.refuge.next.data

import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Request
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest

/** One content-addressed disk cache for geometry, materials and pane indices.
 * A failed origin can only be retried with the same revision and byte digest. */
internal class ShipAsset(
    private val id: Int,
    private val part: String,
    private val path: String,
    private val revision: String,
    private val digest: String,
    private val length: Int? = null,
) {
    companion object {
        fun request(link: String): Request {
            val url = link.toHttpUrl()
            return Request.Builder().url(url).apply {
                if (url.host == "api.github.com") {
                    header("Accept", "application/vnd.github.raw+json")
                }
            }.build()
        }
    }

    private val limit = length ?: 16 * 1024 * 1024

    init {
        require(id > 0 && part in setOf("mesh", "glass", "scene"))
        require(path.matches(Regex("[0-9a-zA-Z_./-]+")) && ".." !in path && !path.startsWith('/'))
        require(revision.matches(Regex("[0-9a-f]{40}")) && digest.matches(Regex("[0-9a-f]{64}")))
        require(limit in 1..16 * 1024 * 1024)
    }

    private fun valid(data: ByteArray) =
        data.size in 1..limit && (length == null || data.size == length) &&
            MessageDigest.getInstance("SHA-256").digest(data)
                .joinToString("") { "%02x".format(it) } == digest

    private fun file(directory: File) = File(directory, "v5-$id-$part-$digest")

    // Only a loading hint. resolve always checks every byte before use.
    fun present(directory: File) = length?.toLong() == file(directory).length()

    fun resolve(directory: File, get: (String, Int) -> ByteArray): ByteArray {
        val destination = file(directory)
        if (destination.length() in 1L..limit.toLong()) {
            val saved = try { destination.readBytes() } catch (_: IOException) { null }
            if (saved != null && valid(saved)) {
                destination.setLastModified(System.currentTimeMillis())
                return saved
            }
        }
        val downloaded = download(get)
        // Cache writes can fail on a full volume. Keep the verified first frame usable.
        try {
            directory.mkdirs()
            val temp = File.createTempFile("scene-", ".tmp", directory)
            try {
                temp.writeBytes(downloaded)
                Files.move(temp.toPath(), destination.toPath(), StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING)
            } finally {
                temp.delete()
            }
            FlightScenes.trim(directory)
        } catch (_: IOException) { /* The next view can try the cache again. */ }
        return downloaded
    }

    private fun download(get: (String, Int) -> ByteArray): ByteArray {
        val sources = listOf(
            "https://raw.githubusercontent.com/Raveniume/Refuge-Pro/$revision/model_data/$path",
            "https://cdn.jsdelivr.net/gh/Raveniume/Refuge-Pro@$revision/model_data/$path",
            // Large repositories can return a package-size error on a CDN edge.
            // Use the public Contents API last, preserving its anonymous quota.
            "https://api.github.com/repos/Raveniume/Refuge-Pro/contents/model_data/$path?ref=$revision",
        )
        for (url in sources) {
            try {
                val data = get(url, limit)
                if (valid(data)) return data
            } catch (_: IOException) { /* Try the other host. */ }
        }
        throw IOException("无法加载舰船模型")
    }
}
