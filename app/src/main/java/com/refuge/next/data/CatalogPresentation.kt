package com.refuge.next.data

internal fun formatHangarCents(value: Int): String = if (value % 100 == 0) "$${value / 100}" else String.format(java.util.Locale.US, "$%.2f", value / 100.0)

internal fun shipAlias(name: String): String = name.lowercase(java.util.Locale.US)
        .replace(Regex("(?i)\\b(origin|rsi|aegis|anvil|drake|crusader|argo|banu|cnou|esperia)\\b"), "")
        .replace("600i exploration module", "600i explorer")
        .replace("600i explorer module", "600i explorer")
        .replace("600i touring module", "600i touring")
        .replace(Regex("[^\\p{L}\\p{N}]+"), " ")
        .trim()
        .let { key ->
            // RSI's pledge contents and the upgrade matrix use different
            // word orders. Keep the actual variant and never collapse A2/M2/C2.
            when (key) {
                "600i" -> "600i explorer"
                "hercules starlifter m2", "m2 hercules starlifter", "hercules m2 starlifter", "hercules m2", "m2 starlifter" -> "m2 hercules"
                "hercules starlifter c2", "c2 hercules starlifter", "hercules c2 starlifter", "hercules c2", "c2 starlifter" -> "c2 hercules"
                "hercules starlifter a2", "a2 hercules starlifter", "hercules a2 starlifter", "hercules a2", "a2 starlifter" -> "a2 hercules"
                "ares star fighter ion" -> "ares ion"
                "ares star fighter inferno" -> "ares inferno"
                "mercury star runner" -> "mercury"
                "m50 interceptor" -> "m50"
                else -> key.removePrefix("misc ")
            }
        }

private val upgradeRouteTitle = Regex(
    """^(?:Upgrade|升级)\s*[-–—:]\s*(.+?)\s+(?:to|到)\s+(.+)$""",
    RegexOption.IGNORE_CASE,
)

internal fun HangarItem.isUpgradeRouteEntry(title: String): Boolean {
    if (!isUpgrade || upgradeFrom.isNullOrBlank() || upgradeTo.isNullOrBlank()) return false
    val match = upgradeRouteTitle.matchEntire(title.trim()) ?: return false
    val (from, to) = match.destructured
    return shipAlias(from) == shipAlias(upgradeFrom) && shipAlias(to) == shipAlias(upgradeTo)
}

internal fun CcuShip.normalizedAlias(): String = shipAlias(name)

internal fun OwnedShip.matchesCatalogShip(id: Int, originalName: String, translatedName: String): Boolean {
    shipId?.let { return id == it }
    val alias = shipAlias(name)
    return alias.isNotBlank() && (alias == shipAlias(originalName) || alias == shipAlias(translatedName))
}

internal fun CcuShip.sameIdentityAs(other: CcuShip): Boolean {
    val leftId = id.trim().lowercase()
    val rightId = other.id.trim().lowercase()
    if (leftId.isNotBlank() && rightId.isNotBlank() &&
        !leftId.startsWith("hangar:") && !rightId.startsWith("hangar:")) return leftId == rightId
    val alias = normalizedAlias()
    return alias.isNotBlank() && alias == other.normalizedAlias()
}

internal fun distinctPlannerShips(ships: Iterable<CcuShip>): List<CcuShip> = buildList<CcuShip> {
    ships.forEach { candidate ->
        if (none { it.sameIdentityAs(candidate) }) add(candidate)
    }
}.sortedBy { it.purchasePrice }

internal fun plannerStartOptions(target: CcuShip?, ships: Iterable<CcuShip>): List<CcuShip> =
    distinctPlannerShips(ships).filter { candidate ->
        target == null || (candidate.purchasePrice < target.purchasePrice && !candidate.sameIdentityAs(target))
    }

internal data class TerminalSpecificationSection(
    val title: String,
    val rows: List<Pair<String, String>>,
)

