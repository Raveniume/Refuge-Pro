package com.refuge.next.data

import android.content.Context
import org.json.JSONObject

/** Only the index is bundled. An artwork URL is never an RSI account request. */
internal class ShipGallery(private val catalog: JSONObject, private val art: JSONObject) {
    private fun key(value: String) = shipAlias(value).filter(Char::isLetterOrDigit)
    private val ships = catalog.objects("ships").groupBy { key(it.optString("name")) }
    private val angles = listOf("oblique","top","side","front","back","iso")

    private fun asset(value: Any?): String? = (value as? String)?.takeIf {
        it.startsWith("https://") && it.length < 4096
    }

    private val works = art.objects("works").flatMap { work ->
        val source = asset(work.opt("sourceUrl")) ?: asset(work.opt("hubUrl"))
        val names = work.strings("shipNames")
        val media = work.objects("media").ifEmpty { listOf(JSONObject()) }
        media.mapNotNull { picture ->
            val url = asset(picture.opt("imageUrl"))
            if (url == null && source == null) null else mapOf(
                "title" to work.optString("title"), "names" to names, "source" to source,
                "url" to url, "preview" to asset(picture.opt("thumbnailUrl")), "artist" to "vmxeo",
            )
        }
    }.distinctBy { it["url"] ?: it["preview"] ?: it["source"] }
    private val byModel = works.flatMap { work ->
        (work["names"] as List<*>).filterIsInstance<String>().map { key(it) to work }
    }.groupBy({ it.first }, { it.second })

    fun gallery(translate: (String) -> String) = mapOf("items" to works.map { row ->
        row + ("alias" to (row["names"] as List<*>).filterIsInstance<String>().joinToString(" ", transform=translate))
    }, "source" to asset(art.opt("galleryUrl")))

    fun forShip(item: TerminalItem): Map<String,Any?> {
        if (item.category != TerminalCategory.VEHICLES) return emptyMap()
        val model = key(item.name)
        if (model.isEmpty()) return emptyMap()
        val candidates = ships[model].orEmpty()
        val ship = candidates.singleOrNull() ?: candidates.singleOrNull {
            it.optString("manufacturer").equals(item.manufacturer, true) ||
                it.optString("manufacturerCode").equals(item.className?.substringBefore('_'),true)
        }
        val views = angles.mapNotNull { angle ->
            val link = asset(ship?.optJSONObject("views")?.opt(angle)) ?: return@mapNotNull null
            val preview = asset(ship?.optJSONObject("previews")?.opt(angle)) ?: return@mapNotNull null
            mapOf("angle" to angle,"url" to link,"preview" to preview,
                "credit" to if ("fleetviewer.link/" in link) "Hangar.link" else "SC Org.Tools")
        }
        fun measurement(label: String): Double? = item.details.firstOrNull { it.first == label }?.second
            ?.substringBefore(" ")?.replace(",", "")?.toDoubleOrNull()?.takeIf { it > 0 && it.isFinite() }
        fun JSONObject?.metric(k: String): Double? = (this?.opt(k) as? Number)?.toDouble()?.takeIf { it.isFinite() && it > 0 }
        val wiki = listOf("长度","宽度","高度").map { measurement(it) }
        val dims = if (wiki.all { it != null }) wiki else listOf("length","width","height").map { ship.metric(it) }
        val related = byModel[model].orEmpty() + if (model in setOf("600iexplorer","600itouring","600iexecutive")) byModel["600i"].orEmpty() else emptyList()
        // The two individual Ko-fi previews are the exterior and cutaway
        // of the same two-image set. Keep both source listings in the gallery.
        val hasPerseusSet = related.count { it["source"].toString().endsWith("/IA0A11RIG9C") && it["url"] != null } == 2
        val unique = if (hasPerseusSet) related.filterNot {
            it["url"] == null && it["title"] in setOf("RSI Perseus - Exterior", "RSI Perseus - Cross Section")
        } else related
        return mapOf(
            "views" to views, "related" to unique.distinct(), "dimensions" to dims.takeIf { v -> v.all { it != null } },
            "mass" to (measurement("整舰质量") ?: measurement("质量") ?: ship.metric("mass")),
            "source" to asset(ship?.opt("page")),
        )
    }

    companion object {
        fun read(context: Context): ShipGallery {
            fun json(name: String) = context.assets.open("data/$name.json").bufferedReader().use { JSONObject(it.readText()) }
            return ShipGallery(json("ship_views"),json("vmxeo_gallery"))
        }
    }
}
