package com.refuge.next.data

import okhttp3.Cookie
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.Assert.*
import org.junit.Test

class RsiRequestCookiesTest {
    private val url = "https://robertsspaceindustries.com/account/pledges".toHttpUrl()
    private val session = RsiSession("test@example.test", "test-device", "test-token", "test-account")
    @Test fun challengeCookiesDoNotReplacePersistedAuthentication() {
        val challenge = Cookie.parse(url, "csrf=test-challenge; Path=/; Secure")!!
        val old = Cookie.parse(url, "Rsi-Token=stale-token; Path=/; Secure")!!
        val cookies = rsiRequestCookies(url, session, listOf(challenge, old)).associate { it.name to it.value }
        assertEquals("test-challenge", cookies["csrf"])
        assertEquals("test-token", cookies["Rsi-Token"])
        assertEquals("test-device", cookies["_rsi_device"])
        assertEquals("test-account", cookies["Rsi-Account-Auth"])
    }
    @Test fun authenticationNeverFollowsRedirectsToUnrelatedHosts() {
        assertTrue(rsiRequestCookies("https://example.test/".toHttpUrl(), session, emptyList()).isEmpty())
        assertTrue(rsiRequestCookies("https://fake-robertsspaceindustries.com/".toHttpUrl(), session, emptyList()).isEmpty())
    }
    @Test fun signedOutChallengeFlowRetainsItsCookies() {
        val challenge = Cookie.parse(url, "challenge=test-challenge; Path=/; Secure")!!
        assertEquals(listOf(challenge), rsiRequestCookies(url, null, listOf(challenge)))
    }

    @Test fun confirmedWebHandshakePersistsTheRotatedCookiesForANewClient() {
        val endpoint = url.resolve("/api/account/v2/setAuthToken")!!
        val cookies = listOf("Rsi-Account-Auth=new-auth", "Rsi-Token=new-token")
            .map { Cookie.parse(endpoint, "$it; Path=/; Secure")!! }
        val updated = acceptedWebSessionCookies(session, session, endpoint, cookies)!!
        val request = rsiRequestCookies(url, updated, emptyList()).associate { it.name to it.value }
        assertEquals("new-auth", request["Rsi-Account-Auth"])
        assertEquals("new-token", request["Rsi-Token"])
        assertEquals(session.device, request["_rsi_device"])
    }

    @Test fun staleHandshakesAndAnonymousResponsesCannotReplaceTheStoredSession() {
        val endpoint = url.resolve("/api/account/v2/setAuthToken")!!
        val rotated = Cookie.parse(endpoint, "Rsi-Account-Auth=outdated; Path=/; Secure")!!
        val newer = session.copy(accountAuth = "current")
        assertEquals(newer, acceptedWebSessionCookies(session, newer, endpoint, listOf(rotated)))
        assertNull(acceptedWebSessionCookies(session, session.copy(email = "other@example.test"), endpoint, listOf(rotated)))
        assertNull(acceptedWebSessionCookies(session, session.copy(token = "other-login"), endpoint, listOf(rotated)))
        assertNull(acceptedWebSessionCookies(session, session, url, listOf(rotated)))
        val expired = Cookie.parse(endpoint, "Rsi-Account-Auth=; Path=/; Max-Age=0")!!
        val deleted = acceptedWebSessionCookies(session, session, endpoint, listOf(expired))!!
        assertFalse(rsiRequestCookies(url, deleted, emptyList()).any { it.name == "Rsi-Account-Auth" })
    }

    @Test fun issuerCanGiveAnExplicitCookieForAccountPagesWithoutSharingItWithGraphql() {
        val issuer = url.resolve("/api/account/v2/setAuthToken")!!
        val raw = "Rsi-Account-Auth=new-auth; pAtH=/account; Domain=.robertsspaceindustries.com; Secure"
        val cookie = Cookie.parse(issuer, raw)!!
        assertFalse(cookie.matches(issuer))
        assertTrue(hasExplicitAuthPath(listOf(raw)))
        val stored = acceptedWebSessionCookies(session, session, issuer, listOf(cookie))!!
        assertEquals(setOf("/", "/account"), stored.scopedSiteCookies().keys)
        assertTrue(rsiRequestCookies(url, stored, emptyList()).any { it.value == "new-auth" })
        assertFalse(rsiRequestCookies(url.resolve("/graphql")!!, stored, emptyList()).any { it.value == "new-auth" })
    }

    @Test fun implicitWebGrantUsesOnlyTheIssuingDirectoryOnTheCanonicalSite() {
        val issuer = url.resolve("/api/account/v2/setAuthToken")!!
        val raw = "Rsi-Account-Auth=new-auth; HttpOnly; Secure"
        val cookie = Cookie.parse(issuer, raw)!!
        assertFalse(hasExplicitAuthPath(listOf(raw)))
        assertEquals("/api/account/v2", cookie.path)
        val stored = acceptedWebSessionCookies(session, session, issuer, listOf(cookie))!!
        assertTrue(rsiRequestCookies(issuer, stored, emptyList()).any { it.value == "new-auth" })
        for (path in listOf("/graphql", "/account/pledges?page=2")) {
            assertFalse(rsiRequestCookies(url.resolve(path)!!, stored, emptyList()).any { it.value == "new-auth" })
        }
        assertFalse(rsiRequestCookies(url.resolve("/store/pledge/cart")!!, stored, emptyList()).any { it.value == "new-auth" })
        for (other in listOf("https://cdn.robertsspaceindustries.com/graphql", "http://robertsspaceindustries.com/graphql",
            "https://robertsspaceindustries.com:8443/graphql")) {
            assertTrue(rsiRequestCookies(other.toHttpUrl(), stored, listOf(cookie)).isEmpty())
        }
    }
}
