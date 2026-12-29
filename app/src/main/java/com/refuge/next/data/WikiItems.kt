package com.refuge.next.data

import java.util.Locale
import org.json.JSONObject

/** Same parser for the build-time lookup and the in-app Wiki. */
internal fun supplementalWeapons(json: String): List<TerminalItem> =
    org.json.JSONArray(json).objects().map { row ->
        TerminalItem(
            row.getString("uuid"),
            row.getString("name"),
            row.getJSONObject("manufacturer").getString("name"),
            TerminalCategory.PERSONAL,
            listOf(
                row.getJSONObject("personal_weapon").getString("type"),
                "S" + row.getInt("size"),
            ),
            "—",
            "—",
            "",
            size = row.getInt("size"),
            sourceType = row.getString("type"),
            sourceSubType = row.getString("sub_type"),
            sourceVersion = row.getString("version"),
            className = row.getString("class_name"),
            filterAttributes = mapOf("inventoryName" to row.getString("cn")),
        )
    }

/**
 * Keep the game's localized name when a formerly missing weapon joins the Wiki. Only transfer that
 * label. A matching ID with a different class is ambiguous.
 */
internal fun List<TerminalItem>.withInventoryNames(extra: List<TerminalItem>): List<TerminalItem> {
    if (isEmpty()) return this
    val missing = extra.associateByTo(linkedMapOf()) { it.id.lowercase(Locale.ROOT) }
    return map { item ->
        val supplement = missing.remove(item.id.lowercase(Locale.ROOT))
        val label = supplement?.filterAttributes?.get("inventoryName")
        if (
            supplement == null ||
                label.isNullOrBlank() ||
                item.category != TerminalCategory.PERSONAL ||
                item.className.isNullOrBlank() ||
                !item.className.equals(supplement.className, true)
        )
            item
        else item.copy(filterAttributes = item.filterAttributes + ("inventoryName" to label))
    } + missing.values
}

// The vehicle size enum is shared by the search projection, remote articles
// and saved snapshots. Keep the enum in English until the display layer.
internal fun TerminalItem.normalizedHullSize(): TerminalItem {
    if (category != TerminalCategory.VEHICLES) return this
    fun size(value: String) = when (value.lowercase()) {
        "冷落", "snub" -> "Snub"
        "小", "small" -> "Small"
        "中等", "medium" -> "Medium"
        "大", "large" -> "Large"
        "capital" -> "Capital"
        "undefined", "未定义" -> null
        else -> value
    }
    return copy(tags = tags.mapNotNull(::size).distinct(), details = details.mapNotNull { row ->
        if (row.first != "尺寸") row else size(row.second)?.let { row.first to it }
    })
}

internal fun terminalItem(
    entry: JSONObject,
    category: TerminalCategory,
    fullPorts: Boolean = false,
): TerminalItem? {
    val originalName =
        entry
            .optString("name")
            .ifBlank { entry.optString("game_name") }
            .ifBlank {
                return null
            }
    val manufacturer =
        entry
            .optJSONObject("manufacturer")
            ?.optString("name")
            .orEmpty()
            .ifBlank { entry.optString("manufacturer_name") }
            .takeUnless { it.contains("PLACEHOLDER", ignoreCase = true) }
            .orEmpty()
            .ifBlank { "—" }
    val typeLabel =
        terminalScalar(entry.opt("type_label")).orEmpty().ifBlank {
            terminalScalar(entry.opt("classification_label")).orEmpty().ifBlank {
                terminalScalar(entry.opt("role")).orEmpty()
            }
        }
    val size =
        terminalScalar(entry.opt("size"))?.let { value ->
            if (value.toDoubleOrNull() != null) "S$value" else value
        }
    val role = entry.optString("career").ifBlank { entry.optString("role") }
    val msrp =
        entry
            .opt("msrp")
            ?.toString()
            ?.toDoubleOrNull()
            ?.takeIf { it > 0 }
            ?.let { "\$${it.toInt()}" } ?: "—"
    return TerminalWikiParser.enrich(
            TerminalItem(
                id =
                    entry
                        .optString("uuid")
                        .ifBlank { entry.optString("id") }
                        .ifBlank { "${category.name}:${entry.optString("slug")}:$originalName" },
                name = originalName,
                className = entry.optString("class_name").takeIf { it.isNotBlank() },
                manufacturer = manufacturer,
                category = category,
                tags =
                    listOfNotNull(
                            role.takeIf { it.isNotBlank() },
                            typeLabel.takeIf { it.isNotBlank() },
                            size,
                        )
                        .distinct()
                        .take(3),
                value = maximumPurchasePrice(entry),
                usd = msrp,
                englishDescription =
                    listOf("description", "game_description").firstNotNullOfOrNull { key ->
                        val descriptions = entry.optJSONObject(key)
                        listOf("en_EN", "en_US", "en")
                            .firstNotNullOfOrNull { descriptions?.opt(it) as? String }
                            ?.takeIf(String::isNotBlank)
                    },
                description =
                    localized(entry.opt("description")).ifBlank {
                        localized(entry.opt("game_description"))
                    },
                details =
                    terminalDetails(entry, category) +
                        if (fullPorts) wikiDetailFacts(entry, category == TerminalCategory.VEHICLES)
                        else emptyList(),
            ),
            entry.terminalMap(),
            fullPorts = fullPorts,
        )
        .normalizedHullSize()
        .withComponentArtwork()
}

