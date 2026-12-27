package com.refuge.next.data

import android.content.Context
import org.json.JSONObject

// Both Apollo matrix entries report 54 x 73 x 14. The deployed ship viewer
// needs the mesh bounds in metres (RSI holoviews 166 and 167, axes Z/X/Y).
internal fun hullMeasurements(name: String): List<Double>? = when (
    shipAlias(name).filter(Char::isLetterOrDigit)
) {
    // The Starlifter records transpose the length and beam axes. The 94 m
    // nose-to-tail axis is shared by the A2, C2 and M2, including paint editions.
    "a2hercules", "c2hercules", "m2hercules" -> listOf(94.0, 70.0, 23.0)
    "x1", "x1force", "x1velocity", "originx1", "originx1force", "originx1velocity" -> listOf(5.19, 1.87, 1.55)
    "nox", "noxkue", "aopoanox", "aopoanoxkue" -> listOf(5.15, 1.45, 1.32)
    "apollotriage", "apollomedivac" -> listOf(64.75, 55.01, 14.25)
    else -> null
}

/** Geometry is bundled. An artwork URL is never an RSI account request. */
internal class ShipGallery(private val catalog: JSONObject, private val art: JSONObject, editions: JSONObject = JSONObject(), holo: JSONObject = JSONObject()) {
    private fun key(value: String) = shipAlias(value).filter(Char::isLetterOrDigit)
    private val edition = Regex("""(?i)\b(?:best[ -]in[ -]show|bis|showdown)\b""")
    private val year = Regex("""\b29\d\d\b""")
    private fun base(name: String): String {
        val clean = if (edition.containsMatchIn(name)) name.replace(edition, "").replace(year, "")
            .replace(Regex("(?i)\\bEdition\\b"), "") else name
        return when (val id = key(clean)) {
            "600i" -> "600iexplorer"
            "600iexecutiveedition", "600iexe" -> "600iexecutive"
            "constellationtaurus", "constellationmk4taurus" -> "constellationmkivtaurus"
            "constellationphoenix", "constellationmk4phoenix" -> "constellationmkivphoenix"
            "constellationmk5centaurus", "constellationcentaurus" -> "constellationmkvcentaurus"
            else -> id
        }
    }

    // Share artwork within a series. Never use a family key to select geometry or a paint.
    private val families = listOf(
        "600iexplorer 600itouring 600iexecutive", "300i 315p 325a 350r",
        "avenger avengertitan avengertitanrenegade avengerwarlock avengerstalker",
        "c8pisces c8xpisces c8xpiscesexpedition c8rpisces c8rpiscesrescue",
        "guardian guardianqi guardianmx", "cutter cutterscout cutterrambler",
        "cutlass cutlassblack cutlassred cutlassblue cutlasssteel",
        "freelancer freelancermax freelancermis freelancerdur",
        "reliantkore reliantsen reliantmako relianttana", "ironclad ironcladassault",
        "kraken krakenprivateer", "pulse pulselx", "valkyrie valkyrieliberatoredition",
        "sabre sabreraven sabrecomet sabrefirebird sabreperegrine",
        "mpuvpersonnel mpuvcargo mpuvtractor mpuv1c mpuv1p",
        "starlancermax starlancertac starlancerbld", "zeusmkiicl zeusmkiies zeusmkiimr",
        "constellationmkivphoenix constellationphoenixemerald",
        "c1spirit e1spirit a1spirit d1spirit spiritd1",
    ).flatMap { group -> group.split(" ").map { it to group.substringBefore(" ") } }.toMap()

    private val models = holo.objects("models")
    fun model(id: Int) = models.single { it.getInt("id") == id }
    fun modelPaint(id: Int, angle: String = "top", small: Boolean = false): String? {
        val name = base(model(id).getString("name"))
        val source = catalog.objects("ships").singleOrNull { it.optInt("id")==id } ?: ships[name]?.singleOrNull()
        return source?.optJSONObject(if (small) "previews" else "views")?.optString(angle)
            ?.takeIf { (it.startsWith("https://scorg.tools/media/ships/") && it.endsWith(".webp")) ||
                (it.startsWith("https://cdn1.fleetviewer.link/") && it.endsWith(".png")) }
    }
    private val paints = editions.objects("entries")
    private fun paint(item: TerminalItem): JSONObject? {
        if (item.category != TerminalCategory.VEHICLES) return null
        paints.singleOrNull { item.id in it.strings("vehicleIds") || item.className in it.strings("classes") }?.let { return it }
        if (!edition.containsMatchIn(item.name)) return null
        val stamp = year.find(item.name)?.value ?: return null
        val model = base(item.name)
        return paints.singleOrNull { it.optString("year") == stamp && it.strings("models").any { name -> base(name) == model } }
    }

