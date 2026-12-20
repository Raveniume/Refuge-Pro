package com.refuge.next.data

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class HangarUpgradePricesTest {
    private val upgrade = HangarItem("CCU", "$10", "", 0,
        upgradeFrom = "RSI Galaxy", upgradeTo = "600i Touring Module", isUpgrade = true)
    private val ships = listOf(
        CcuShip("1", "Galaxy", 40000, 0), CcuShip("2", "600i Touring", 43500, 0)
    )

    @Test fun fromAndToPricesDetermineTheDiscountAfterPaidMelt() {
        val prices = HangarUpgradePrices(ships)
        val result = prices.resolve(upgrade)
        assertEquals("$400", result.upgradeFromPrice)
        assertEquals("$435", result.upgradeToPrice)
        assertEquals("$35", result.currentValue)
        assertEquals("$25", result.savings)
        assertEquals("$35", prices.resolve(upgrade.copy(price = "$0")).savings)
        assertEquals("$24.75", prices.resolve(upgrade.copy(price = "$10.25")).savings)
    }

    @Test fun unknownAndAmbiguousPricesCannotBecomeZeroCostUpgrades() {
        val prices = HangarUpgradePrices(ships + CcuShip("3", "Galaxy", 50000, 0))
        assertNull(prices.resolve(upgrade).upgradeFromPrice)
        assertEquals("—", prices.resolve(upgrade).savings)
        assertEquals("—", HangarUpgradePrices(ships).resolve(upgrade.copy(price = "—")).savings)
        assertEquals("$25", prices.resolve(upgrade.copy(upgradeFromPrice = "$400")).savings)
    }

    @Test fun aMissingLogPageIsNotAnEmptyTimeline() {
        fun page(count: Int, body: String) = JSONObject().put("success", 1)
            .put("data", JSONObject().put("pagecount", count).put("rendered", body))
        assertEquals(0 to "", validatedPledgeLogPage(page(0, ""), 1, null))
        assertEquals(2 to "row", validatedPledgeLogPage(page(2, "row"), 2, 2))
        for (bad in listOf(JSONObject(), page(1, ""), page(2, "row").put("success", 0))) {
            assertThrows(IllegalStateException::class.java) { validatedPledgeLogPage(bad, 1, null) }
        }
        assertThrows(IllegalStateException::class.java) { validatedPledgeLogPage(page(1, "row"), 2, 2) }
    }
}