private fun terminalDetails(
    entry: JSONObject,
    category: TerminalCategory,
): List<Pair<String, String>> {
    val details = mutableListOf<Pair<String, String>>()
    fun add(label: String, value: Any?, suffix: String = "") {
        terminalScalar(value)?.let { details += label to "$it$suffix" }
    }
    fun addRange(label: String, value: JSONObject?, suffix: String = "") {
        value ?: return
        val minimum = terminalScalar(value.opt("min")) ?: terminalScalar(value.opt("minimum"))
        val maximum = terminalScalar(value.opt("max")) ?: terminalScalar(value.opt("maximum"))
        val rendered =
            when {
                minimum == null && maximum == null -> null
                minimum == null -> maximum
                maximum == null || minimum == maximum -> minimum
                else -> "$minimum - $maximum"
            }
        rendered?.let { details += label to "$it$suffix" }
    }
    add(
        "类型",
        entry.opt("type_label").takeUnless { terminalScalar(it).isNullOrBlank() }
            ?: entry.opt("classification_label"),
    )
    add(
        "分类",
        entry.opt("classification_label").takeUnless { terminalScalar(it).isNullOrBlank() }
            ?: entry.opt("classification"),
    )
    add(
        "子类型",
        entry.opt("sub_type_label").takeUnless { terminalScalar(it).isNullOrBlank() }
            ?: entry.opt("sub_type"),
    )
    add("尺寸", entry.opt("size"))
    add("等级", entry.opt("grade"))
    add("稀有度", entry.opt("rarity"))
    add("质量", entry.opt("mass"), " kg")
    entry.optJSONObject("vehicle_weapon")?.let { weapon ->
        add("武器类型", weapon.opt("type"))
        add("弹容量", weapon.opt("capacity"))
        add("射程", weapon.opt("range"), " m")
        add("每发伤害", weapon.opt("damage_per_shot"))
        add("射速", weapon.opt("rpm"), " RPM")
        weapon.optJSONObject("damage")?.let { damage ->
            add("持续 DPS", damage.opt("sustained_60s"))
            add("爆发 DPS", damage.opt("burst"))
        }
        weapon.optJSONObject("heat")?.let { heat ->
            add("每发热量", heat.opt("per_shot"))
            add("过热弹数", heat.opt("overheat_max_shots"))
            add("冷却速率", heat.opt("cooling_per_second"))
            add("过热冷却时间", heat.opt("overheat_cooldown"), " s")
        }
        weapon.optJSONObject("ammunition")?.let { ammo ->
            add("弹药速度", ammo.opt("speed"), " m/s")
            add("弹药寿命", ammo.opt("lifetime"), " s")
        }
    }
    entry.optJSONObject("vehicle_item")?.let { item ->
        add("部件类型", item.opt("type"))
        add("最大输出", item.opt("power_output"))
        add("冷却速率", item.opt("cooling_rate"))
    }
    entry.optJSONObject("personal_weapon")?.let { weapon ->
        add("武器类别", weapon.opt("class"))
        add("武器类型", weapon.opt("type"))
        add(
            "弹匣容量",
            weapon.opt("magazine_size").takeUnless { terminalScalar(it).isNullOrBlank() }
                ?: weapon.opt("capacity"),
        )
        add(
            "弹道射程",
            weapon.opt("range").takeUnless { terminalScalar(it).isNullOrBlank() }
                ?: weapon.opt("effective_range"),
            " m",
        )
        add("每发伤害", weapon.opt("damage_per_shot"))
        add("每发弹丸", weapon.opt("pellets_per_shot"))
        add(
            "射速",
            weapon.opt("rpm").takeUnless { terminalScalar(it).isNullOrBlank() }
                ?: weapon.opt("rof"),
            " RPM",
        )
        add("射击模式", weapon.opt("fire_mode"))
        weapon.optJSONObject("damage")?.let { damage ->
            add("持续 DPS", damage.opt("dps_total"))
            add("单次总伤害", damage.opt("alpha_total"))
            add(
                "最大弹匣伤害",
                damage.opt("max").takeUnless { terminalScalar(it).isNullOrBlank() }
                    ?: damage.opt("maximum"),
            )
        }
        weapon.optJSONObject("spread")?.let { spread ->
            val minimum =
                terminalScalar(
                    spread.opt("min").takeUnless { terminalScalar(it).isNullOrBlank() }
                        ?: spread.opt("minimum")
                )
            val maximum =
                terminalScalar(
                    spread.opt("max").takeUnless { terminalScalar(it).isNullOrBlank() }
                        ?: spread.opt("maximum")
                )
            if (minimum != null || maximum != null)
                details += "腰射散布" to listOfNotNull(minimum, maximum).joinToString(" - ")
        }
        val ammunition = weapon.optJSONObject("ammunition") ?: entry.optJSONObject("ammunition")
        ammunition?.let { ammo ->
            add("弹药速度", ammo.opt("speed"), " m/s")
            add("弹药寿命", ammo.opt("lifetime"), " s")
            add("最大穿透厚度", ammo.opt("max_penetration_thickness"), " m")
            ammo.optJSONObject("damage_drop_min_distance")?.let { falloff ->
                add("物理衰减起点", falloff.opt("physical"), " m")
            }
            ammo.optJSONObject("damage_drop_min_damage")?.let { falloff ->
                add("最低物理伤害", falloff.opt("physical"))
            }
        }
    }
    entry.optJSONObject("shield")?.let { shield ->
        add("护盾容量", shield.opt("max_health"))
        add("护盾再生", shield.opt("regen_rate"), "/s")
        add("完全再生时间", shield.opt("regen_time"), " s")
        shield.optJSONObject("regen_delay")?.let { delay ->
            add("受击再生延迟", delay.opt("damage"), " s")
            add("破盾再生延迟", delay.opt("downed"), " s")
        }
        shield.optJSONObject("reserve_pool")?.let { reserve ->
            add("储备池再生", reserve.opt("regen_rate"), "/s")
            add("储备池再生时间", reserve.opt("regen_time"), " s")
        }
        shield.optJSONObject("absorption")?.let { absorption ->
            addRange("物理吸收", absorption.optJSONObject("physical"))
            addRange("能量吸收", absorption.optJSONObject("energy"))
            addRange("畸变吸收", absorption.optJSONObject("distortion"))
        }
    }
    entry.optJSONObject("cooler")?.let { cooler ->
        add("冷却速率", cooler.opt("cooling_rate"))
        add("冷却段生成", cooler.opt("coolant_segment_generation"))
        add("IR 抑制系数", cooler.opt("suppression_ir_factor"))
        add("热抑制系数", cooler.opt("suppression_heat_factor"))
    }
    entry.optJSONObject("power_plant")?.let { powerPlant ->
        add("功率输出", powerPlant.opt("power_output"))
        add("功率段生成", powerPlant.opt("power_segment_generation"))
    }
    entry.optJSONObject("quantum_drive")?.let { quantumDrive ->
        add("量子燃料需求", quantumDrive.opt("quantum_fuel_requirement"))
        add("断连距离", quantumDrive.opt("disconnect_range_formatted"))
        add("燃料消耗", quantumDrive.opt("fuel_consumption_scu_per_gm"), " SCU/Gm")
        add("燃料效率", quantumDrive.opt("fuel_efficiency"))
        quantumDrive.optJSONObject("travel_time_10gm")?.let { travel ->
            add("10 Gm 航行时间", travel.opt("formatted"))
        }
        quantumDrive.optJSONObject("standard_jump")?.let { jump ->
            add("量子速度", jump.opt("drive_speed_formatted"))
            add("一级加速度", jump.opt("stage_one_accel_rate_formatted"))
            add("二级加速度", jump.opt("stage_two_accel_rate_formatted"))
            add("校准后启动", jump.opt("spool_up_time"), " s")
            add("冷却时间", jump.opt("cooldown_time"), " s")
        }
    }
    entry.optJSONObject("resource_network")?.let { network ->
        network.optJSONObject("usage")?.let { usage ->
            addRange("功率用量", usage.optJSONObject("power"), " 段")
            addRange("冷却用量", usage.optJSONObject("coolant"), " 段")
        }
        network.optJSONObject("generation")?.let { generation ->
            add("生成功率", generation.opt("power"), " 段")
            add("生成冷却", generation.opt("coolant"), " 段")
        }
        network.optJSONObject("repair")?.let { repair ->
            add("自修复次数", repair.opt("max_repair_count"))
            add("修复耗时", repair.opt("time_to_repair"), " s")
        }
    }
    entry.optJSONObject("emission")?.let { emission ->
        add("IR 信号", emission.opt("ir"))
        val emMinimum = terminalScalar(emission.opt("em_min"))
        val emMaximum = terminalScalar(emission.opt("em_max"))
        if (emMinimum != null || emMaximum != null) {
            details +=
                "EM 信号" to
                    when {
                        emMinimum == null -> emMaximum.orEmpty()
                        emMaximum == null || emMinimum == emMaximum -> emMinimum
                        else -> "$emMinimum - $emMaximum"
                    }
        }
        add("EM 衰减", emission.opt("em_decay"))
    }
    entry.optJSONObject("durability")?.let { durability ->
        add("结构耐久", durability.opt("health"))
        add("可维修", durability.opt("repairable"))
        add("可回收", durability.opt("salvageable"))
    }
    val genericLabels =
        mapOf(
            "Attachments" to "附件槽",
            "Class" to "类别",
            "Effective Range" to "有效射程",
            "Item Type" to "物品类型",
            "Magazine Size" to "弹匣容量",
            "Manufacturer" to "制造商",
            "Rate Of Fire" to "射速",
        )
    entry.optJSONArray("description_data")?.let { rows ->
        for (index in 0 until rows.length()) {
            rows.optJSONObject(index)?.let { row ->
                val rawLabel = row.optString("name").trim()
                val value = terminalScalar(row.opt("value")) ?: terminalScalar(row.opt("type"))
                if (rawLabel.isNotBlank() && value != null) {
                    details += (genericLabels[rawLabel] ?: rawLabel) to value
                }
            }
        }
    }
    entry.optJSONObject("dimension")?.let { dimension ->
        add("体积", dimension.opt("volume"), " SCU")
        val measured = dimension.optJSONObject("true_dimension") ?: dimension
        add("长度", measured.opt("length"), " m")
        add("宽度", measured.opt("width"), " m")
        add("高度", measured.opt("height"), " m")
    }
    return details.distinct()
}

private fun terminalScalar(value: Any?): String? {
    val text =
        when (value) {
            null,
            JSONObject.NULL -> ""
            is JSONObject -> localized(value)
            is Number -> value.toString().removeSuffix(".0")
            is Boolean -> if (value) "是" else "否"
            else -> value.toString()
        }.trim()
    return text.takeIf { it.isNotBlank() && it != "null" && it != "—" }
}

private fun localized(node: Any?): String =
    when (node) {
        is JSONObject ->
            listOf("zh_CN", "en_EN", "en_US", "en").firstNotNullOfOrNull { key ->
                node.optString(key).takeIf { it.isNotBlank() }
            } ?: node.optString("text")
        is String -> node
        else -> ""
    }

private fun maximumPurchasePrice(entry: JSONObject): String {
    val purchase = entry.optJSONObject("uex_prices")?.optJSONArray("purchase") ?: return "—"
    val prices =
        (0 until purchase.length()).mapNotNull { index ->
            purchase.optJSONObject(index)?.optDouble("price_buy", 0.0)?.takeIf { it > 0 }
        }
    return selectTerminalPurchasePrice(prices)?.let {
        "${String.format(Locale.US, "%,.0f", it)} aUEC"
    } ?: "—"
}
