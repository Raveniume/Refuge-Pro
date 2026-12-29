package com.refuge.next.flutter

import com.refuge.next.data.*
import org.json.JSONObject

/**
 * A rock's composition range and the local share of rock templates are distinct quantities. Never
 * present the latter as an encounter rate.
 */
internal class MiningUiBridge(data: RefugeData, private val armory: WeaponViews) {
    private val repo = TerminalKnowledgeRepository.shared(data.context)
    private val market = data.market
    private val methods = mapOf("ship" to "舰船", "hand" to "手持", "rover" to "地面载具")

    private fun JSONObject.title(zh: Boolean) = if (zh) getString("zh") else getString("key")

    private fun ore(o: JSONObject, zh: Boolean, sites: List<JSONObject>): Args {
        val key = o.getString("key")
        return mapOf(
            "id" to key,
            "name" to o.title(zh),
            "originalName" to key,
            "code" to market.directory.byName[key.lowercase()]?.code,
            "sites" to sites.distinctBy { it.getString("name") }.size,
            "facilities" to o.objects("refineries").size,
            "methods" to sites.map { it.getString("method") }.distinct(),
            "scan" to o.number("scan"),
            "ground" to o.number("ground"),
            "systems" to sites.map { it.getString("system") }.distinct().sorted(),
        )
    }

    private fun sites(o: JSONObject, a: Args) =
        o.objects("sites").filter {
            (a.string("system").isEmpty() || a.string("system") == it.getString("system")) &&
                (a.string("method").isEmpty() || a.string("method") == it.getString("method"))
        }

    // A moon can have several deposits with different terrain and sampling weights.
    // Keep those rows independent when switching from a mineral to its location.
    private fun location(a: Args, zh: Boolean): Args {
        val system = a.string("system")
        val place = a.string("place")
        val hits =
            market.ores.values.flatMap { item ->
                item
                    .objects("sites")
                    .filter {
                        it.getString("system") == system && it.getString("name") == place
                    }
                    .map { item to it }
            }
        val rows =
            hits
                .filter { (_, site) ->
                    a.string("method").isBlank() || a.string("method") == site.getString("method")
                }
                .sortedByDescending { it.second.getDouble("weight") }
                .map { (item, site) ->
                    ore(item, zh, listOf(site)) +
                        mapOf(
                            "method" to site.getString("method"),
                            "terrain" to (site.opt("terrain") as? String),
                            "min" to site.getDouble("min"),
                            "max" to site.getDouble("max"),
                            "weight" to site.getDouble("weight"),
                        )
                }
        return mapOf(
            "rows" to rows,
            "methods" to hits.map { it.second.getString("method") }.distinct(),
            "name" to hits.firstOrNull()?.second?.getString(if (zh) "zh" else "name"),
        )
    }

    private fun list(a: Args, zh: Boolean): Args {
        if (a.string("place").isNotEmpty()) return location(a, zh)
        val terms = a.terms()
        val rows =
            market.ores.values
                .mapNotNull { o ->
                    val places = sites(o, a)
                    if (
                        places.isEmpty() &&
                            (a.string("system").isNotEmpty() || a.string("method").isNotEmpty())
                    )
                        return@mapNotNull null
                    val common =
                        listOf(
                                o.title(true),
                                o.title(false),
                                o.number("scan")?.toInt()?.let { "RS $it" }.orEmpty(),
                                o.number("ground")?.toInt()?.let { "RS $it" }.orEmpty(),
                                market.directory.byName[o.getString("key").lowercase()]
                                    ?.code
                                    .orEmpty(),
                                if (o.getString("key") == "Quantainium") "量子矿物" else "",
                            )
                            .joinToString(" ", transform = ::searchFold)
                    val other = terms.filterNot { it in common }
                    val filtered =
                        if (other.isEmpty()) places
                        else
                            places.filter { site ->
                                val loc =
                                    listOf(
                                            site.getString("zh"),
                                            site.getString("name"),
                                            site.getString("system"),
                                            site.getString("method"),
                                            methods[site.getString("method")].orEmpty(),
                                        )
                                        .joinToString(" ", transform = ::searchFold)
                                other.all { it in loc }
                            }
                    if (other.isNotEmpty() && filtered.isEmpty()) return@mapNotNull null
                    ore(o, zh, filtered) +
                        if (other.isEmpty()) emptyMap()
                        else mapOf("matched" to filtered.map { it.getString("name") }.distinct())
                }
                .sortedBy { it["originalName"].toString() }
        return mapOf(
            "rows" to rows,
            "version" to market.minerals.getString("version"),
            "systems" to
                market.ores.values
                    .flatMap { it.objects("sites") }
                    .map { it.getString("system") }
                    .distinct()
                    .sorted(),
        )
    }

