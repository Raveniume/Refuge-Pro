package com.refuge.next.data

import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class UpgradeActionsTest {
    @Test fun validationFailureNeverMarksOrDispatches() = runBlocking {
        var sent = 0
        var pending = false
        try {
            submitUpgradeOnce({ error("account changed") }, { pending = true }, { sent++; true }, {}, {})
            fail("must reject")
        } catch (_: IllegalStateException) { }
        assertFalse(pending)
        assertEquals(0, sent)
    }

    @Test fun lostResponseRemainsPendingWithoutRetry() = runBlocking {
        var sent = 0
        var pending = false
        val result = submitUpgradeOnce({}, { pending = true }, { sent++; throw java.io.IOException() }, {}, { pending = false })
        assertEquals(UpgradeActionStatus.UNCERTAIN, result.status)
        assertTrue(pending)
        assertEquals(1, sent)
    }

    @Test fun explicitRejectionCanBeCorrectedButSuccessIsRecorded() = runBlocking {
        var pending = false
        var confirmed = false
        val rejected = submitUpgradeOnce({}, { pending = true }, { false }, { confirmed = true }, { pending = false })
        assertEquals(UpgradeActionStatus.REJECTED, rejected.status)
        assertFalse(pending)
        assertFalse(confirmed)
        val accepted = submitUpgradeOnce({}, { pending = true }, { true }, { confirmed = true }, { pending = false })
        assertEquals(UpgradeActionStatus.CONFIRMED, accepted.status)
        assertTrue(confirmed)
    }

    @Test fun malformedAcknowledgementIsNotARejectionThatCanBeRetried() = runBlocking {
        val result = submitUpgradeOnce({}, {}, { upgradeAcknowledgement(Int.MIN_VALUE) }, {}, { fail("must stay pending") })
        assertEquals(UpgradeActionStatus.UNCERTAIN, result.status)
    }

    @Test fun applyRequestUsesExactUpstreamFieldNames() {
        assertEquals(mapOf("upgrade_id" to "72", "pledge_id" to "91", "current_password" to "test-only"),
            ApplyOwnedUpgradeRequest(72, 91, "account").body("test-only"))
    }
}
