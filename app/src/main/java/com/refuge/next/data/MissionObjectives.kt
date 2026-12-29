package com.refuge.next.data

import java.math.BigDecimal
import org.json.JSONArray
import org.json.JSONObject

internal data class Shipment(
    val name: String,
    val translation: String,
    val low: Double,
    val high: Double,
    val volume: Boolean,
    val box: Int?,
) {
    fun label(zh: Boolean) = if (zh) translation.ifBlank { name } else name

    fun quantity(): String {
        fun n(v: Double) = BigDecimal.valueOf(v).stripTrailingZeros().toPlainString()
        val range = if (high > low) n(low) + "–" + n(high) else n(low)
        return range + if (volume) " SCU" else ""
    }
}

/**
 * Every inner group is required together. Outer arrays represent alternatives. A zero maximum means
 * the listed amount is fixed, not a 0 SCU order.
 */
internal fun MissionCatalog.shipments(row: JSONObject): List<List<Shipment>> {
    val groups =
        when (val input = row.opt("haulingOrders") ?: return emptyList()) {
            is JSONArray -> listOf(input)
            is JSONObject -> {
                if (input.optString("type") != "or") return emptyList()
                val choices = input.optJSONArray("options") ?: return emptyList()
                (0 until choices.length()).mapNotNull(choices::optJSONArray)
            }
            else -> return emptyList()
        }
    return groups
        .mapNotNull { group ->
            group
                .objects()
                .mapNotNull order@{ item ->
                    val info =
                        source.obj("resourcePools").optJSONObject(item.optString("resource"))
                            ?: return@order null
                    val name = info.opt("name") as? String ?: return@order null
                    val volume = item.number("minSCU") != null
                    val low =
                        item.number(if (volume) "minSCU" else "minAmount") ?: return@order null
                    val high = item.number(if (volume) "maxSCU" else "maxAmount") ?: low
                    // Some translations include an English alias and food attributes
                    // on subsequent lines. Neither belongs in a shipment quantity.
                    val translated =
                        translated(info.optString("nameKey"), name)
                            .lineSequence()
                            .first()
                            .trim()
                            .let { title ->
                                val alias =
                                    when (name) {
                                        "Sunset Berries" -> "Sunset Berry"
                                        "Corundum" -> "Corundom"
                                        else -> name
                                    }
                                if (title.length > alias.length && title.endsWith(alias, true))
                                    title.dropLast(alias.length).trimEnd()
                                else title
                            }
                            .ifBlank { name }
                    Shipment(
                        name,
                        translated,
                        low,
                        maxOf(low, high),
                        volume,
                        item.number("maxContainerSize")?.toInt()?.takeIf { it > 0 },
                    )
                }
                .takeIf { it.isNotEmpty() && it.size == group.length() }
        }
        .takeIf { it.size == groups.size }
        .orEmpty()
}

// A subset of the pools contain editor identifiers instead of POI labels.
// Keep the region and settlement number so two different places stay distinct.
internal fun JSONObject.missionLocation(zh: Boolean): String? {
    val raw = (opt("name") as? String)?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    if ('_' !in raw && !raw.startsWith('@')) return raw
    val region =
        (opt("moon") as? String) ?: (opt("planet") as? String) ?: (opt("system") as? String)
    fun area(en: String, cn: String) = listOfNotNull(region, if (zh) cn else en).joinToString("  ")
    return when {
        raw == "@generic_locations_blank" -> null
        raw == "@mission_location_pyro_0001" -> region
        raw.startsWith("@RR_") ->
            raw.removePrefix("@RR_").substringBefore("_Clinic").replace('_', '-') +
                if (raw.endsWith("_Clinic")) (if (zh) "  诊所" else "  Clinic") else ""
        raw.startsWith("JumpPoint_") ->
            raw.substringAfter('_').replace("-", " → ") + if (zh) "  跳跃点" else "  Jump point"
        raw.startsWith("UGF_Drug_") -> area("Underground drug lab", "地下制毒厂")
        raw.startsWith("TheCollectorsAsteriod_") -> area("Collector’s asteroid", "收藏家的小行星")
        raw.startsWith("AsteroidClusters_") -> area("Asteroid clusters", "小行星群")
        raw.startsWith("Cave_Unoccupied") -> area("Unoccupied cave", "无人洞穴")
        raw.startsWith("Cave_Occupied") ->
            when {
                raw.endsWith("_Ninetails") -> area("Nine Tails cave", "九尾帮洞穴")
                raw.endsWith("_Dusters") -> area("Dusters cave", "沙尘帮洞穴")
                else -> area("Occupied cave", "有人活动的洞穴")
            }
        raw.startsWith("Inhabited_Derelict_") -> {
            val name =
                when {
                    "_NineTails_" in raw -> area("Nine Tails settlement", "九尾帮聚落")
                    "_Outlaw_" in raw -> area("Outlaw settlement", "法外聚落")
                    else -> area("Civilian settlement", "平民聚落")
                }
            val number = raw.substringAfterLast('_')
            if (number.toIntOrNull() != null) "$name $number" else name
        }
        raw == "P6 L1_Habs" -> if (zh) "P6-L1  居住区" else "P6-L1  Habs"
        raw.startsWith("RestStop_Pyro_Rundown_RR_P3_LEO_Orb_") ->
            when {
                raw.endsWith("_Refin") ->
                    if (zh) "Pyro III  轨道精炼厂" else "Pyro III  Orbital refinery"
                else -> if (zh) "Pyro III  轨道商店" else "Pyro III  Orbital dealer"
            }
        else -> raw.removePrefix("@").replace('_', ' ').trim().ifEmpty { null }
    }
}

