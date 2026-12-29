package com.refuge.next.data

import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class StoreCatalogAccessTest {
    private val member = StoreCatalogLogin("owner", 1)

    @Test fun recentStoreCheckBelongsToOneSessionAndOneAudience() {
        val check = StoreDirectoryCheck(member.key, 50_000L)
        assertTrue(check.recent(member, member.owner, 50_000))
        assertTrue(check.recent(member, member.owner, 139_999))
        assertFalse(check.recent(member, member.owner, 140_000))
        assertFalse(check.recent(member, member.owner, 49_999))
        assertFalse(check.recent(member, "public", 52_000))
        assertFalse(check.recent(null, "public", 52_000))
        assertFalse(check.recent(member.copy(generation = 2), member.owner, 52_000))
        assertFalse(check.recent(member.copy(owner = "other"), "other", 52_000))
        assertTrue(StoreDirectoryCheck("public", 50_000).recent(null, "public", 52_000))
        assertNotEquals(check.marker, check.copy(updated = 50_001).marker)
    }

    @Test fun rejectedMemberRefreshRestartsFromAnAnonymousDirectoryWithoutMemberRows() = runBlocking {
        val requests = mutableListOf<String>()
        var restricted = false
        val rows = readStoreDirectory(member, { member }, { restricted = it }) {
            requests += it
            if (it == member.owner) throw RsiWebSessionExpired()
            check(restricted)
            listOf("public offer")
        }
        assertEquals(listOf(member.owner, "public"), requests)
        assertEquals(listOf("public offer"), rows)
        assertTrue(restricted)
        assertEquals("member offer", readStoreDirectory(member, { member }, { restricted = it }) { "member offer" })
        assertFalse(restricted)
    }

    @Test fun offlinePublicFailureKeepsTheRestrictedViewAndNeverRestoresMemberCache() = runBlocking {
        var restricted = false
        val offline = java.io.IOException()
        val failure = runCatching { readStoreDirectory(member, { member }, { restricted = it }) {
            if (it == member.owner) throw RsiGraphqlUnauthorized() else throw offline
        } }.exceptionOrNull()
        assertSame(offline, failure)
        assertTrue(restricted)
    }

    @Test fun networkFailuresAndAccountSwitchesDoNotDowngradeAnotherLogin() = runBlocking {
        for (error in listOf(RsiStoreThrottled(), java.io.IOException(), RsiWebSessionExpired())) {
            val current = if (error is RsiWebSessionExpired) member.copy(generation = 2) else member
            val failure = runCatching { readStoreDirectory(member, { current }, { fail("unexpected audience change") }) {
                assertEquals(member.owner, it)
                throw error
            } }.exceptionOrNull()
            assertNotNull(failure)
            if (error !is RsiWebSessionExpired) assertSame(error, failure)
        }
    }
}
