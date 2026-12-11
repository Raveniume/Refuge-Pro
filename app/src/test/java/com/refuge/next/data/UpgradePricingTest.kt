package com.refuge.next.data

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class UpgradePricingTest {
    @Test fun discountRequiresPositiveLowerEditionPrice() {
        assertEquals(2500, upgradeDiscount(10000, 7500))
        assertEquals(0, upgradeDiscount(10000, 0))
        assertEquals(0, upgradeDiscount(10000, 10000))
        assertEquals(0, upgradeDiscount(10000, 12000))
    }

    @Test fun usdParsingRejectsAmbiguousOrNegativeValues() {
        assertEquals(12345, parseUpgradeUsdCents("US$123.45"))
        assertEquals(null, parseUpgradeUsdCents("free"))
        assertEquals(null, parseUpgradeUsdCents("-1.00"))
        assertEquals(null, parseUpgradeUsdCents("1.234"))
    }

    @Test fun quotesRetainTheCurrencyAndTaxBasisReturnedByRsi() {
        val result = JSONObject("""{"data":{"app":{"pricing":{"currencyCode":"EUR","isTaxInclusive":true}}}}""")
        val terms = requireNotNull(upgradePriceTerms(result))
        val quote = UpgradePriceQuote(10, 20, 201, 1234, terms)
        assertEquals("EUR 12.34", quote.display())
        assertEquals("$12.34", quote.copy(terms = UpgradePriceTerms("USD", false)).display())
        assertEquals("$12.30", quote.copy(upgradePrice = 1230, terms = UpgradePriceTerms("USD", false)).display())
        assertEquals("$12", quote.copy(upgradePrice = 1200, terms = UpgradePriceTerms("USD", true)).display())
        assertNotEquals(quote, quote.copy(terms = UpgradePriceTerms("USD", true)))
        assertNotEquals(quote, quote.copy(terms = UpgradePriceTerms("EUR", false)))
        result.getJSONObject("data").getJSONObject("app").getJSONObject("pricing").remove("isTaxInclusive")
        assertNull(upgradePriceTerms(result))
    }

    @Test fun headerCountUsesAvailablePositiveCcuDifferenceOnly() {
        val catalog = listOf(
            CurrentCcuShipPricing(10000, listOf(CurrentCcuSkuPrice(7500, true, unlimitedStock = true))),
            CurrentCcuShipPricing(10000, listOf(CurrentCcuSkuPrice(7500, false, unlimitedStock = true))),
            CurrentCcuShipPricing(10000, listOf(CurrentCcuSkuPrice(10000, true, unlimitedStock = true))),
            CurrentCcuShipPricing(10000, listOf(CurrentCcuSkuPrice(9000, true, availableStock = 0))),
        )
        assertEquals(1, countCurrentCcuDiscountShips(catalog))
    }
}
