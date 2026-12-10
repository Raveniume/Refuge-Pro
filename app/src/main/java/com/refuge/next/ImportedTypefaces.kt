package com.refuge.next

import android.content.Context
import android.graphics.fonts.Font
import android.net.Uri
import android.system.Os
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.UUID

/** Copies only user-selected OpenType faces into this application's private storage. */
internal object ImportedTypefaces {
    private const val MAX_BYTES = 40 * 1024 * 1024

    fun install(context: Context, selection: List<Uri>) {
        require(selection.size in 1..16) { "请选择苹方 TTF 或 OTF 文件" }
        val root = File(context.filesDir, "typefaces").apply { mkdirs() }
        val staging = File(root, UUID.randomUUID().toString() + ".pending").apply { check(mkdir()) }
        val manifest = sortedMapOf<String, String>()
        try {
            for (uri in selection) {
                val bytes = requireNotNull(context.contentResolver.openInputStream(uri)).use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(32 * 1024)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        require(output.size() + count <= MAX_BYTES)
                        output.write(buffer, 0, count)
                    }
                    output.toByteArray()
                }
                val face = normalizePingFang(bytes)
                check(face !in manifest)
                val file = File(staging, face).apply { writeBytes(bytes) }
                Font.Builder(file).build()
                manifest[face] = digest(bytes)
            }
            val id = digest(manifest.entries.joinToString("\n") { "${it.value}  ${it.key}" }.toByteArray()).take(16)
            val active = File(root, "active")
            val old = active.takeIf(File::isFile)?.readText()?.trim()
            val destination = File(root, id)
            if (!destination.isDirectory) Os.rename(staging.path, destination.path)
            val pointer = File.createTempFile("active-", ".tmp", root)
            try {
                pointer.writeText(id)
                Os.rename(pointer.path, active.path)
            } finally { pointer.delete() }
            if (old != null && old != id && old.matches(Regex("[a-f0-9]{16}"))) File(root, old).deleteRecursively()
        } catch (_: Exception) {
            throw IllegalArgumentException("请选择苹方 TTF 或 OTF 文件")
        } finally { staging.deleteRecursively() }
    }

    private fun digest(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { "%02x".format(it) }

    /** The owner's SC fonts all declare weight 400. Preserve outlines and use the
     * PostScript face name to assign the same weights as the desktop installer. */
    internal fun normalizePingFang(bytes: ByteArray): String {
        val b = ByteBuffer.wrap(bytes).order(ByteOrder.BIG_ENDIAN)
        fun ushort(i: Int) = b.getShort(i).toInt() and 0xffff
        require(b.getInt(0) in listOf(0x00010000, 0x4f54544f))
        val count = ushort(4)
        require(count in 1..256 && 12 + count * 16 <= bytes.size)
        data class Table(val record: Int, val offset: Int, val length: Int)
        val tables = (0 until count).associate { i ->
            val record = 12 + i * 16
            val offset = b.getInt(record + 8)
            val length = b.getInt(record + 12)
            require(offset >= 0 && length >= 0 && offset.toLong() + length <= bytes.size)
            bytes.decodeToString(record, record + 4) to Table(record, offset, length)
        }
        require("cmap" in tables && ("glyf" in tables || "CFF " in tables || "CFF2" in tables))
        val names = tables.getValue("name")
        val n = names.offset
        val records = ushort(n + 2)
        val strings = n + ushort(n + 4)
        require(6 + records * 12 <= names.length)
        val face = (0 until records).firstNotNullOfOrNull { i ->
            val r = n + 6 + i * 12
            if (ushort(r + 6) != 6 || ushort(r) !in listOf(0, 3)) return@firstNotNullOfOrNull null
            val start = strings + ushort(r + 10)
            val length = ushort(r + 8)
            require(start >= n && start.toLong() + length <= n + names.length)
            String(bytes, start, length, Charsets.UTF_16BE).lowercase().replace(Regex("[ -]"), "")
                .takeIf { it.startsWith("pingfangsc") || it.startsWith("pingfangtc") || it.startsWith("pingfanghk") }
        } ?: error("Not a PingFang face")
        val region = if (face.startsWith("pingfangsc")) "SC" else "TC"
        val weight = when (face.removePrefix("pingfang").drop(2)) {
            "medium" -> 500
            "semibold", "bold" -> 600
            "heavy" -> 700
            "light" -> 300
            "thin" -> 200
            "ultralight", "extralight" -> 100
            "regular", "" -> 400
            else -> error("Unknown face")
        }
        val os = tables.getValue("OS/2")
        val head = tables.getValue("head")
        require(os.length >= 64 && head.length >= 54)
        b.putShort(os.offset + 4, weight.toShort())
        val flags = when (weight) { 700 -> 0x20; 400 -> 0x40; else -> 0 }
        b.putShort(os.offset + 62, ((ushort(os.offset + 62) and 0x60.inv()) or flags).toShort())
        b.putShort(head.offset + 44, ((ushort(head.offset + 44) and 1.inv()) or (if (weight >= 700) 1 else 0)).toShort())
        fun checksum(start: Int, length: Int): Int {
            var sum = 0
            var i = 0
            while (i + 4 <= length) { sum += b.getInt(start + i); i += 4 }
            var shift = 24
            while (i < length) { sum += (bytes[start + i].toInt() and 255) shl shift; shift -= 8; i++ }
            return sum
        }
        b.putInt(head.offset + 8, 0)
        for (t in listOf(head, os)) b.putInt(t.record + 4, checksum(t.offset, t.length))
        b.putInt(head.offset + 8, 0xb1b0afbaL.toInt() - checksum(0, bytes.size))
        return "$region-$weight.ttf"
    }
}
