package com.refuge.next.flutter

import com.refuge.next.data.*
import org.json.JSONObject

/**
 * Keep groups and reward probabilities separate. Candidate ships are the members of a pool, not a
 * claim that all of them appear in the same wave.
 */
internal fun contractOptions(
    data: RefugeData,
    catalog: MissionCatalog,
    row: JSONObject,
    zh: Boolean,
): Args {
    val market = data.market
    val sameVersion =
        matchingKnowledgeVersions(market.minerals.getString("version"), catalog.version)
    fun translated(s: String) = if (zh) data.translation.translate(s) else s
    fun material(o: Shipment): Args {
        val id = o.name
        val ore = sameVersion && id in market.ores
        val good =
            if (sameVersion)
                market.directory.byName[id.lowercase()]?.id?.takeIf {
                    it in market.prices().listings
                }
            else null
        val retail =
            if (sameVersion && good == null && !ore)
                market.retail.items.values.singleOrNull { it.name.equals(id, true) }
            else null
        val title =
            when {
                !zh -> id
                !sameVersion -> o.translation
                else ->
                    market.minerals.obj("labels").opt(id) as? String
                        ?: market.directory.byName[id.lowercase()]?.chinese
                        ?: retail?.chinese
                        ?: o.translation
            }
        return mapOf(
            "name" to title,
            "originalName" to id,
            "amount" to o.quantity(),
            "box" to o.box,
            "kind" to
                when {
                    ore -> "minerals"
                    good != null -> "commodities"
                    retail != null -> "retail"
                    else -> null
                },
            "id" to if (ore) id else good?.toString() ?: retail?.id,
        )
    }

    val intros =
        row.objects("requiredIntros")
            .map { requirement ->
                val found = catalog.find(requirement.optString("debugName"))
                mapOf(
                    "kind" to "missions",
                    "id" to found?.optString("id"),
                    "name" to catalog.present(found ?: requirement, "title", zh, false),
                )
            }
            .distinctBy { it["id"] ?: it["name"] }
    val needs =
        row.objects("additionalStandings").mapNotNull { standing ->
            catalog.standing(standing, "minStanding", zh)?.takeIf(String::isNotEmpty)?.let {
                mapOf("name" to translated(standing.optString("factionName")), "value" to it)
            }
        }
    fun reward(item: JSONObject): Args? {
        val name = (item.opt("name") as? String)?.takeIf { it.isNotBlank() } ?: return null
        val source =
            if (sameVersion) market.retail.items[item.optString("entityClass").lowercase()]
            else null
        val title =
            if (!zh) name
            else
                when (name) {
                    "Council Scrip" -> "议会券"
                    "MG Scrip" -> "雇佣兵公会券"
                    "Wikelo Favor" -> "维克洛人情"
                    "ASD Secure Drive" -> "ASD 安全存储盘"
                    else -> source?.chinese ?: translated(name)
                }
        return mapOf(
            "name" to title,
            "amount" to item.number("amount")?.toInt(),
            "id" to source?.id,
            "kind" to source?.let { "retail" },
        )
    }
    val prizes =
        row.objects("itemRewards").flatMap { item ->
            fun group(items: List<JSONObject>, chance: Double?): Args? {
                val parts = items.mapNotNull(::reward)
                if (parts.isEmpty()) return null
                return mapOf(
                    "items" to parts,
                    "probability" to chance?.takeIf { it in 0.0..1.0 },
                    "owner" to item.optBoolean("awardOnlyToMissionOwner"),
                    "home" to item.optBoolean("sendToPlayerHomeLocation"),
                )
            }
            if (item.optString("type") == "weighted_choice")
                item.objects("groups").mapNotNull {
                    group(it.objects("items"), it.number("probability"))
                }
            else listOfNotNull(group(listOf(item), null))
        }

    val pools = catalog.source.obj("shipPools")
    val waves =
        row.obj("shipEncounters").obj("spawnConfig").objects("groups").flatMap { formation ->
            formation.objects("waves").mapNotNull { wave ->
                val sources =
                    wave
                        .objects("slots")
                        .flatMap { pools.strings(it.optString("poolId")) }
                        .ifEmpty { pools.strings(formation.optString("poolId")) }
                        .distinct()
                if (sources.isEmpty()) return@mapNotNull null
                mapOf(
                    "faction" to (formation.opt("classification") as? String),
                    "min" to wave.number("minShips")?.toInt(),
                    "max" to wave.number("maxShips")?.toInt(),
                    "ships" to sources.map(::translated).distinct(),
                )
            }
        }
    return mapOf(
        "introductions" to intros,
        "standings" to needs,
        "deliveries" to
            catalog.shipments(row).map { list -> mapOf("orders" to list.map(::material)) },
        "rewards" to prizes,
        "encounters" to waves,
        "buyIn" to row.number("buyIn")?.takeIf { it > 0 },
    )
}
