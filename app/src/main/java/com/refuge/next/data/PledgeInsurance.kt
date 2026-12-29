package com.refuge.next.data

/**
 * Non-illustrated insurance is usually in the pledge's extra titles. Keep the title
 * boundaries: HTML text flattening can join a ship number and a month count.
 */
internal object PledgeInsurance {
    private val lifetime = Regex("""(?i)\blifetime[\s\p{Z}-]+insurance\b|\bLTI\b|永久保险|终身保险""")
    private val term = Regex(
        """(?i)(?<![a-z0-9])(\d{1,4})[\s\p{Z}\p{Pd}]*(months?|years?|个?月|年)[\s\p{Z}]*(?:insurance\b|保险)"""
    )
    private val compact = Regex("""(?i)(\d{1,4})\s*([my])""")

    private fun months(amount: String, unit: String): Int =
        amount.toInt() * if (unit.startsWith("y", true) || unit == "年") 12 else 1

    fun longest(
        titles: List<String>,
        entries: List<HangarIncludedItem>,
        saved: String = "—",
    ): String {
        if (lifetime.containsMatchIn(saved)) return "LTI"
        val previous = compact.matchEntire(saved.trim())
        var best = previous?.let { months(it.groupValues[1], it.groupValues[2]) } ?: 0
        val texts = sequence {
            if (previous == null && saved != "—") yield(saved)
            yieldAll(titles)
            for (entry in entries) {
                yield(entry.title)
                if (entry.subtitle.isNotBlank()) yield(entry.subtitle)
            }
        }
        for (text in texts) {
            if (lifetime.containsMatchIn(text)) return "LTI"
            for (match in term.findAll(text)) {
                best = maxOf(best, months(match.groupValues[1], match.groupValues[2]))
            }
        }
        return when {
            best == 0 -> saved
            best % 12 == 0 -> "${best / 12}Y"
            else -> "${best}M"
        }
    }

    fun group(label: String): String {
        if (label == "LTI") return "永久保险"
        val match = compact.matchEntire(label) ?: return "其他"
        return if (months(match.groupValues[1], match.groupValues[2]) >= 120) "10年及以上" else "其他"
    }
}

/**
 * Run after collecting all included items, including the additional targets stored
 * only in an upgrade's JSON. Loading a saved row must give the same result.
 */
internal fun HangarItem.withPledgeTerms(fallbackText: (() -> String)? = null): HangarItem {
    val type = if (isUpgrade) "升级" else typeLabel
    val explicit = PledgeInsurance.longest(includedItems, includedEntries, insurance)
    val policy = if (explicit == "—" && fallbackText != null)
        PledgeInsurance.longest(listOf(fallbackText()), emptyList()) else explicit
    return if (policy == insurance && type == typeLabel) this
        else copy(insurance = policy, typeLabel = type)
}
