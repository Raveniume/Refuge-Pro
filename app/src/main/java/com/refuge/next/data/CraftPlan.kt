package com.refuge.next.data

import java.math.BigDecimal
import java.util.Locale
import org.json.JSONArray
import org.json.JSONObject

/**
 * Keep the calculator independent of network availability and never persist repeated, very large
 * quality profile matrices returned by the detail API.
 */
internal fun checkedBlueprint(
    data: JSONObject,
    id: Long,
    version: String,
    summary: JSONObject?,
): JSONObject {
    check(data.getLong("id") == id) { "蓝图编号不一致" }
    check(data.optString("dataVersion", version) == version) { "蓝图版本已更新，请刷新" }
    val guid = (data.opt("recordGuid") as? String)?.takeIf { it.isNotBlank() }
    check(guid != null && (summary == null || guid.equals(summary.getString("recordGuid"), true))) {
        "蓝图已更换"
    }
    val slots = data.getJSONArray("slots").objects()
    check(
        slots.isNotEmpty() && slots.map { it.getInt("slotIndex") }.distinct().size == slots.size
    ) {
        "蓝图材料不完整"
    }
    slots.forEach { slot ->
        val options = slot.getJSONArray("options").objects()
        check(options.isNotEmpty())
        options.forEach { opt ->
            check(
                opt.opt("materialName") is String &&
                    opt.getString("materialName").isNotBlank() &&
                    (opt.number("standardCargoUnits") ?: opt.number("quantity") ?: 0.0) > 0 &&
                    opt.optInt("minQuality") in 0..1000
            ) {
                "蓝图材料不完整"
            }
            opt.remove("qualityProfile")
        }
    }
    for (key in listOf("baseStats", "weaponRawStats", "weaponPorts")) data.remove(key)
    return data.put("dataVersion", version).put("_cacheVersion", version)
}

internal data class CraftEffect(
    val name: String,
    val delta: Double,
    val additive: Boolean,
    val key: String,
) {
    fun formatted(): String {
        val amount = if (kotlin.math.abs(delta) < .005) 0.0 else delta
        val value =
            String.format(Locale.US, if (amount == 0.0) "%.2f" else "%+.2f", amount)
                .trimEnd('0')
                .trimEnd('.')
        return if (additive) value else "$value%"
    }
}

internal fun craftEffects(option: JSONObject, quality: Int, chinese: Boolean): List<CraftEffect> {
    val raw = option.opt("modifiers")
    val rows =
        if (raw is JSONArray) raw.objects()
        else if (raw is String) runCatching { JSONArray(raw).objects() }.getOrDefault(emptyList())
        else emptyList()
    return rows
        .groupBy { it.optString("property") }
        .mapNotNull { (id, ranges) ->
            val range =
                ranges.firstOrNull { quality in it.optInt("startQuality")..it.optInt("endQuality") }
                    ?: return@mapNotNull null
            val start = range.optInt("startQuality")
            val end = range.optInt("endQuality")
            val fraction = if (end == start) 0.0 else (quality - start).toDouble() / (end - start)
            val low = range.number("modifierAtStart") ?: return@mapNotNull null
            val high = range.number("modifierAtEnd") ?: return@mapNotNull null
            val value = low + fraction * (high - low)
            val additive = range.optString("modifierType").equals("additive", true)
            val delta = if (additive) value else (value - 1.0) * 100
            val label = range.opt(if (chinese) "property_cn" else "property_en") as? String
            val name =
                label?.takeIf { it.isNotBlank() }
                    ?: id.replace(Regex("([a-z])([A-Z])"), "$1 $2").replace('_', ' ')
            CraftEffect(name, delta, additive, id)
        }
}

internal data class MaterialPick(
    val slot: JSONObject,
    val option: JSONObject,
    val index: Int,
    val quality: Int,
    val quantity: BigDecimal,
    val volume: Boolean,
) {
    val material: String = option.getString("materialName")

    fun quantityText() = quantity.stripTrailingZeros().toPlainString() + if (volume) " SCU" else ""
}

internal class CraftPlan(blueprint: JSONObject, requested: Int, selection: Map<*, *>?) {
    val count = requested.coerceIn(1, 999)
    val seconds = blueprint.optLong("craftTimeSeconds").takeIf { it in 1..86_400_000 }?.times(count)
    val slots =
        blueprint.objects("slots").map { slot ->
            val key = slot.getInt("slotIndex").toString()
            val options = slot.objects("options")
            val value = selection?.get(key) as? Map<*, *>
            val index =
                value?.get("option")?.toString()?.toIntOrNull()?.takeIf { it in options.indices }
                    ?: 0
            val item = options[index]
            val minimum = item.optInt("minQuality").coerceIn(0, 1000)
            val quality =
                ((value?.get("quality") as? Number)?.toInt() ?: 500).coerceIn(minimum, 1000)
            val scu = item.number("standardCargoUnits")
            val units = BigDecimal.valueOf(scu ?: item.getDouble("quantity")) * count.toBigDecimal()
            MaterialPick(slot, item, index, quality, units, scu != null)
        }
    val shopping =
        slots
            .groupBy { Triple(it.material, it.volume, it.quality) }
            .values
            .map { same ->
                same
                    .first()
                    .copy(
                        quantity = same.fold(BigDecimal.ZERO) { sum, pick -> sum + pick.quantity }
                    )
            }
    val volume =
        shopping
            .filter { it.volume }
            .fold(BigDecimal.ZERO) { sum, pick -> sum + pick.quantity }
            .stripTrailingZeros()
            .toPlainString()
}