    private fun details(a: Args, zh: Boolean): Args {
        val item = market.ores[a.string("id")] ?: error("未找到矿物")
        val key = item.getString("key")
        val all = item.objects("sites")
        val orders = market.prices().listings
        val goods =
            listOf(key, "$key (Ore)", "$key (Raw)").mapNotNull {
                val g = market.directory.byName[it.lowercase()] ?: return@mapNotNull null
                val quotes = orders[g.id] ?: return@mapNotNull null
                g.card(zh) +
                    mapOf(
                        "sell" to quotes.maxOf { q -> q.sell / 100.0 }.takeIf { n -> n > 0 },
                        "buy" to
                            quotes.filter { q -> q.buy > 0 }.minOfOrNull { q -> q.buy / 100.0 },
                    )
            }
        return ore(item, zh, all) +
            mapOf(
                "locations" to
                    all.map { site ->
                        mapOf(
                            "name" to site.getString(if (zh) "zh" else "name"),
                            "alias" to site.getString("name"),
                            "system" to site.getString("system"),
                            "method" to site.getString("method"),
                            "min" to site.getDouble("min"),
                            "max" to site.getDouble("max"),
                            "weight" to site.getDouble("weight"),
                            "terrain" to (site.opt("terrain") as? String),
                        )
                    },
                "refineries" to
                    item.objects("refineries").map {
                        mapOf(
                            "name" to it.getString("name"),
                            "bonus" to it.getDouble("bonus"),
                            "system" to it.getString("system"),
                        )
                    },
                "goods" to goods,
                "recipes" to market.recipeCount(key),
                "grades" to market.gradeChoices(key),
                "density" to item.number("density"),
                "instability" to item.number("instability"),
                "resistance" to item.number("resistance")?.times(100),
            )
    }

    private fun refineries(a: Args, zh: Boolean): Args {
        val terms = a.terms()
        val all = market.ores.values.flatMap { o -> o.objects("refineries").map { it to o } }
        val rows =
            all.groupBy { it.first.getString("name") }
                .mapNotNull { (name, pairs) ->
                    val system = pairs.first().first.getString("system")
                    if (a.string("system").isNotEmpty() && a.string("system") != system)
                        return@mapNotNull null
                    val other = terms.filterNot { it in searchFold("$name $system") }
                    val bonuses =
                        pairs
                            .sortedByDescending { it.first.getDouble("bonus") }
                            .mapNotNull { (r, o) ->
                                if (
                                    !other.all {
                                        it in searchFold(o.title(true) + " " + o.title(false))
                                    }
                                )
                                    return@mapNotNull null
                                mapOf(
                                    "id" to o.getString("key"),
                                    "name" to o.title(zh),
                                    "bonus" to r.getDouble("bonus"),
                                )
                            }
                    if (bonuses.isEmpty()) null
                    else mapOf("name" to name, "system" to system, "bonuses" to bonuses)
                }
                .sortedBy { it["name"].toString() }
        return mapOf(
            "rows" to rows,
            "systems" to all.map { it.first.getString("system") }.distinct().sorted(),
            "processes" to
                market.directory.methods.map { m ->
                    mapOf(
                        "name" to m.getString("name"),
                        "speed" to m.getInt("rating_speed"),
                        "cost" to m.getInt("rating_cost"),
                        "yield" to m.getInt("rating_yield"),
                    )
                },
        )
    }