internal fun TerminalItem.terminalSpecificationSections(): List<TerminalSpecificationSection> {
    val rows = details
        .map { (label, value) -> label.trim() to translatedWikiValue(value.trim()) }
        .filter { (label, value) ->
            isTerminalValuePresent(label) && isTerminalValuePresent(value) && label != "制造商"
        }
        .distinct()
    if (rows.isEmpty()) return emptyList()

    val physical = mutableListOf<Pair<String, String>>()
    val ammunition = mutableListOf<Pair<String, String>>()
    val compatibility = mutableListOf<Pair<String, String>>()
    val systems = mutableListOf<Pair<String, String>>()
    val performance = mutableListOf<Pair<String, String>>()
    val basic = mutableListOf<Pair<String, String>>()
    val source = mutableListOf<Pair<String, String>>()
    rows.forEach { row ->
        val label = row.first
        when {
            label == "Star Citizen Wiki" -> source += row
            listOf("质量", "长度", "宽度", "高度", "体积", "尺寸数据").any(label::contains) -> physical += row
            listOf("弹匣", "弹容量", "弹药速度", "弹药寿命", "穿透").any(label::contains) -> ammunition += row
            listOf("附件", "挂载", "接口", "插槽").any(label::contains) -> compatibility += row
            listOf("功率用量", "冷却用量", "生成功率", "生成冷却", "EM", "IR", "耐久", "自修复", "修复耗时", "可维修", "可回收").any(label::contains) -> systems += row
            listOf("伤害", "DPS", "射程", "射速", "散布", "热量", "过热", "冷却", "输出", "再生", "速度", "吸收", "燃料", "航行", "加速度", "启动").any(label::contains) -> performance += row
            else -> basic += row
        }
    }

    val performanceTitle = when (category) {
        TerminalCategory.PERSONAL, TerminalCategory.SHIP_COMPONENTS -> "武器性能"
        TerminalCategory.SHIELDS -> "护盾性能"
        TerminalCategory.COOLERS -> "冷却性能"
        TerminalCategory.POWER_PLANTS -> "电站性能"
        TerminalCategory.QUANTUM_DRIVES -> "量子性能"
        else -> "核心性能"
    }
    return buildList {
        if (basic.isNotEmpty()) add(TerminalSpecificationSection("基本信息", basic))
        if (performance.isNotEmpty()) add(TerminalSpecificationSection(performanceTitle, performance))
        if (ammunition.isNotEmpty()) add(TerminalSpecificationSection("弹药", ammunition))
        if (compatibility.isNotEmpty()) add(TerminalSpecificationSection("兼容与挂载", compatibility))
        if (systems.isNotEmpty()) add(TerminalSpecificationSection("系统与耐久", systems))
        if (physical.isNotEmpty()) add(TerminalSpecificationSection("物理属性", physical))
        if (source.isNotEmpty()) add(TerminalSpecificationSection("来源", source))
    }
}

internal fun TerminalItem.localizedNames(chinese: Boolean, repository: TranslationRepository): TerminalItem {
    if (!chinese) return this
    return copy(
        name = when (className?.lowercase()) {
            "hdgw_rifle_ballistic_01" -> "阿林顿步枪"
            "behr_rifle_ballistic_03" -> "CQ7 步枪"
            else -> filterAttributes["inventoryName"] ?: displayName(name, true, repository, gameItem = true, className = className)
        },
        manufacturer = repository.translate(manufacturer),
        tags = tags.map { repository.translate(translatedWikiValue(it)) },
    )
}

internal fun TerminalItem.matchesTerminalQuery(query: String): Boolean =
    query.isEmpty() || sequenceOf(name, className, manufacturer).filterNotNull().plus(tags.asSequence())
        .any { it.contains(query, ignoreCase = true) }

internal fun translatedWikiValue(value: String): String = when (value.trim().lowercase()) {
    "spacecraft" -> "飞船"
    "ground vehicle" -> "地面载具"
    "heavy fighter" -> "重型战斗机"
    "fighter" -> "战斗机"
    "combat" -> "战斗"
    "snub" -> "微型"
    "small" -> "小型"
    "medium" -> "中型"
    "large" -> "大型"
    "capital" -> "主力级"
    "small (s2)" -> "小型（S2）"
    "no" -> "否"
    "yes" -> "是"
    "time-limited sales" -> "限时销售"
    else -> value
}

private fun isTerminalValuePresent(value: String): Boolean =
    value.isNotBlank() && value != "—" && !value.equals("null", ignoreCase = true)
