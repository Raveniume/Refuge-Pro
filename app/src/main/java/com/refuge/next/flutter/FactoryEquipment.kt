package com.refuge.next.flutter

import android.content.Context
import com.refuge.next.data.*
import org.json.JSONObject

/** These links describe factory fitment only. A draft must never affect the Wiki. */
internal fun shipDimensionsFor(item: TerminalItem, context: Context): List<Double>? {
    if (item.category != TerminalCategory.VEHICLES) return null
    val live = ErkulLoadoutRepository.shared(context).cachedCatalog("LIVE")
    val box = live?.ships?.singleOrNull { it.optString("ref").equals(item.id, true) }?.obj("dimensions")
    val dimensions = listOf("y", "x", "z").mapNotNull { box?.number(it)?.takeIf { n -> n > 0 } }
    return dimensions.takeIf { it.size == 3 } ?: StockFittings.shared(context).dimensions(item)
}

internal fun stockShipsFor(
    item: TerminalItem, wiki: List<TerminalItem>, catalog: ErkulCatalog?,
    chinese: Boolean, translation: TranslationRepository, context: Context,
): List<Map<String,Any?>> {
    if (item.category in setOf(TerminalCategory.VEHICLES, TerminalCategory.PERSONAL, TerminalCategory.ATTACHMENTS)) return emptyList()
    val live = catalog?.takeIf { it.branch == "LIVE" }
    val index = live?.reverseIndex?.takeIf { it.length() > 0 } ?: StockFittings.shared(context).reverseIndex
    return factoryShipRows(item, wiki, index).map { ship ->
        val display = ship.localizedNames(chinese, translation)
        mapOf("id" to ship.id, "name" to display.name, "originalName" to ship.name,
            "className" to ship.className, "manufacturer" to display.manufacturer, "imageUrl" to ship.imageUrl)
    }
}

internal fun factoryShipRows(item: TerminalItem, wiki: List<TerminalItem>, index: JSONObject): List<TerminalItem> {
    val vessels = index.strings(item.id.lowercase()).mapTo(hashSetOf()) { it.lowercase() }
    return wiki.asSequence().filter { it.category == TerminalCategory.VEHICLES && !it.isWikeloEdition() }
        .filterNot { it.className?.endsWith("_Display", true) == true }
        .filter { ship ->
            ship.className?.lowercase() in vessels || (ship.ports.isNotEmpty() &&
                sameEquipmentBuild(ship.sourceVersion, item.sourceVersion) &&
                ship.ports.any { it.equippedItemId.equals(item.id, true) })
        }.distinctBy { it.className?.lowercase() ?: it.id }
        .sortedWith(compareBy({ it.manufacturer }, { it.name })).toList()
}

private val priority = listOf("主武器", "有人炮塔", "遥控炮塔", "点防御", "导弹", "护盾", "发电机", "冷却器", "量子引擎", "雷达", "维生装置")

internal fun factoryGroup(type: String?, gun: String? = null) = when (type) {
    "WeaponGun" -> when (gun) {
        "mannedTurret" -> "有人炮塔"
        "remoteOperator" -> "遥控炮塔"
        "pdc" -> "点防御"
        else -> "主武器"
    }
    "Missile", "Bomb" -> "导弹"
    "Shield" -> "护盾"
    "PowerPlant" -> "发电机"
    "Cooler" -> "冷却器"
    "QuantumDrive" -> "量子引擎"
    "Radar" -> "雷达"
    "LifeSupportGenerator" -> "维生装置"
    else -> null
}

internal fun factoryEquipmentFor(
    item: TerminalItem, wiki: List<TerminalItem>, catalog: ErkulCatalog?,
    chinese: Boolean, translation: TranslationRepository, context: Context,
): List<Map<String,Any?>> {
    if (item.category != TerminalCategory.VEHICLES) return emptyList()
    val repo = ErkulLoadoutRepository.shared(context)
    val live = catalog?.takeIf { it.branch == "LIVE" } ?: repo.cachedCatalog("LIVE")
    val summary = live?.ships?.singleOrNull { it.optString("ref").equals(item.id, true) }
    val ship = if (live != null && summary != null) repo.cachedShip(live, summary.getString("className")) else null
    val source = ship ?: repo.stockShip(item)
    val parts = if (source != null) {
        resolveErkulSlots(source, null, JSONObject()).mapNotNull { slot ->
            val part = slot.item ?: return@mapNotNull null
            val group = factoryGroup(part.optString("type"), erkulWeaponLocation(slot)) ?: return@mapNotNull null
            val id = part.optString("ref").ifBlank { return@mapNotNull null }
            Installed(id, part.optString("className"), part.itemName(), part.number("size")?.toInt(), group, EquipmentRating.read(part))
        }
    } else item.ports.mapNotNull { slot ->
        val part = slot.equippedItem ?: return@mapNotNull null
        val group = factoryGroup(slot.type ?: part.sourceType) ?: return@mapNotNull null
        Installed(part.id, part.className, part.name, part.size ?: slot.maxSize, group, EquipmentRating.read(null,part))
    }
    if (parts.isEmpty()) return emptyList()
    val directory = wiki.associateBy { it.id.lowercase() }
    return parts.groupBy { it.group to it.id }.values.sortedBy { priority.indexOf(it.first().group) }.map { group ->
        val part = group.first()
        val row = directory[part.id.lowercase()]
        val extra = if (row != null && part.rating != null) null else (live ?: StockFittings.shared(context).catalog).part(part.id, part.className)
        val category = row?.category ?: extra?.let(::erkulEquipmentCategory)
        val original = row?.name ?: part.name
        val display = displayName(original, chinese, translation, true, row?.className ?: part.className)
        mapOf("id" to part.id.takeIf { category != null }, "name" to display, "originalName" to original,
            "category" to category?.name, "size" to part.size, "count" to group.size,
            "rating" to (part.rating ?: EquipmentRating.read(extra,row))?.label(!chinese),
            "group" to part.group, "imageUrl" to row?.imageUrl, "className" to part.className)
    }
}

private data class Installed(val id: String, val className: String?, val name: String, val size: Int?, val group: String, val rating: EquipmentRating?)


internal fun factoryStatsFor(item: TerminalItem, context: Context): Map<String, String> {
    if (item.category != TerminalCategory.VEHICLES) return emptyMap()
    val live = ErkulLoadoutRepository.shared(context).cachedCatalog("LIVE")
    val source = live?.ships?.singleOrNull { it.optString("ref").equals(item.id, true) }
        ?: StockFittings.shared(context).summary(item) ?: return emptyMap()
    val flight = source.obj("flight")
    val format = java.text.NumberFormat.getNumberInstance(java.util.Locale.US)
    return buildMap {
        fun stat(label: String, value: Double?, unit: String) {
            if (value != null && value.isFinite() && value > 0) put(label, format.format(value) + unit)
        }
        stat("船体生命", source.number("hp"), " HP")
        stat("护盾容量", source.number("shieldHp"), " HP")
        stat("装甲生命", source.number("armorHealthHp"), " HP")
        stat("爆发 DPS", source.obj("dps").number("burst"), "")
        stat("SCM 速度", flight.number("scmSpeed"), " m/s")
        stat("最大航速", flight.number("maxSpeed"), " m/s")
        stat("前向加力速度", flight.number("boostSpeedForward"), " m/s")
        stat("后向加力速度", flight.number("boostSpeedBackward"), " m/s")
        stat("货舱容量", source.number("cargo"), " SCU")
    }
}
