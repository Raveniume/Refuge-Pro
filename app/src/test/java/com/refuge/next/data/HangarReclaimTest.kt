package com.refuge.next.data

import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class HangarReclaimTest {
    @Test fun nativeSavedSecretOpensOnlyAfterUnlockForTheReviewedAccount() = runBlocking {
        val steps = mutableListOf<String>()
        suspend fun attempt(accept: Boolean, switched: Boolean = false, saved: Boolean = true, clear: Boolean = false): String {
            steps.clear()
            var active = true
            val response = authorizeReclaim(saved, "typed", { active }, {
                steps += "unlock"
                if (switched) active = false
                accept
            }, {
                steps += "vault"
                if (clear) null else "saved"
            }) { password ->
                assertEquals(if (saved) "saved" else "typed", password)
                steps += "submit"
                mapOf("status" to "CONFIRMED")
            }
            return response.getValue("status") as String
        }
        assertEquals("CANCELLED", attempt(false))
        assertEquals(listOf("unlock"), steps)
        assertEquals("PASSWORD_REQUIRED", attempt(true, clear = true))
        assertEquals(listOf("unlock","vault"), steps)
        assertTrue(runCatching { attempt(true, switched = true) }.isFailure)
        assertEquals(listOf("unlock"), steps)
        assertEquals("CONFIRMED", attempt(true))
        assertEquals(listOf("unlock","vault","submit"), steps)
        assertEquals("CONFIRMED", attempt(true, saved = false))
        assertEquals(listOf("unlock","submit"), steps)
    }

    @Test fun reclaimReadsJustTheReviewedPagesAndRejectsChangedPledges() = runBlocking {
        val a = HangarItem("Paint", "$5", "2026-12-14", 0, id = 913, page = 2, originalName = "Paint")
        val b = a.copy(id = 982)
        val cached = listOf(a, b)
        var pages = 0
        var scans = 0
        suspend fun check(rows: List<HangarItem>, full: List<HangarItem> = emptyList()) =
            verifyReclaimSelection(listOf(b.id, a.id), cached,
                { page -> pages++; assertEquals(2, page); rows }, { scans++; full })
        assertEquals(listOf(b.id, a.id), check(cached).keys.toList())
        assertEquals(1, pages)
        assertEquals(0, scans)
        assertEquals(b, check(listOf(a), cached).getValue(b.id))
        assertEquals(1, scans)
        for (changed in listOf(a.copy(price = "$15"), a.copy(isReclaimable = false),
            a.copy(originalName = "Other"), a.copy(status = "Gifted"))) {
            assertTrue(runCatching { check(listOf(changed, b)) }.isFailure)
        }
        assertTrue(runCatching { check(listOf(a,b,b)) }.isFailure)
        assertTrue(runCatching { check(listOf(a),listOf(a)) }.isFailure)
    }

    @Test fun prepareUsesTheFirstDistinctPledgeIdsForQuantity() {
        val request = HangarReclaimRequest.prepare("2", 3, listOf(101, 102, 103), true, "secret", "account-1")
        assertEquals("account-1", request.expectedAccount)
        assertEquals(listOf(101L, 102L), request.pledgeIds)
        assertEquals(mapOf("pledge_id" to "101", "current_password" to "secret"), request.bodyFor(101))
    }

    @Test fun prepareRejectsIncompleteIdentityList() {
        assertThrows(IllegalArgumentException::class.java) {
            HangarReclaimRequest.prepare("2", 2, listOf(101), true, "secret")
        }
    }

    @Test fun runnerStopsAfterRejectedResponseAndStillRefreshes() = runBlocking {
        val request = HangarReclaimRequest.prepare("3", 3, listOf(1, 2, 3), true, "secret")
        val sent = mutableListOf<Long>()
        var refreshed = 0
        val result = runHangarReclaim(request, true, validate = {}, send = { id, _ ->
            sent += id
            if (id == 2L) "余额不足" else null
        }, onConfirmed = {}, refresh = { refreshed++ })
        assertEquals(listOf(1L, 2L), sent)
        assertEquals(listOf(1L), result.confirmedIds)
        assertEquals("余额不足", result.failure)
        assertEquals(1, refreshed)
        assertFalse(result.complete)
    }

    @Test fun diskFailureAfterSuccessDoesNotInviteResubmission() = runBlocking {
        val sent = mutableListOf<Long>()
        val result = runHangarReclaim(HangarReclaimRequest.prepare("2", 2, listOf(2,3),true,"secret"),
            true, validate = {}, send = { id,_ -> sent += id; null },
            onConfirmed = { error("disk full") }, refresh = {})
        assertEquals(listOf(2L),sent)
        assertEquals(sent,result.confirmedIds)
        assertNull(result.uncertainId)
        assertFalse(result.complete)
        assertTrue(result.message.contains("已回收 1/2 件"))
        assertFalse(result.message.contains("disk full"))
    }

    @Test fun runnerMarksTransportExceptionAsUncertainAndDoesNotRetry() = runBlocking {
        val request = HangarReclaimRequest.prepare("1", 1, listOf(9), true, "secret")
        var calls = 0
        val result = runHangarReclaim(request, true, validate = {}, send = { _, _ ->
            calls++
            error("connection lost")
        }, onConfirmed = {}, refresh = {})
        assertEquals(1, calls)
        assertEquals(9L, result.uncertainId)
        assertTrue(result.message.contains("机库日志") && result.message.contains("避免重复提交"))
    }
}
