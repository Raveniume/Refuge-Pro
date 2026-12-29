package com.refuge.next.data

import android.content.Context
import org.json.JSONObject

/** The artwork follows the entity class, while the port list belongs to a specific item/build. */
internal class WeaponViews(
    private val armory: (String)->java.io.InputStream,
    private val names: ()->List<String> = { emptyList() },
) {
    constructor(context:Context):this(
        { context.assets.open("armory/$it") },
        { context.assets.list("armory").orEmpty().toList() }
    )

    private val index by lazy {
        armory("index.json").bufferedReader().use { JSONObject(it.readText()) }
    }
    private val photos by lazy {
        armory("photos.json").bufferedReader().use { JSONObject(it.readText()) }
    }
    private val profiles by lazy {
        armory("modes.json").bufferedReader().use { JSONObject(it.readText()) }
    }
    fun photo(item: TerminalItem): String? = if (item.category == TerminalCategory.PERSONAL)
        photos.optString(item.id.lowercase()).takeIf { it.isNotBlank() } else null

    // A blueprint has its own GUID. Only its output identifies a finish.
    private val byClass by lazy {
        index.keys().asSequence().associateBy { index.getJSONObject(it).getString("class").lowercase() }
    }

    private val localizedWeapons by lazy {
        armory("extra.json").bufferedReader().use { stream ->
            org.json.JSONArray(stream.readText()).objects().associate {
                it.getString("class_name").lowercase() to it.getString("cn")
            }
        }
    }
    fun blueprintName(row: JSONObject, chinese: Boolean): String {
        val title = row.blueprintTitle(chinese)
        if (!chinese || title.any { it in '㐀'..'鿿' }) return title
        val cls = row.optString("internalName").lowercase()
        if (cls == "asad_rifle_energy_01_mag") return "K2 型步枪电池"
        return localizedWeapons[cls] ?: title
    }

    fun blueprintPhoto(row: JSONObject?): String? {
        if (row == null) return null
        val cls = row.optString("internalName").lowercase()
        val id = byClass[cls] ?: row.obj("linkedItem").optString("uuid").ifBlank {
            row.optString("thumbnailUrlHd").ifBlank { row.optString("thumbnailUrl") }
                .substringBefore('?').substringAfterLast('/').substringBefore('.')
        }.lowercase()
        return photos.optString(id).takeIf { it.isNotBlank() }
    }

    private val logos by lazy { names().filter { it.endsWith(".png") }.toSet() }
    private fun read(name: String) = armory("$name").use { it.readBytes() }
    private fun entry(item: TerminalItem): JSONObject? {
        if (item.category != TerminalCategory.PERSONAL) return null
        return index.optJSONObject(item.id)?.takeIf { it.optString("class").equals(item.className,true) }
    }
    private fun modes(item: TerminalItem) = if (buildNumber(item.sourceVersion) <= buildNumber(profiles.getString("build")))
        profiles.getJSONObject("weapons").objects(item.id.lowercase()) else emptyList()

    fun summary(item: TerminalItem): Map<String,Any?>? {
        val record = entry(item) ?: return null
        val first = modes(item).firstOrNull()
        return mapOf("kind" to record.optString("type"), "brand" to record.optString("brand"),
            "rpm" to first?.optInt("rpm")?.takeIf { it > 0 },
            "beam" to first?.takeIf { it.optString("kind")=="beam" }?.optDouble("damage"))
    }
    fun family(item: TerminalItem): String? = entry(item)?.getString("family")
    private fun preview(id: String): ByteArray? = index.optJSONObject(id)?.let { read(it.getString("image")+".webp") }
    fun view(item: TerminalItem): Map<String,Any?>? {
        val row=entry(item) ?: return null
        val brand=row.getString("brand")
        val same=sameEquipmentBuild(item.sourceVersion,row.getString("version"))
        val ports=row.getJSONObject("ports")
        val cm=row.getJSONArray("cm")
        val modes = modes(item).map { it.terminalMap() }
        return mapOf(
            "modes" to modes,
            "image" to preview(item.id), "ratio" to row.getDouble("ratio"),
            "brand" to brand,"logo" to ("$brand.png".takeIf(logos::contains)?.let(::read)),
            "maker" to item.manufacturer, "baseView" to row.optBoolean("baseView"),
            "kind" to row.optString("type"),
            "dps" to row.optDouble("dps").takeIf { same && it.isFinite() && it>0 },
            "cm" to (0..2).map(cm::getDouble),
            "ports" to if(!same) emptyList() else ports.keys().asSequence().map { key ->
                val values=ports.getJSONArray(key)
                mapOf("slot" to key,"size" to values.getInt(0),
                    "x" to values.optDouble(1).takeIf(Double::isFinite),
                    "y" to values.optDouble(2).takeIf(Double::isFinite))
            }.toList()
        )
    }
}