    fun hero(item: TerminalItem, preview: Boolean = false): String? =
        asset(paint(item)?.opt(if (preview) "preview" else "image")) ?: item.imageUrl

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
                "kind" to work.optString("kind"), "postId" to work.optString("id"),
                "width" to picture.optInt("width"), "height" to picture.optInt("height"),
                "title" to work.optString("title"), "names" to names, "source" to source,
                "url" to url, "preview" to asset(picture.opt("thumbnailUrl")), "artist" to "vmxeo",
            )
        }
    }.distinctBy { it["url"] ?: it["preview"] ?: it["source"] }
    private val byModel = works.flatMap { work ->
        (work["names"] as List<*>).filterIsInstance<String>().map { base(it) }.map { (families[it] ?: it) to work }
    }.groupBy({ it.first }, { it.second })

    fun gallery(translate: (String) -> String) = mapOf("items" to works.map { row ->
        row + ("alias" to (row["names"] as List<*>).filterIsInstance<String>().joinToString(" ", transform=translate))
    }, "source" to asset(art.opt("galleryUrl")))

    fun forShip(item: TerminalItem, liveDimensions: List<Double>? = null): Map<String,Any?> {
        if (item.category != TerminalCategory.VEHICLES) return emptyMap()
        val model = base(paint(item)?.strings("models")?.firstOrNull() ?: item.name)
        if (model.isEmpty()) return emptyMap()
        val candidates = ships[model].orEmpty()
        val ship = candidates.singleOrNull() ?: candidates.singleOrNull {
            it.optString("manufacturer").equals(item.manufacturer, true) ||
                it.optString("manufacturerCode").equals(item.className?.substringBefore('_'),true)
        }
        val modelId = (models.singleOrNull { it.optInt("id") == ship?.optInt("id") }
            ?: models.singleOrNull { base(it.optString("name")) == model })?.optInt("id")
        val views = if (modelId in HoloMesh.flightHulls) angles.filterNot { it == "iso" }.map { angle ->
            val render = "assets/flight_views/$modelId-$angle.webp"
            mapOf("angle" to angle, "url" to render, "preview" to render)
        } else angles.mapNotNull { angle ->
            val link = asset(ship?.optJSONObject("views")?.opt(angle)) ?: return@mapNotNull null
            val preview = asset(ship?.optJSONObject("previews")?.opt(angle)) ?: return@mapNotNull null
            mapOf("angle" to angle,"url" to link,"preview" to preview,
                "isoToTop" to if (angle == "oblique") (ship?.opt("isoToTop") as? Number)?.toDouble() else null,
                "credit" to if ("fleetviewer.link/" in link) "Hangar.link" else "SC Org.Tools")
        }
        fun measurement(label: String): Double? = item.details.firstOrNull { it.first == label }?.second
            ?.substringBefore(" ")?.replace(",", "")?.toDoubleOrNull()?.takeIf { it > 0 && it.isFinite() }
        fun JSONObject?.metric(k: String): Double? = (this?.opt(k) as? Number)?.toDouble()?.takeIf { it.isFinite() && it > 0 }
        val wiki = listOf("长度","宽度","高度").map { measurement(it) }
        // These upright vehicles have stale dimensions in the original ship matrix.
        // Use the XYZ spans of the corresponding RSI mesh (centimetres, Y up).
        val geometry = when (model) {
            "atls" -> listOf(2.03, 1.76, 2.86)
            "atlsgeo" -> listOf(2.63, 1.76, 2.91)
            "atlsiktiakuma" -> listOf(2.52, 2.07, 2.86)
            else -> null
        }
        val measured = hullMeasurements(model)
        val dims = measured ?: liveDimensions ?: geometry ?: if (wiki.all { it != null }) wiki else listOf("length","width","height").map { ship.metric(it) }
        val related = byModel[families[model] ?: model].orEmpty().sortedBy { it["kind"] != "crossSection" }
        // The two individual Ko-fi previews are the exterior and cutaway
        // of the same two-image set. Keep both source listings in the gallery.
        val hasPerseusSet = related.count { it["source"].toString().endsWith("/IA0A11RIG9C") && it["url"] != null } == 2
        val unique = if (hasPerseusSet) related.filterNot {
            it["url"] == null && it["title"] in setOf("RSI Perseus - Exterior", "RSI Perseus - Cross Section")
        } else related
        return mapOf(
            "manufacturer" to item.className?.substringBefore('_'),
            "modelId" to modelId,
            "measuredHull" to (measured != null && model.startsWith("apollo")),
            "views" to views, "related" to unique.distinct(), "dimensions" to dims.takeIf { v -> v.all { it != null } },
            "mass" to (measurement("整舰质量") ?: measurement("质量") ?: ship.metric("mass")),
            "source" to asset(ship?.opt("page")),
        )
    }

    companion object {
        fun read(context: Context): ShipGallery {
            fun json(name: String) = context.assets.open("data/$name.json").bufferedReader().use { JSONObject(it.readText()) }
            return ShipGallery(json("ship_views"),json("vmxeo_gallery"),json("bis_art"),json("holoviews"))
        }
    }
}
