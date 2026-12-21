package com.refuge.next.data

import android.content.Context
import android.net.Uri
import java.io.File
import java.io.InputStream
import java.security.MessageDigest
import java.util.zip.ZipFile
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONObject

/** A document is copied to private storage before validation. Only known
 * immutable assets are extracted, never arbitrary paths from a ZIP entry. */
internal object HerculesPack {
    private val lock = Mutex()
    private const val MAX_PACK = 64L * 1024 * 1024
    private const val MAX_ENTRY = 48L * 1024 * 1024

    private fun manifest(context: Context) = context.assets.open("data/hercules-pack.json")
        .bufferedReader().use { JSONObject(it.readText()) }

    private fun directory(context: Context, files: JSONObject) =
        File(context.noBackupFilesDir,"hercules-" + files.getString("164.uvmesh").take(16))

    fun installed(context: Context): File? = directory(context,manifest(context)).takeIf { it.isDirectory }

    fun included(context: Context): Boolean = context.assets.list("ships")?.contains("164.uvmesh") == true

    suspend fun install(context: Context, uri: Uri) = lock.withLock {
        require(uri.scheme == "content") { "请选择大力神模型包" }
        val files = manifest(context)
        val dest = directory(context,files)
        val archive = File.createTempFile("hercules-", ".zip",context.cacheDir)
        val staging = File(context.noBackupFilesDir,"hercules-stage")
        try {
            context.contentResolver.openInputStream(uri)!!.use { copyChecked(it,archive,MAX_PACK) }
            require(staging.isDirectory || staging.mkdir())
            verifyAndUnpack(archive,staging,files)
            // A previously verified directory is immutable. A failed import must
            // leave it untouched, including when the provider is interrupted.
            check(dest.isDirectory || staging.renameTo(dest))
            HoloMesh.invalidateHercules()
        } finally {
            archive.delete()
            if (staging.exists()) {
                files.keys().forEach { File(staging,it).delete() }
                staging.delete()
            }
        }
    }

    internal fun verifyAndUnpack(archive: File, staging: File, expected: JSONObject) {
        ZipFile(archive).use { zip ->
            require(zip.size() == expected.length())
            for (name in expected.keys()) {
                val entry = requireNotNull(zip.getEntry(name))
                require(entry.size in 1..MAX_ENTRY)
                val digest = zip.getInputStream(entry).use { copyChecked(it,File(staging,name),entry.size) }
                require(digest == expected.getString(name)) { "模型包内容与版本不符" }
            }
        }
    }

    private fun copyChecked(source: InputStream, target: File, limit: Long): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val data = ByteArray(65536)
        var total = 0L
        target.outputStream().buffered().use { out ->
            while (true) {
                val n = source.read(data)
                if (n < 0) break
                total += n
                require(total <= limit)
                out.write(data,0,n)
                digest.update(data,0,n)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it.toInt() and 255) }
    }
}
