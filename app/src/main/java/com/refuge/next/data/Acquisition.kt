package com.refuge.next.data

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

internal fun gunFamily(item: TerminalItem): String? {
    if (item.category != TerminalCategory.PERSONAL) return null
    return item.className?.lowercase()?.let {
        // The civilian P8-AR is a model in its own right. Colours follow that suffix.
        if (it.startsWith("behr_rifle_ballistic_02_civilian_")) return "behr_rifle_ballistic_02_civilian"
        if (it == "behr_rifle_ballistic_02_civilian") return it
        Regex("""^([a-z0-9]+_[a-z0-9_]+?_\d{2})(?:_[a-z0-9]+)*$""").matchEntire(it)?.groupValues?.get(1)
    }
}

internal fun displayWeaponRows(rows: List<TerminalItem>): List<TerminalItem> =
    rows.groupBy { gunFamily(it) ?: it.id }.values.map { family ->
        family.firstOrNull { it.className?.lowercase() == gunFamily(it) } ?: family.first()
    }

internal data class AcquisitionGroup(val name: String, val rows: List<Pair<String,String>>)

internal class Acquisition(private val data: JSONObject) {
    constructor(context: Context): this(context.assets.open("data/acquisition.json").bufferedReader().use { JSONObject(it.readText()) })
    private val labels = data.getJSONArray("words")
    private val targets = data.obj("items")
    val version = data.getString("version")
    fun record(item: TerminalItem): JSONObject? {
        val row = targets.optJSONObject(item.className?.lowercase() ?: return null) ?: return null
        val guid = row.optString("uuid")
        return row.takeIf { guid.isBlank() || guid.equals(item.id,true) }
    }
    fun groups(row: JSONObject, zh: Boolean, translate: (String)->String,
               includeShops: Boolean): List<AcquisitionGroup> {
        val rendered = mutableMapOf<Int,String>()
        fun word(index: Int): String = rendered.getOrPut(index) {
            val pair = labels.optJSONArray(index) ?: return@getOrPut ""
            if (!zh) pair.getString(0) else pair.optString(1).ifBlank { translate(pair.getString(0)) }
        }
        fun path(value: JSONArray?) = if (value == null) "" else (0 until value.length()).map {
            word(value.optInt(it,-1))
        }.filter { it.isNotBlank() }.distinct().joinToString(" / ")
        fun percent(p: Double) = if (!p.isFinite() || p <= 0) "" else if (p < .0001) "<0.01%" else
            String.format(Locale.US,"%.2f",p*100).trimEnd('0').trimEnd('.') + "%"
        val results = mutableListOf<AcquisitionGroup>()
        fun add(title: String, values: List<Pair<String,String>>) {
            if (values.isNotEmpty()) results.add(AcquisitionGroup(title,values.distinct()))
        }
        if (includeShops) {
            val shops = row.optJSONArray("shops") ?: JSONArray()
            add("购买地点",(0 until shops.length()).mapNotNull {
                val listing = shops.getJSONArray(it)
                val place = path(data.obj("terminals").optJSONArray(listing.optString(0)))
                if (place.isBlank()) null else place to String.format(Locale.US,"%,d aUEC",listing.getLong(1))
            })
        }
        for ((key,title) in listOf("ships" to "NPC 舰船拆取","npcs" to "NPC 携带")) {
            val entries = row.optJSONArray(key) ?: continue
            val table = data.getJSONArray(key)
            val places = table.getJSONArray(0)
            val contexts = table.getJSONArray(1)
            val sets = table.getJSONArray(2)
            val carriers = mutableListOf<Pair<String,String>>()
            val sites = mutableSetOf<String>()
            for (i in 0 until entries.length()) {
                val entry = entries.getJSONArray(i)
                val set = sets.optJSONArray(entry.optInt(2))
                val detail = if (key=="ships") "×" + entry.optInt(1) else percent(entry.optDouble(1))
                carriers.add(path(entry.optJSONArray(0)) to detail)
                if (set != null) for (j in 0 until set.length()) {
                    val ctx=contexts.optJSONArray(set.optInt(j)) ?: continue
                    val location = when (ctx.optString(0)) {
                        "ambient" -> path(places.optJSONArray(ctx.optInt(3))).ifBlank { word(ctx.optInt(1)) }
                        "contract" -> word(ctx.optInt(2)).ifBlank { word(ctx.optInt(1)) }
                        else -> word(ctx.optInt(1))
                    }
                    if (location.isNotBlank()) sites.add(location.replace(Regex("</?[^>]+>"),""))
                }
            }
            add(title,carriers)
            add(if(key=="ships") "舰船出没地点与任务" else "人员出没地点与任务",sites.map { it to "" })
        }
        val locations = row.optJSONArray("locations")
            ?: data.optJSONArray("locationSets")?.optJSONArray(row.optInt("locationSet", -1))
            ?: return results
        val places = data.getJSONArray("places")
        val sources = data.getJSONObject("groups")
        val drops = linkedMapOf<Pair<Int,Int>,Double>()
        for (i in 0 until locations.length()) {
            val entry = locations.getJSONArray(i)
            val targets = sources.optJSONArray(entry.getInt(0).toString()) ?: continue
            val p = entry.optDouble(2,0.0)
            for (j in 0 until targets.length()) {
                val key = targets.getInt(j) to entry.getInt(1)
                drops[key] = maxOf(drops[key] ?: 0.0,p)
            }
        }
        val titles=mutableMapOf<Int,String>()
        add("场景与容器",drops.entries.sortedByDescending { it.value }.map { (key,p) ->
            val site = titles.getOrPut(key.first) { path(places.optJSONArray(key.first)) }
            listOf(site,word(key.second)).filter { it.isNotBlank() }.joinToString("\n") to percent(p)
        })
        return results
    }
}

/** Unversioned community entries contribute illustrations and mission locations,
 * never prices, fitted components or combat stats. */
internal class StarGuide(private val records: JSONObject) {
    constructor(context: Context): this(context.assets.open("data/star_guide.json")
        .bufferedReader().use { JSONObject(it.readText()) })

    private fun lookup(item: TerminalItem) = records.optJSONObject(item.className?.lowercase() ?: "")
    fun image(item: TerminalItem): String? = lookup(item)?.optString("icon")
        ?.takeIf { it.startsWith("/uploads/") && ".." !in it }
        ?.let { "https://star.lglrxg.com$it" }
    fun chineseName(item: TerminalItem) = lookup(item)?.optString("cn")?.takeIf(String::isNotBlank)

    fun supplement(item: TerminalItem, groups: List<AcquisitionGroup>, includeShop: Boolean): List<AcquisitionGroup> {
        val row=lookup(item) ?: return groups
        val known=groups.flatMap { it.rows }.mapTo(mutableSetOf()) { it.first.trim() }
        return groups + buildList {
            val missions = row.strings("missions").filter { it.isNotBlank() && known.add(it) }
            if (missions.isNotEmpty()) add(AcquisitionGroup("相关任务",missions.map { it to "" }))
            val shop = row.optString("shop")
            if (includeShop && shop.isNotBlank() && groups.none { it.name=="购买地点" })
                add(AcquisitionGroup("购买地点",listOf(shop to "")))
        }
    }
}
