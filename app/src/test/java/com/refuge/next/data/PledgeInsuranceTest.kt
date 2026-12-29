package com.refuge.next.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class PledgeInsuranceTest {
    private val upgrade = HangarItem(
        "Upgrade - Galaxy to 600i Touring", "$10", "—", 0, id = 45,
        isUpgrade = true, typeLabel = "舰船 / 游戏包", status = "Attributed",
        includedItems = listOf("600i Name Reservation", "120 Month Insurance")
    )

    @Test fun oldUpgradeSnapshotsRecoverPlainExtrasAndPreserveIdentity() {
        val item = upgrade.withPledgeTerms()
        assertEquals(upgrade.copy(typeLabel = "升级", insurance = "10Y"), item)
        assertSame(item, item.withPledgeTerms())
        assertTrue(item.matchesLegacyFilters(mapOf("保险" to setOf("10年及以上"))))
        assertFalse(item.matchesLegacyFilters(mapOf("保险" to setOf("其他"))))
        assertEquals("10年及以上", PledgeInsurance.group(item.insurance))
        assertEquals("10年及以上", PledgeInsurance.group("121M"))
        assertEquals("其他", PledgeInsurance.group("119M"))
    }

    @Test fun upgradeTargetsOutsideVisibleTextSurviveLiveRefreshAndCacheRead() {
        val visible = listOf("6 Month Insurance")
        val targets = listOf("600i Touring", "600i Name Reservation", "120 Month Insurance")
        val row = upgrade.copy(includedItems = visible + targets.drop(1))
        val live = row.withPledgeTerms { error("structured coverage takes precedence") }
        assertEquals("10Y", live.insurance)
        assertSame(live, live.withPledgeTerms())
        val textOnly = upgrade.copy(includedItems = emptyList()).withPledgeTerms { "6 Month Insurance" }
        assertEquals("6M", textOnly.insurance)
        assertSame(textOnly, textOnly.withPledgeTerms())
    }

    @Test fun selectTheLongestDurationWithoutAddingTerms() {
        val entries = listOf(HangarIncludedItem("Ship", subtitle = "6-Month Insurance"))
        fun policy(vararg fields: String) = PledgeInsurance.longest(fields.toList(), entries, "3M")
        assertEquals("6M", policy("120 Rocket Pack"))
        assertEquals("10Y", policy("12 months insurance", "120\u00a0Month\u00a0Insurance"))
        assertEquals("10Y", policy("10-Year Insurance", "6 Month Insurance"))
        assertEquals("10Y", policy("120 个月保险"))
        assertEquals("12Y", policy("12年保险"))
        assertEquals("LTI", policy("Lifetime Insurance", "120 Month Insurance"))
        assertEquals("LTI", PledgeInsurance.longest(listOf("6 Month Insurance"), entries, "LTI"))
        assertEquals("永久保险", PledgeInsurance.group("LTI"))
    }

    @Test fun unrelatedNumbersAndPartialLabelsDoNotCreateInsurance() {
        val terms = listOf("600i", "120", "Month Insurance", "MULTI", "6 months", "12Y", "C2")
        assertEquals("—", PledgeInsurance.longest(terms, emptyList()))
        assertEquals("—", PledgeInsurance.longest(listOf("600i Name Reservation"), emptyList()))
        assertEquals("6M", PledgeInsurance.longest(terms, emptyList(), "6M"))
        assertEquals("其他", PledgeInsurance.group("—"))
    }
}
