package com.refuge.next.data

import org.json.JSONObject

/** Intact armor, one shield face and one projectile. One Erkul build per comparison. */
internal fun armorProfile(
    summary: JSONObject,
    version: String,
    weapons: Collection<JSONObject>,
    chinese: Boolean,
    translation: TranslationRepository?,
    turrets: JSONObject? = null,
): Map<String, Any>? {
    val shielded = (summary.number("shieldHp") ?: 0.0) > 0
    val channels = listOf("physical", "energy")
    fun percent(value: Double?) = value?.takeIf { it in 0.0..1.0 }
    val defense = channels.associateWith { channel ->
        val threshold = summary.obj("armorDeflection").number(channel)?.takeIf { it >= 0 } ?: return null
        val absorption = summary.obj("shieldAbsorption").obj(channel)
        if (!shielded) mapOf("threshold" to threshold)
        else {
            val a = percent(absorption.number("min")) ?: return null
            val b = percent(absorption.number("max")) ?: return null
            val r = percent(summary.obj("shieldResistanceMin").number(channel)) ?: return null
            val s = percent(summary.obj("shieldResistance").number(channel)) ?: return null
            if (a > b || r > s) return null
            mapOf("threshold" to threshold, "minA" to a, "maxA" to b, "minR" to r, "maxR" to s)
        }
    }
    val guns = weapons.mapNotNull { part ->
        if (part.optString("type") != "WeaponGun") return@mapNotNull null
        val id = part.optString("className").lowercase().ifBlank { return@mapNotNull null }
        val weapon = part.obj("weapon")
        val damage = weapon.obj("ammo").obj("damage")
        val channel = channels.singleOrNull { (damage.number(it) ?: 0.0) > 0.001 } ?: return@mapNotNull null
        val original = part.itemName()
        // Select the primary fire action. One pellet, irrespective of burst length or pellet count.
        val factor = weapon.objects("fireActions").firstOrNull()?.number("damageMultiplier") ?: 1.0
        val hit = damage.getDouble(channel) * factor
        if (hit <= 0 || !hit.isFinite()) return@mapNotNull null
        val physical = channel == "physical"
        val kind = if (chinese) (if (physical) "实弹" else "能量") else (if (physical) "Ballistic" else "Energy")
        val label = if (chinese) "单颗伤害" else "Per shot"
        mapOf("id" to id, "originalName" to original, "name" to displayName(original, chinese, translation, true, id),
            "component" to true, "size" to part.optInt("size"), "channel" to channel, "hit" to hit,
            "rating" to kind, "ratingTerms" to "$kind $channel S${part.optInt("size")}",
            "metrics" to listOf(mapOf("key" to "hit", "name" to label,
                "value" to java.math.BigDecimal.valueOf(hit).stripTrailingZeros().toPlainString())))
    }.distinctBy { it["id"] }.sortedBy { it["size"] as Int }
    if (guns.isEmpty()) return null
    return mapOf("version" to version, "shielded" to shielded, "defense" to defense, "guns" to guns,
        "turrets" to defenseEmplacements(turrets, version, chinese))
}

/** These emplacements are targets for the comparison only. They must not
 * enter the ship fitting catalog or contribute multiple barrels to one hit. */
internal fun defenseEmplacements(source: JSONObject?, version: String, chinese: Boolean): List<Map<String, Any>> {
    if (source == null || !sameEquipmentBuild(source.optString("version"), version)) return emptyList()
    return source.objects("rows").mapNotNull { row ->
        val id = row.optString("source").takeIf { it.startsWith("turret_") } ?: return@mapNotNull null
        val channel = row.optString("channel").takeIf { it == "physical" || it == "energy" } ?: return@mapNotNull null
        val hit = row.number("hit")?.takeIf { it.isFinite() && it > 0 } ?: return@mapNotNull null
        val barrels = row.optInt("barrels").takeIf { it > 0 } ?: return@mapNotNull null
        val model = row.optString("model").takeIf { it.isNotBlank() } ?: return@mapNotNull null
        val weapon = row.optString(if (chinese) "zh" else "en").takeIf { it.isNotBlank() } ?: return@mapNotNull null
        val kind = if (channel == "physical") (if (chinese) "实弹" else "Ballistic")
            else (if (chinese) "能量" else "Energy")
        mapOf("id" to id, "name" to "$model  $weapon", "model" to model, "weapon" to weapon,
            "ground" to row.optBoolean("ground"), "barrels" to barrels, "site" to row.optString("site"),
            "rating" to kind, "channel" to channel, "hit" to hit)
    }.distinctBy { it["id"] }
}
