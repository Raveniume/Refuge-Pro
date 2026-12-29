package com.refuge.next.data

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.zip.ZipFile

/** Local, verified projection of the public LIVE calculator. Read a single vessel on demand. */
internal class StockFittings(private val archive: ZipFile) {
    private fun read(name: String): String {
        val entry = requireNotNull(archive.getEntry("$name.json"))
        return archive.getInputStream(entry).bufferedReader().use { it.readText() }
    }

    private val manifest = JSONObject(read("catalog"))
    val version: String = manifest.getString("dataVersion")
    val revision by lazy { manifest.optJSONObject("catalogSource")?.let(::erkulRevision) }
    private val index by lazy { JSONObject(read("index")) }
    val summaries by lazy { index.objects("ships") }
    private val byId by lazy { summaries.associateBy { it.getString("ref").lowercase() } }
    private val byClass by lazy { summaries.associateBy { it.getString("className").lowercase() } }
    val reverseIndex get() = index.obj("reverseIndex")

    fun summary(item: TerminalItem): JSONObject? {
        if (item.category != TerminalCategory.VEHICLES) return null
        val exact = byId[item.id.lowercase()] ?: byClass[item.className?.lowercase()] ?: return null
        return exact.takeIf { item.className.isNullOrBlank() || it.optString("className").equals(item.className, true) }
    }

    fun dimensions(item: TerminalItem): List<Double>? {
        val box = summary(item)?.obj("dimensions") ?: return null
        return listOf("y", "x", "z").map { box.number(it)?.takeIf { n -> n > 0.0 } ?: return null }
    }

    fun vessel(id: String): JSONObject {
        require(id in byClass)
        return JSONObject(read("v/$id")).also { require(it.optString("className") == id) }
    }

    val weapons by lazy { JSONArray(read("weapons")).objects() }

    val catalog by lazy {
        val parts = manifest.strings("families").flatMap { if (it == "weapons") weapons else JSONArray(read(it)).objects() }
        erkulCatalogFromParts("LIVE", version, manifest, index, parts, offline = true, bundled = true)
    }

    companion object {
        @Volatile private var instance: StockFittings? = null
        fun shared(context: Context): StockFittings = instance ?: synchronized(this) {
            instance ?: run {
                // A regular file gives ZipFile random access without inflating every ship.
                // Recreate it from this APK once per process, never trust another build's cache.
                val file = File.createTempFile("stock-fittings-", ".zip", context.cacheDir)
                try {
                    context.assets.open("data/stock_fittings.zip").use { input ->
                        file.outputStream().use { input.copyTo(it) }
                    }
                    StockFittings(ZipFile(file)).also { instance = it }
                } finally {
                    // On Android the open descriptor remains readable until process exit.
                    file.delete()
                }
            }
        }
    }
}

internal fun erkulCatalogFromParts(
    branch: String, version: String, manifest: JSONObject, index: JSONObject,
    parts: List<JSONObject>, offline: Boolean, legacy: Boolean = false, bundled: Boolean = false,
): ErkulCatalog {
    val manufacturers = buildMap {
        for (maker in parts.filter { it.optString("category") == "Manufacturer" }) {
            for (key in listOf("className", "ref", "code")) maker.optString(key).takeIf(String::isNotBlank)
                ?.let { put(it, maker.itemName()) }
        }
    }
    return ErkulCatalog(branch, version, manifest, index.objects("ships"),
        parts.filter { it.has("className") }.associateBy { it.getString("className").lowercase() },
        manufacturers, offline, legacy, index.obj("reverseIndex"), bundled)
}
