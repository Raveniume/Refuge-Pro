package com.refuge.next.data

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class CatalogCartTest {
    private fun fixture() = JSONObject("""{"data":{"account":{"isAnonymous":false},"store":{
        "search":{"resources":[{"id":42,"__typename":"TySku","title":"Test ship","minQty":1,"maxQty":5,
            "nativePrice":{"amount":3000,"discounted":2500},"stock":{"unlimited":true}}]},
        "cart":{"lineItems":[{"skuId":42,"qty":1},{"skuId":"42","qty":1},{"skuId":99,"qty":4}]}}}}""")

    @Test fun scopedQuoteUsesDiscountAndSubtractsAllExistingLinesForThatSku() {
        val offer = parseCatalogCartOffer(fixture(), "test", "42")
        assertEquals(2500, offer.unitUsdCents)
        assertEquals(2, offer.inCart)
        assertEquals(3, offer.maximumToAdd)
        validateCatalogCartAdd(offer, offer, 3)
        assertThrows(IllegalStateException::class.java) { validateCatalogCartAdd(offer, offer.copy(maximumToAdd = 2), 3) }
        assertThrows(IllegalStateException::class.java) { validateCatalogCartAdd(offer, offer.copy(unitUsdCents = 3000), 1) }
        assertThrows(IllegalStateException::class.java) { validateCatalogCartAdd(offer, offer.copy(account = "other"), 1) }
        assertThrows(IllegalStateException::class.java) { validateCatalogCartAdd(offer, offer.copy(sku = "99"), 1) }
        assertThrows(IllegalStateException::class.java) { validateCatalogCartAdd(offer, offer, 0) }
    }

    @Test fun anonymousSoldOutAndMissingSkuNeverProduceAnAddableQuote() {
        val response = fixture()
        val root = response.getJSONObject("data")
        root.getJSONObject("account").put("isAnonymous", true)
        assertThrows(IllegalStateException::class.java) { parseCatalogCartOffer(response, "test", "42") }
        root.getJSONObject("account").put("isAnonymous", false)
        val sku = root.getJSONObject("store").getJSONObject("search").getJSONArray("resources").getJSONObject(0)
        sku.put("stock", JSONObject().put("available", false))
        assertEquals(0, parseCatalogCartOffer(response, "test", "42").maximumToAdd)
        sku.put("__typename", "TyProduct")
        assertThrows(IllegalStateException::class.java) { parseCatalogCartOffer(response, "test", "42") }
        assertThrows(IllegalStateException::class.java) { parseCatalogCartOffer(response, "test", "99") }
        assertThrows(IllegalArgumentException::class.java) { catalogCartVariables("demo-item") }
    }

    @Test fun limitedCreditAddChecksStockVariantAccountAndCartAtSubmitTime() {
        val offer = parseCatalogCartOffer(fixture(), "one", "42").copy(creditWave = true, inCart = 0,
            maximumToAdd = 1, availableNow = true, stockLimited = true)
        validateCatalogCartAdd(offer, offer, 1)
        for (ineligible in listOf(offer.copy(account = "other"), offer.copy(isWarbond = true),
            offer.copy(inCart = 1), offer.copy(availableNow = false), offer.copy(stockLimited = false))) {
            assertThrows(IllegalStateException::class.java) { validateCatalogCartAdd(offer, ineligible, 1) }
        }
    }

    @Test fun onlyExplicitBooleanAcknowledgementCompletesTheRequest() {
        fun result(value: String) = JSONObject("""{"data":{"store":{"cart":{"mutations":{"add":$value}}}}}""")
        assertTrue(catalogCartAcknowledgement(result("true")))
        assertFalse(catalogCartAcknowledgement(result("false")))
        assertThrows(IllegalStateException::class.java) { catalogCartAcknowledgement(result("null")) }
        assertThrows(IllegalStateException::class.java) { catalogCartAcknowledgement(result("\"true\"")) }
        assertThrows(IllegalStateException::class.java) { catalogCartAcknowledgement(JSONObject()) }
    }
}