private val contractMarkers = Regex("""\[([A-Z][A-Z0-9_ ]*)]""")
private val localizedMarkers =
    mapOf(
        "SYSTEM" to "星系",
        "LOCATION" to "任务地点",
        "LOCATION1" to "地点 1",
        "LOCATION2" to "地点 2",
        "LOCATION01" to "地点 1",
        "LOCATION02" to "地点 2",
        "LOCATION 1" to "地点 1",
        "LOCATION 2" to "地点 2",
        "LOCATION 3" to "地点 3",
        "LOCATION 4" to "地点 4",
        "DESTINATION" to "目的地",
        "DESTINATIONS" to "目的地",
        "MULTITOOL" to "多功能工具",
        "MAX_SCU" to "货箱规格",
        "CLAIM" to "编号",
        "SHIP" to "舰船",
        "TARGET" to "目标",
        "CONTRACTOR" to "委托方",
        "VEHICLE" to "载具",
        "OWNER" to "所有者",
        "RARITY" to "稀有度",
        "ITEM" to "物品",
        "ITEM1" to "物品",
        "OBJECTS" to "任务物品",
        "PICKUP1" to "取货点",
        "PICKUPLOCATION" to "取货点",
        "NUMBEROFHAULINGORDERS" to "订单数",
        "DANGER" to "难度",
        "APPROVAL_CODE" to "授权码",
        "FUELTYPE" to "燃料",
        "REFUELREQUEST" to "加油需求",
        "CREATURE" to "生物",
        "MINEABLETYPE" to "矿石类型",
        "STORENAME" to "商店",
        "RESOURCES" to "资源",
        "TOTAL" to "合计",
        "SCRIPAMOUNT" to "代币数量",
        "MISSINGPERSONLIST" to "失踪人员",
        "SIGN_OFF" to "署名",
        "MONITOR_COUNT" to "监控器数量",
        "TRANSITNAMESHORT" to "交通站点",
        "DESCRIPTIONSETUP" to "任务说明",
        "CARGOGRADETOKEN" to "货物规模",
        "SHIPSTORY" to "舰船资料",
        "GIFTSENDER" to "寄件人",
        "REWARDVALUE_WANTED1" to "悬赏",
        "SINGLETOMULTITOKEN" to "运输安排",
        "MULTITOSINGLETOKEN" to "运输安排",
    )

/**
 * Preserve the source and translation strings for auditing. Only substitute a value into the
 * visible text if that objective has one unambiguous value.
 */
internal fun MissionCatalog.present(
    row: JSONObject,
    field: String,
    zh: Boolean,
    markup: Boolean = true,
): String {
    val base = if (markup) markedText(row, field, zh) else text(row, field, zh)
    if ('[' !in base) return base
    return base.replace(contractMarkers) { token ->
        val kind = token.groupValues[1]
        val value =
            when (kind) {
                "SYSTEM" -> systems(row).singleOrNull()
                "SCRIPAMOUNT" ->
                    row.obj("propertyValues").number("ScripAmount")?.toInt()?.toString()
                "LOCATION" -> locations(row, "locations", zh).singleOrNull()
                "DESTINATION" -> locations(row, "destinations", zh).singleOrNull()
                "NUMBEROFHAULINGORDERS" ->
                    row.obj("propertyValues").number("NumberOfHaulingOrders")?.toInt()?.toString()
                "CONTRACTOR" -> text(row, "contractorName", zh)
                "MAX_SCU" ->
                    row.obj("tokenSubstitutions").let {
                        val key = it.optString("MissionMaxSCUSize", it.optString("MaxSCUSize"))
                        Regex("""^@FreightElevator_(\d+)SCU$""")
                            .find(key)
                            ?.groupValues
                            ?.get(1)
                            ?.plus(" SCU")
                    }
                else -> null
            }
        when {
            !value.isNullOrBlank() -> if (markup) "<EM4>$value</EM4>" else value
            zh -> localizedMarkers[kind]?.let { if (markup) "[$it]" else it } ?: token.value
            else -> token.value
        }
    }
}

internal fun MissionCatalog.systems(row: JSONObject): List<String> {
    val listed = row.strings("availableSystems")
    if (listed.isNotEmpty()) return listed
    return when (row.obj("tokenSubstitutions").optString("System")) {
        "@StantonSystem" -> listOf("Stanton")
        "@PyroSystem" -> listOf("Pyro")
        "@Nyx_Star" -> listOf("Nyx")
        else -> emptyList()
    }
}

internal fun MissionCatalog.routeHint(row: JSONObject, zh: Boolean): String {
    fun short(key: String): String? {
        val names = locations(row, key, zh)
        return names.firstOrNull()?.let { if (names.size == 1) it else "$it +${names.size-1}" }
    }
    val places = listOfNotNull(short("locations"), short("destinations")).distinct()
    val choices = shipments(row)
    val shipment = choices.firstOrNull()?.firstOrNull()
    if (shipment != null) {
        val suffix =
            when {
                choices.size > 1 -> if (zh) "  ${choices.size} 选 1" else " (1 of ${choices.size})"
                choices.first().size > 1 -> " +${choices.first().size-1}"
                else -> ""
            }
        return shipment.label(zh) + " " + shipment.quantity() + suffix
    }
    if (places.isNotEmpty()) return places.joinToString(" → ")
    return row.strings("pyroRegion").joinToString(" / ")
}
