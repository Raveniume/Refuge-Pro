package com.refuge.next.data

import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import java.io.IOException

class HangarPledgeActionsTest {
    private val item = HangarItem("Pledge", "$20", "2026-10-01", 0, id = 42, status = "Attributed")
    private val gift = PledgeActionRequest.gift(42, item.status, true, "fixture@example.com", "Fixture", "fixture")
    private val recall = PledgeActionRequest.recall(42, "Gifted")

    private class Fixture(var row: HangarItem) {
        var marker: String? = null
        var sends = 0
        var refreshes = 0
        var invalidations = 0
        var sameAccount = true
        suspend fun submit(request: PledgeActionRequest, post: () -> String?): UpgradeActionResult =
            submitPledgeChange(request, { check(sameAccount) }, { refreshes++; listOf(row) }, {},
                { marker }, { marker = it }, { sends++; post() }, { invalidations++ })
    }

    @Test fun giftAndRecallConfirmOnlyAfterFreshStatesAndUseOneId() = runBlocking {
        val f = Fixture(item)
        assertEquals(UpgradeActionStatus.CONFIRMED, f.submit(gift) {
            f.row = item.copy(status = "Gifted", isGiftable = false); null
        }.status)
        assertNull(f.marker)
        assertEquals(UpgradeActionStatus.CONFIRMED, f.submit(recall) { f.row = item; null }.status)
        assertEquals(2, f.sends)
        assertEquals(4, f.refreshes)
        assertEquals(2, f.invalidations)
        assertEquals(mapOf("pledge_id" to "42"), recall.body())
        assertFalse(gift.toString().contains("fixture@example.com"))
    }

    @Test fun refusalKeepsServerReasonAndAllowsExplicitNewConfirmation() = runBlocking {
        val f = Fixture(item)
        val refused = f.submit(gift) { "Recipient not eligible" }
        assertEquals(UpgradeActionStatus.REJECTED, refused.status)
        assertEquals("Recipient not eligible", refused.message)
        assertNull(f.marker)
        f.submit(gift) { f.row = item.copy(status = "Gifted"); null }
        assertEquals(2, f.sends)
    }

    @Test fun interruptedResponseStaysPendingUntilReadOnlyReconciliation() = runBlocking {
        val f = Fixture(item)
        assertEquals(UpgradeActionStatus.UNCERTAIN, f.submit(gift) { throw IOException() }.status)
        assertEquals("pending:GIFT", f.marker)
        assertEquals(UpgradeActionStatus.UNCERTAIN, f.submit(gift) { error("must not resend") }.status)
        f.row = item.copy(status = "Gifted", isGiftable = false)
        assertEquals(UpgradeActionStatus.CONFIRMED, f.submit(gift) { error("already received") }.status)
        assertEquals(1, f.sends)
        assertNull(f.marker)
    }

    @Test fun staleEligibilityAndChangedAccountNeverDispatch() = runBlocking {
        val f = Fixture(item.copy(isGiftable = false))
        assertTrue(runCatching { f.submit(gift) { null } }.isFailure)
        f.sameAccount = false
        assertTrue(runCatching { f.submit(recall) { null } }.isFailure)
        assertEquals(0, f.sends)
        assertNull(f.marker)
    }

    @Test fun pendingReclaimOnTheSameIdBlocksGiftAfterRestart() = runBlocking {
        val f = Fixture(item).apply { marker = "pending:RECLAIM" }
        val outcome = f.submit(gift) { error("unresolved reclaim must block further mutations") }
        assertEquals(UpgradeActionStatus.UNCERTAIN, outcome.status)
        assertEquals(0, f.sends)
        assertFalse(observedPledgeState("RECLAIM", item))
        assertTrue(observedPledgeState("RECLAIM", null))
    }
}
