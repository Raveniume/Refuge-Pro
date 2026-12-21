package com.refuge.next.data

// These event loadouts have their own UUID. Exclude them at the catalog
// boundary only, so ownership, offers and saved loadouts remain untouched.
internal fun isWikeloVehicle(name: String, cls: String?): Boolean {
    if (name.contains("Wikelo", true) || name.contains("维克洛") || name.contains("維克洛")) return true
    val id = cls.orEmpty().lowercase().removeSuffix("_display")
    // PYAM Executive and ATLS colourways also use the collector namespace.
    if (id == "rsi_meteor_collector_military" || id.startsWith("argo_atls_geo_collector_grad")) return false
    return "_collector_" in id || id in setOf(
        "crus_spirit_c1_civilian", "mrai_guardian_military", "rsi_constellation_taurus_gs_military",
        "rsi_scorpius_stealth", "rsi_ursa_medivac_stealth",
    )
}

internal fun TerminalItem.isWikeloEdition() =
    category == TerminalCategory.VEHICLES && isWikeloVehicle(name, className)

/** Display-only models often have a distinct UUID but no ports or purchase data.
 * Merge only confirmed duplicate classes. A localized name alone is not an identity. */
internal fun canonicalDirectory(items: List<TerminalItem>): List<TerminalItem> {
    val byKey = linkedMapOf<Pair<TerminalCategory,String>,TerminalItem>()
    fun score(it: TerminalItem) = (if (it.className?.endsWith("_Display", true) == true) 0 else 16) +
        (if (it.value != "—" || it.shops.isNotEmpty()) 8 else 0) +
        (if (it.ports.isNotEmpty()) 4 else 0) + (if (it.imageUrl.isNullOrBlank()) 0 else 2)
    for (item in items) {
        if (item.isWikeloEdition()) continue
        val cls = item.className?.lowercase()?.takeIf { it.isNotBlank() }
        val id = if (item.category == TerminalCategory.VEHICLES) cls?.removeSuffix("_display") else cls
        val key = item.category to (id ?: item.id.lowercase())
        val old = byKey[key]
        if (old == null || score(item) > score(old)) byKey[key] = item
    }
    return byKey.values.groupBy { it.wikiFamilyKey() }.values.map { variants ->
        variants.maxWith(compareBy<TerminalItem> { score(it) }.thenBy { -it.className.orEmpty().length })
    }
}

private val stripOffer = Regex("""\b(?:standalone ships?|paints?|warbond|edition|standard|(?:\d+ )?years?|lti)\b""")
private val extraPaint = Regex("""\b(?:plus|with)\b.*$""")
internal fun StoreProduct.relatedTo(item: TerminalItem): Boolean {
    if (item.category != TerminalCategory.VEHICLES || category !in setOf(StoreCategory.PAINTS,StoreCategory.SHIPS,StoreCategory.VEHICLES)) return false
    val hull = shipAlias(item.name).removeSuffix(" explorer").let { if (it == "600i executive edition") "600i executive" else it }
    if (hull.isEmpty()) return false
    val offer = shipAlias(title).replace(extraPaint,"").replace(stripOffer,"").trim()
    if (category != StoreCategory.PAINTS) return hull == offer || hull == "600i" && offer == "600i explorer"
    val family = when {
        hull.startsWith("600i ") -> "600i"
        hull.startsWith("avenger ") -> "avenger"
        hull.startsWith("constellation ") -> "constellation"
        hull.startsWith("cutlass ") -> "cutlass"
        hull.startsWith("freelancer ") -> "freelancer"
        else -> hull
    }
    return offer == family || offer.startsWith("$family ") || offer.endsWith(" $family")
}


internal fun TerminalItem.wikiFamilyKey(): String =
    if (category == TerminalCategory.VEHICLES && name.isNotBlank()) {
        val maker = className?.substringBefore('_') ?: manufacturer
        "vehicle/" + maker.lowercase() + "/" + name.trim().lowercase()
    } else category.name + "/" + id

internal fun TerminalItem.variantLabel(zh: Boolean): String {
    val cls = className.orEmpty().lowercase()
    return when {
        "_bis" in cls -> cls.substringAfterLast("_bis") + if (zh) " 展会最佳版" else " Best in Show"
        "_temp_medical" in cls -> if (zh) "医疗模块" else "Medical module"
        "_temp_cargo" in cls -> if (zh) "货运模块" else "Cargo module"
        "_exec_military" in cls -> if (zh) "军事配置" else "Military"
        "_exec_stealthindustrial" in cls -> if (zh) "潜行工业配置" else "Stealth industrial"
        "_exec_stealth" in cls -> if (zh) "潜行配置" else "Stealth"
        "_ballistic" in cls -> if (zh) "实弹配置" else "Ballistic"
        "_fw_25" in cls -> if (zh) "舰队周" else "Fleet Week"
        "_tsg" in cls -> "TSG"
        "_plat" in cls -> if (zh) "铂金版" else "Platinum"
        "_boarded_" in cls -> "Shattered Blade"
        cls.endsWith("_gs") -> "GS"
        else -> if (zh) "标准版" else "Standard"
    }
}
