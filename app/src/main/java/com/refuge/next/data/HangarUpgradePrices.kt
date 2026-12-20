package com.refuge.next.data

/** A held CCU contributes its own melt value, including a genuine zero-cost pledge. */
internal class HangarUpgradePrices(catalog: List<CcuShip>) {
    private val prices = catalog.filter { it.purchasePrice > 0 }
        .groupBy { it.normalizedAlias() }
        .mapValues { (_, entries) -> entries.map { it.purchasePrice }.distinct().singleOrNull() }

    fun resolve(row: HangarItem): HangarItem {
        val from = row.upgradeFromPrice?.let(::hangarPriceCents) ?: row.upgradeFrom?.let { prices[shipAlias(it)] }
        val to = row.upgradeToPrice?.let(::hangarPriceCents) ?: row.upgradeTo?.let { prices[shipAlias(it)] }
        val value = if (from != null && to != null && to >= from) to - from else null
        val paid = hangarPriceCents(row.price)
        return row.copy(
            upgradeFromPrice = from?.let(::formatHangarCents),
            upgradeToPrice = to?.let(::formatHangarCents),
            currentValue = value?.let(::formatHangarCents) ?: row.currentValue,
            savings = if (value != null && paid != null) formatHangarCents(value - paid) else "—",
        )
    }
}
