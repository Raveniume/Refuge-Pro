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

internal fun buildNumber(version: String?): Long =
    version?.substringAfterLast('.', "")?.toLongOrNull() ?: -1L

/** Only combine mutable game facts for the same identified build. */
internal fun TerminalItem.combineReference(other: TerminalItem): TerminalItem {
    if (category != other.category || !sameEquipmentBuild(sourceVersion,other.sourceVersion)) return this
    if (!id.equals(other.id,true) && !className.orEmpty().removeSuffix("_Display")
        .equals(other.className?.removeSuffix("_Display"),true)) return this
    fun String.or(value: String) = if (isBlank() || this == "—" || this == "null") value else this
    val attributes = (details + other.details).filterNot { it.second.isBlank() || it.second in setOf("null","—") }
        .distinctBy { it.first.trim().lowercase() }
    val a = performance ?: TerminalPerformance()
    val b = other.performance ?: TerminalPerformance()
    val merged = TerminalPerformance(a.massKg ?: b.massKg, a.massTotalKg ?: b.massTotalKg, a.cargoScu ?: b.cargoScu,
        a.shieldHp ?: b.shieldHp, a.shieldRegen ?: b.shieldRegen, a.pilotDps ?: b.pilotDps,
        a.sustainedDps ?: b.sustainedDps, a.burstDps ?: b.burstDps, a.scmSpeed ?: b.scmSpeed,
        a.maxSpeed ?: b.maxSpeed, a.powerGeneration ?: b.powerGeneration, a.powerUsage ?: b.powerUsage,
        a.coolingGeneration ?: b.coolingGeneration, a.coolingUsage ?: b.coolingUsage, a.quantumSpeed ?: b.quantumSpeed)
    return copy(name=name.or(other.name),manufacturer=manufacturer.or(other.manufacturer),
        value=value.or(other.value),usd=usd.or(other.usd),description=description.or(other.description),
        englishDescription=englishDescription?.takeIf(String::isNotBlank) ?: other.englishDescription,
        imageUrl=imageUrl ?: other.imageUrl, imageUrls=(imageUrls+other.imageUrls).distinct(),
        tags=(tags+other.tags).distinct(),details=attributes,size=size ?: other.size,
        sourceType=sourceType ?: other.sourceType,sourceSubType=sourceSubType ?: other.sourceSubType,
        performance=merged.takeIf { performance != null || other.performance != null },
        filterAttributes=other.filterAttributes+filterAttributes,portTags=portTags+other.portTags,
        ports=(ports+other.ports).distinctBy { it.id },
        shops=(shops+other.shops).sortedByDescending { it.updated }.distinctBy {
            Triple(it.version.lowercase(),it.terminal.lowercase(),it.location?.lowercase())
        })
}

/** Display-only models often have a distinct UUID but no ports or purchase data.
 * Merge only confirmed duplicate classes. A localized name alone is not an identity. */
internal fun canonicalDirectory(
    items: List<TerminalItem>,
    flyable: (TerminalItem) -> Boolean = { false },
): List<TerminalItem> {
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
        byKey[key] = when {
            old == null -> item
            buildNumber(item.sourceVersion) > buildNumber(old.sourceVersion) -> item
            buildNumber(item.sourceVersion) < buildNumber(old.sourceVersion) -> old
            score(item) > score(old) -> item.combineReference(old)
            else -> old.combineReference(item)
        }
    }
    return byKey.values.groupBy { it.wikiFamilyKey() }.values.map { variants ->
        if (variants.size == 1) return@map variants.single()
        // Public matrix names can describe both game and display records.
        // Prefer the exact loadout UUID for this build. Keep every other
        // variant addressable by its own ID without sharing any values.
        variants.maxWith(compareBy<TerminalItem> { buildNumber(it.sourceVersion) }
            .thenBy { it.category == TerminalCategory.VEHICLES && flyable(it) }
            .thenBy { !it.className.orEmpty().contains("_temp_", true) }
            .thenBy { score(it) }
            .thenBy { -it.className.orEmpty().length })
    }
}

// A retired class (e.g. AMRS_AAgun_CC_S3) can shadow the current gun with
// the same name. Suppress only older catalog rows. Never transfer stats or
// ownership between their UUIDs, and leave deep links to either ID intact.
internal fun currentCatalogRows(items: List<TerminalItem>, live: String): List<TerminalItem> {
    data class SKU(val category: TerminalCategory, val name: String, val maker: String, val size: Int)
    fun key(row: TerminalItem): SKU? {
        if (row.manufacturer.isBlank() || row.manufacturer == "—" || row.name.isBlank()) return null
        return SKU(row.category,row.name.trim().lowercase(),row.manufacturer.trim().lowercase(),row.size ?: return null)
    }
    val active = items.filter { sameEquipmentBuild(it.sourceVersion,live) }.mapNotNullTo(hashSetOf(), ::key)
    return items.filterNot { buildNumber(it.sourceVersion) in 1L until buildNumber(live) && key(it) in active }
}

private val stripOffer = Regex("""\b(?:standalone ships?|paints?|warbond|edition|standard|(?:\d+ )?years?|lti)\b""")
private val extraPaint = Regex("""\b(?:plus|with)\b.*$""")
internal fun String.storeVehicleKey() = shipAlias(this).let {
    when (it) {
        "600i explorer" -> "600i"
        "600i executive edition" -> "600i executive"
        else -> it
    }
}

internal fun storeVehicleIndex(
    items: List<TerminalItem>,
    flyable: (TerminalItem) -> Boolean = { false },
): Map<String, String> =
    canonicalDirectory(items.filter { it.category == TerminalCategory.VEHICLES }, flyable)
        .groupBy({ it.name.storeVehicleKey() }, { it.id })
        .mapNotNull { (key, ids) -> ids.distinct().singleOrNull()?.let { key to it } }.toMap()

private fun StoreProduct.offerModel() =
    shipAlias(title).replace(extraPaint, "").replace(stripOffer, "").trim()

internal fun StoreProduct.vehicleShortcut(index: Map<String, String>): String? {
    if (category !in setOf(StoreCategory.SHIPS, StoreCategory.VEHICLES) || isPackage) return null
    return index[offerModel().storeVehicleKey()]
}

internal fun StoreProduct.relatedTo(item: TerminalItem): Boolean {
    if (item.category != TerminalCategory.VEHICLES || category !in setOf(StoreCategory.PAINTS,StoreCategory.SHIPS,StoreCategory.VEHICLES)) return false
    val hull = shipAlias(item.name).removeSuffix(" explorer").let { if (it == "600i executive edition") "600i executive" else it }
    if (hull.isEmpty()) return false
    val offer = offerModel()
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
