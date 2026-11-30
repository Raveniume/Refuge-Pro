package com.refuge.next

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.system.Os
import java.io.File
import java.security.MessageDigest

/** ADB-only local font installation. No access to account files or arbitrary paths. */
class LocalTypefaceProvider : ContentProvider() {
    private val root get() = File(requireNotNull(context).filesDir, "typefaces")
    private val faces = listOf("SC-400", "SC-500", "SC-600", "SC-700", "TC-400", "TC-500", "TC-600").map { "$it.ttf" }
    private fun checkShell() = check(Binder.getCallingUid() == android.os.Process.SHELL_UID)
    private fun pack(id: String?): String = requireNotNull(id).also { require(it.matches(Regex("[a-f0-9]{16}"))) }
    override fun onCreate() = true

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        checkShell()
        val parts = uri.pathSegments
        require(mode.startsWith("w") && parts.size == 2 && parts[1] in faces + "SHA256SUMS")
        val stage = File(root, pack(parts.first()) + ".pending").apply { mkdirs() }
        return ParcelFileDescriptor.open(File(stage, parts[1]), ParcelFileDescriptor.MODE_CREATE or
            ParcelFileDescriptor.MODE_TRUNCATE or ParcelFileDescriptor.MODE_WRITE_ONLY)
    }

    private fun digest(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { "%02x".format(it) }

    @Synchronized
    override fun call(method: String, arg: String?, extras: Bundle?): Bundle {
        checkShell()
        val id = pack(arg)
        val active = File(root, "active")
        val prior = active.takeIf { it.exists() }?.readText()?.trim()
        val result = Bundle()
        if (method == "status") return result.apply { putString("active", prior) }
        require(method == "activate")
        val stage = File(root, "$id.pending")
        val manifest = File(stage, "SHA256SUMS").readBytes()
        require(digest(manifest).take(16) == id)
        val lines = manifest.decodeToString().trimEnd().lines()
        require(lines.size == faces.size)
        faces.zip(lines).forEach { (name, line) ->
            val file = File(stage, name)
            require(file.length() in 1..32_000_000 && line == "${digest(file.readBytes())}  $name")
        }
        val dest = File(root, id)
        if (!dest.exists()) Os.rename(stage.path, dest.path) else stage.deleteRecursively()
        val pointer = File(root, "next").apply { writeText(id) }
        Os.rename(pointer.path, active.path)
        if (prior != null && prior != id && prior.matches(Regex("[a-f0-9]{16}"))) File(root, prior).deleteRecursively()
        return result.apply { putString("active", id) }
    }
    override fun getType(uri: Uri): String? = null
    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor? = throw UnsupportedOperationException()
    override fun insert(uri: Uri, values: ContentValues?): Uri? = throw UnsupportedOperationException()
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = throw UnsupportedOperationException()
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = throw UnsupportedOperationException()
}
