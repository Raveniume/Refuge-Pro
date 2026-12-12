package com.refuge.next.data

import org.json.JSONObject
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.util.Locale

private data class GameFact(val group: String, val label: String, val path: String, val unit: String)
private val vehicleFacts = listOf(
    GameFact("生命与防护", "船体生命", "health", " HP"),
    GameFact("生命与防护", "护盾容量", "shield.hp", " HP"),
    GameFact("生命与防护", "装甲生命", "armor.health", " HP"),
    GameFact("生命与防护", "护盾恢复", "shield.regeneration", " HP/s"),
    GameFact("生命与防护", "再生时间", "shield.regeneration_time", " s"),
    GameFact("飞行性能", "SCM 速度", "speed.scm", " m/s"),
    GameFact("飞行性能", "最大航速", "speed.max", " m/s"),
    GameFact("飞行性能", "前向加力速度", "speed.boost_forward", " m/s"),
    GameFact("飞行性能", "后向加力速度", "speed.boost_backward", " m/s"),
    GameFact("飞行性能", "加速至 SCM", "speed.zero_to_scm", " s"),
    GameFact("飞行性能", "SCM 制动时间", "speed.scm_to_zero", " s"),
    GameFact("飞行性能", "加速至极速", "speed.zero_to_max", " s"),
    GameFact("飞行性能", "极速制动时间", "speed.max_to_zero", " s"),
    GameFact("姿态机动", "俯仰", "agility.pitch", " °/s"),
    GameFact("姿态机动", "偏航", "agility.yaw", " °/s"),
    GameFact("姿态机动", "滚转", "agility.roll", " °/s"),
    GameFact("姿态机动", "加力俯仰", "agility.pitch_boosted", " °/s"),
    GameFact("姿态机动", "加力偏航", "agility.yaw_boosted", " °/s"),
    GameFact("姿态机动", "加力滚转", "agility.roll_boosted", " °/s"),
    GameFact("船员与载运", "最低船员", "crew.min", ""),
    GameFact("船员与载运", "最大船员", "crew.max", ""),
    GameFact("船员与载运", "船员席位", "seating.crew_stations", ""),
    GameFact("船员与载运", "床位", "seating.beds", ""),
    GameFact("船员与载运", "货舱容量", "cargo_capacity", " SCU"),
    GameFact("船员与载运", "最大货箱", "cargo_limits.max_scu_box", " SCU"),
    GameFact("船员与载运", "装备储物位", "suit_storage.slots_total", ""),
    GameFact("船员与载运", "武器储物位", "weapon_storage.slots_total", ""),
    GameFact("燃料与量子航行", "氢燃料容量", "fuel.capacity", " SCU"),
    GameFact("燃料与量子航行", "量子燃料容量", "quantum.quantum_fuel_capacity", " SCU"),
    GameFact("燃料与量子航行", "量子速度", "quantum.quantum_speed", " m/s"),
    GameFact("燃料与量子航行", "量子航程", "quantum.quantum_range", " m"),
    GameFact("燃料与量子航行", "量子启动时间", "quantum.quantum_spool_time", " s"),
    GameFact("信号与系统", "红外信号", "emission.ir", ""),
    GameFact("信号与系统", "待机电磁信号", "emission.em_idle", ""),
    GameFact("信号与系统", "最大电磁信号", "emission.em_max", ""),
    GameFact("信号与系统", "发电量", "power.generation_segments", ""),
    GameFact("信号与系统", "冷却量", "cooling.generation_segments", ""),
    GameFact("原厂配置", "驾驶席武器", "weapon_snapshot.pilot_guns_count", ""),
    GameFact("原厂配置", "有人炮塔", "weapon_snapshot.turrets_manned_count", ""),
    GameFact("原厂配置", "遥控炮塔", "weapon_snapshot.turrets_remote_count", ""),
    GameFact("原厂配置", "驾驶席持续 DPS", "weaponry.pilot_sustained_dps", ""),
    GameFact("原厂配置", "炮塔持续 DPS", "weaponry.turret_sustained_dps", ""),
    GameFact("保险理赔", "理赔时间", "insurance.claim_time", " min"),
    GameFact("保险理赔", "加急时间", "insurance.expedite_time", " min"),
    GameFact("保险理赔", "加急费用", "insurance.expedite_cost", " aUEC"),
    GameFact("物理属性", "船体质量", "mass_hull", " kg"),
    GameFact("物理属性", "整舰质量", "mass_total", " kg"),
)

internal fun terminalGameGroup(label: String): String? = when {
    label.startsWith("原厂组件／") -> "原厂组件"
    label in dropoffFields -> "游戏伤害衰减"
    label == "可制造" || label == "可作为战利品" -> "游戏获取方式"
    else -> vehicleFactGroups[label]
}
private val dropoffFields = listOf("能量","物理","畸变").flatMap { channel -> listOf("初始伤害","最低伤害","衰减起点").map { channel + it } }.toSet()
private val vehicleFactGroups = vehicleFacts.associate { it.label to it.group }

internal fun wikiDetailFacts(source: JSONObject, vehicle: Boolean): List<Pair<String, String>> = buildList {
    if (!vehicle) {
        // These are points in the simulation, by the game's damage channel.
        val ammo = source.optJSONObject("personal_weapon")?.optJSONObject("ammunition")
        for ((key, label) in listOf("energy" to "能量", "physical" to "物理", "distortion" to "畸变")) {
            val initial = ammo?.optJSONObject("impact_damage_map")?.number(key) ?: continue
            val floor = ammo.optJSONObject("damage_drop_min_damage")?.number(key) ?: continue
            val start = ammo.optJSONObject("damage_drop_min_distance")?.number(key) ?: continue
            if (initial <= floor || floor < 0 || start < 0) continue
            fun display(number: Double) = DecimalFormat("#,##0.###", DecimalFormatSymbols.getInstance(Locale.US)).format(number)
            add("${label}初始伤害" to display(initial))
            add("${label}最低伤害" to display(floor))
            add("${label}衰减起点" to (display(start) + " m"))
        }
        for ((key, label) in listOf("is_craftable" to "可制造", "is_lootable" to "可作为战利品")) {
            (source.opt(key) as? Boolean)?.let { add(label to if (it) "是" else "否") }
        }
        return@buildList
    }
    (source.opt("role") as? String)?.takeIf(String::isNotBlank)?.let { add("定位" to it) }
    (source.opt("career") as? String)?.takeIf(String::isNotBlank)?.let { add("职能" to it) }
    val format = DecimalFormat("#,##0.###", DecimalFormatSymbols.getInstance(Locale.US))
    for (field in vehicleFacts) {
        val path = field.path.split('.')
        val parent = if (path.size == 1) source else source.optJSONObject(path.first())
        val value = (parent?.opt(path.last()) as? Number)?.toDouble() ?: continue
        if (value.isFinite()) add(field.label to (format.format(value) + field.unit))
    }
    for (r in source.objects("components")) {
        val name = (r.opt("name") as? String)?.trim()?.takeIf(String::isNotEmpty) ?: continue
        val mounts = (r.opt("mounts") as? Number)?.toInt() ?: continue
        val quantity = (r.opt("quantity") as? Number)?.toInt() ?: continue
        val count = mounts * quantity
        if (count <= 0) continue
        val size = r.optString("size").toIntOrNull()
        add("原厂组件／$name" to listOfNotNull(size?.let { "S$it" }, "×$count").joinToString("   "))
    }
}
