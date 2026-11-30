package com.refuge.next.data

/** Fields shared by the upstream stack key, plus the variant fields exposed by this client. */
private data class HangarStackKey(
    val name: String, val status: String, val price: String, val contents: List<String>,
    val artwork: String?, val entries: List<HangarIncludedItem>, val giftable: Boolean, val reclaimable: Boolean,
    val insurance: String, val upgrade: Boolean, val canUpgrade: Boolean,
    val from: String?, val to: String?, val containedShip: String?, val finalShip: String?, val shipId: Int?,
)

private fun HangarItem.stackKey() = HangarStackKey(
    originalName.takeUnless { it.isBlank() || it == "—" } ?: title,
    status, price.trim().let { raw ->
        raw.removePrefix("$").replace(",", "").toBigDecimalOrNull()?.stripTrailingZeros()?.toPlainString() ?: raw
    }, includedItems, imageUrl?.substringBefore('?'), includedEntries.map { it.copy(imageUrl = it.imageUrl?.substringBefore('?')) }, isGiftable, isReclaimable,
    insurance, isUpgrade, canUpgrade, upgradeFrom, upgradeTo, containedShip, resolvedFinalShip, shipId,
)

internal data class HangarStack(val members: List<HangarItem>, val unidentified: Int) {
    val quantity: Int get() = members.size + unidentified
    val first: HangarItem get() = members.first()

    fun reclaimFrom(selected: HangarItem): HangarItem {
        val ids = (listOf(selected.id) + members.map { it.id }).filter { it > 0 }.distinct()
        return selected.copy(quantity = ids.size, idList = ids)
    }
}

/** Accepts both a per-pledge response and an older already-stacked local snapshot. */
internal fun stackHangarItems(rows: List<HangarItem>): List<HangarStack> {
    val primaryIds = rows.mapNotNullTo(hashSetOf()) { it.id.takeIf { id -> id > 0 } }
    val seen = hashSetOf<Long>()
    val groups = rows.groupBy { it.stackKey() }
    return groups.values.mapNotNull { entries ->
        var unidentified = 0
        val members = buildList {
            for (row in entries) {
                val ids = (listOf(row.id) + row.idList).filter { it > 0 }.distinct()
                if (ids.isEmpty()) {
                    add(row.copy(quantity = 1, idList = emptyList()))
                    unidentified += (row.quantity - 1).coerceAtLeast(0)
                    continue
                }
                var added = false
                for (id in ids) {
                    if (id != row.id && id in primaryIds) continue
                    if (!seen.add(id)) continue
                    // An old aggregate contains IDs but only its representative's date and page.
                    add(if (row.id == id) row.copy(quantity = 1, idList = listOf(id))
                        else row.copy(id = id, date = "—", page = -1, quantity = 1, idList = listOf(id)))
                    added = true
                }
                if (added) unidentified += (row.quantity - ids.size).coerceAtLeast(0)
            }
        }
        if (members.isEmpty()) null else HangarStack(members, unidentified)
    }
}