    private fun equipment(a: Args): Args {
        val terms = a.terms()
        val type =
            a.string("type").takeIf { it in setOf("lasers", "modules", "gadgets") } ?: "lasers"
        val rows =
            market.minerals.objects(type).mapNotNull { gear ->
                val name =
                    gear
                        .getString("name")
                        .replace("item_Mining_MiningLaser_GAMA_Hyun_S1_Name", "Hyun S1")
                val builtIn = gear.opt("vehicleBuiltIn") as? String
                val size = gear.number("size")?.toInt()
                val tag = gear.opt("type") as? String
                val key =
                    searchFold(
                        "$name ${builtIn.orEmpty()} ${tag.orEmpty()} ${size?.let { "S$it" }.orEmpty()}"
                    )
                if (!terms.all { it in key }) return@mapNotNull null
                val changes = gear.obj("modifiers")
                val stats =
                    changes
                        .keys()
                        .asSequence()
                        .mapNotNull { k ->
                            changes.number(k)?.takeUnless { it == 0.0 }?.let { k to it }
                        }
                        .toMap()
                        .toMutableMap()
                for (k in listOf("miningDamageMultiplier", "extractionMultiplier")) {
                    gear.number(k)?.takeIf { it != 1.0 }?.let { stats[k] = (it - 1.0) * 100 }
                }
                val beam = gear.obj("miningBeam")
                mapOf(
                    "name" to name,
                    "size" to size,
                    "type" to tag,
                    "builtIn" to builtIn,
                    "power" to beam.number("damagePerSecond"),
                    "range" to beam.number("fullDamageRange"),
                    "falloff" to beam.number("zeroDamageRange"),
                    "slots" to gear.number("moduleSlots")?.toInt(),
                    "charges" to gear.number("charges")?.toInt(),
                    "duration" to gear.number("lifetime"),
                    "changes" to stats,
                )
            }
        return mapOf(
            "rows" to
                when (a.string("sort")) {
                    "power" -> rows.sortedByDescending { it["power"] as? Double }
                    "slots" -> rows.sortedByDescending { it["slots"] as? Int }
                    else -> rows.sortedBy { it["name"].toString() }
                }
        )
    }

    fun call(method: String, a: Args, zh: Boolean): Args =
        when (method) {
            "mining.list" -> list(a, zh)
            "mining.ore" -> details(a, zh)
            "mining.refineries" -> refineries(a, zh)
            "mining.equipment" -> equipment(a)
            "mining.recipes" -> {
                val source = repo.craftDirectory
                val candidates =
                    source.byMaterial[a.string("id")].orEmpty().mapNotNull {
                        repo.blueprintByGuid(it, source.version)
                    }
                val terms = a.terms()
                val rows =
                    if (terms.isEmpty()) candidates
                    else
                        candidates.filter { recipe ->
                            val words =
                                searchFold(
                                    recipe.blueprintTitle(true) + " " + recipe.blueprintTitle(false)
                                )
                            terms.all { it in words }
                        }
                mapOf(
                    "total" to rows.size,
                    "rows" to
                        rows.page(a).map { plan ->
                            mapOf(
                                "id" to plan.getLong("id").toString(),
                                "name" to armory.blueprintName(plan, zh),
                                "subtitle" to plan.getString("categoryName"),
                                "imageUrl" to plan.optString("thumbnailUrl"),
                                "photo" to armory.blueprintPhoto(plan),
                                "kind" to "blueprints",
                            )
                        },
                )
            }
            else -> error("未知操作")
        }
}
