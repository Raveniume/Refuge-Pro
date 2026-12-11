package com.refuge.next.data

import org.json.JSONObject
import java.util.Locale

/** Both amounts must use the same catalogue currency and tax basis. */
fun upgradeDiscount(msrp: Int, editionPrice: Int): Int =
    if (msrp > 0 && editionPrice > 0 && editionPrice < msrp) msrp - editionPrice else 0

data class UpgradePriceTerms(val currencyCode: String, val isTaxInclusive: Boolean) {
    fun display(cents: Int): String = String.format(Locale.ROOT, "%s %.2f", currencyCode, cents / 100.0)
}

internal fun upgradePriceTerms(response: JSONObject): UpgradePriceTerms? {
    val pricing = response.optJSONObject("data")?.optJSONObject("app")?.optJSONObject("pricing") ?: return null
    val currencyCode = pricing.opt("currencyCode") as? String ?: return null
    val taxInclusive = pricing.opt("isTaxInclusive") as? Boolean ?: return null
    if (!currencyCode.matches(Regex("[A-Z]{3}"))) return null
    return UpgradePriceTerms(currencyCode, taxInclusive)
}

data class UpgradePriceQuote(
    val sourceShipId: Int,
    val targetShipId: Int,
    val skuId: Int,
    val upgradePrice: Int,
    val terms: UpgradePriceTerms,
) {
    fun display(): String {
        if (terms.currencyCode != "USD") return terms.display(upgradePrice)
        val amount = java.math.BigDecimal.valueOf(upgradePrice.toLong(), 2).toPlainString().removeSuffix(".00")
        return "$" + amount
    }
}

fun parseUpgradeUsdCents(value: String): Int? {
    val normalized = value.trim().removePrefix("US$").removePrefix("$").removePrefix("USD ").replace(",", "")
    if (!normalized.matches(Regex("[0-9]+(?:\\.[0-9]{1,2})?"))) return null
    return runCatching { normalized.toBigDecimal().movePointRight(2).intValueExact() }.getOrNull()
}
