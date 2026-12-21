package com.refuge.next.data

import okhttp3.Cookie
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class RsiSessionRotationTest {
    private val url = "https://robertsspaceindustries.com/account/pledges".toHttpUrl()
    private val initial = RsiSession("fixture@example.invalid", "device-a", "token-a", generation = 5)
    private fun issued(vararg cookies: String) = cookies.map { Cookie.parse(url, it)!! }

    @Test fun recoveryCanOnlyFollowTheSameSiteLocalizedLandingPageOnce() {
        val home = url.resolve("/")!!
        val localized = home.resolve("/en/")!!
        assertEquals(localized, localizedRsiHome(home, "/en/"))
        assertEquals(home.resolve("/fr-FR/"), localizedRsiHome(home, "/fr-FR/"))
        for (location in listOf(null, "/", "//example.invalid/en/", "http://robertsspaceindustries.com/en/",
            "/en/account/pledges", "/en/?next=checkout", "https://user@robertsspaceindustries.com/en/")) {
            assertNull(localizedRsiHome(home, location))
        }
        assertNull(localizedRsiHome(localized, "/fr/"))
    }

    @Test fun localizedHangarRedirectKeepsTheProtectedRouteButAnotherOriginOrPageCannotMatch() {
        assertEquals("/account/pledges", rsiPageRoute(url.resolve("/en/account/pledges?page=0")!!))
        assertEquals(rsiPageRoute(url), rsiPageRoute(url.resolve("/fr/account/pledges")!!))
        assertEquals("/account/buy-back-pledges", rsiPageRoute(url.resolve("/en/account/buy-back-pledges")!!))
        assertNotEquals(rsiPageRoute(url), rsiPageRoute(url.resolve("/en/connect")!!))
        assertNull(rsiPageRoute("https://example.org/en/account/pledges".toHttpUrl()))
    }

    @Test fun capturedRequestCannotMixItsHeadersWithAnotherLoginsCookies() {
        val switched = initial.copy(generation = 6, token = "other", device = "other-device")
        val jar = RsiCookieJar { switched }
        val sent = jar.forSession(url, initial).associate { it.name to it.value }
        assertEquals(initial.token, sent["Rsi-Token"])
        assertEquals(initial.device, sent["_rsi_device"])
        assertFalse(sent.containsValue(switched.token))
    }

    @Test fun identityProbeMayRotateTheTokenItJustAuthenticated() {
        val home = issued("Rsi-Token=intermediate; Path=/; Secure")
        val verified = issued("Rsi-Token=verified; Path=/; Secure", "_rsi_device=renewed; Path=/; Secure")
        val accepted = mergeIssuedRsiCredentials(initial, initial, url, home + verified)!!
        assertEquals("verified", accepted.token)
        assertEquals("renewed", accepted.device)
        assertEquals(1L, accepted.tokenRevision)
    }

    @Test fun concurrentCsrfReadsShareOnlyAnIdenticalLoginSnapshot() {
        val refresh = RsiCsrfRefresh()
        val entered = java.util.concurrent.CountDownLatch(1)
        val release = java.util.concurrent.CountDownLatch(1)
        val reads = java.util.concurrent.atomic.AtomicInteger()
        val result = initial.copy(csrf = "csrf")
        val call = {
            refresh.read(initial) {
                reads.incrementAndGet()
                entered.countDown()
                check(release.await(5, java.util.concurrent.TimeUnit.SECONDS))
                result
            }
        }
        val first = java.util.concurrent.FutureTask(call)
        val second = java.util.concurrent.FutureTask(call)
        Thread(first).start()
        assertTrue(entered.await(5, java.util.concurrent.TimeUnit.SECONDS))
        val follower = Thread(second).apply { start() }
        try {
            val end = System.nanoTime() + java.util.concurrent.TimeUnit.SECONDS.toNanos(3)
            while (follower.state != Thread.State.WAITING && System.nanoTime() < end) Thread.yield()
            assertEquals(Thread.State.WAITING, follower.state)
            val other = initial.copy(generation = 6)
            assertSame(other, refresh.read(other) { other })
        } finally {
            release.countDown()
        }
        assertSame(result, first.get())
        assertSame(result, second.get())
        assertEquals(1, reads.get())
        assertSame(initial, refresh.read(initial) { initial })
    }

    @Test fun checkoutRecoveryOnlyUsesAnUnambiguousLauncherPairAtTheRsiRoot() {
        val root = url.resolve("/")!!
        val header = "_rsi_device=d; Rsi-Token=t; Rsi-Account-Auth=site; unrelated=q"
        assertEquals(mapOf("Rsi-Token" to "t", "_rsi_device" to "d"),
            checkoutLauncherPair(root, header).associate { it.name to it.value })
        assertTrue(checkoutLauncherPair(root, "$header; Rsi-Token=stale").isEmpty())
        assertTrue(checkoutLauncherPair(root, "Rsi-Token=t").isEmpty())
        assertTrue(checkoutLauncherPair(url, header).isEmpty())
        assertTrue(checkoutLauncherPair("https://example.org/".toHttpUrl(), header).isEmpty())
    }

    @Test fun partialGraphqlResponsesDoNotConfirmExpiry() {
        val response = JSONObject().put("data", JSONObject().put("account", JSONObject().put("isAnonymous", true)))
        assertTrue(response.confirmsAnonymousAccount())
        assertFalse(response.put("errors", org.json.JSONArray().put("temporary failure")).confirmsAnonymousAccount())
        assertFalse(JSONObject().confirmsAnonymousAccount())
    }

    @Test fun verifiedRotationFeedsFreshClientsAndPreservesCookieScope() {
        val rotated = mergeIssuedRsiCredentials(initial, initial, url, issued(
            "Rsi-Token=token-b; Path=/; Secure", "_rsi_device=device-b; Path=/; Secure",
            "Rsi-Account-Auth=site-b; Path=/account; Secure",
        ))!!
        val afterRestart = rsiRequestCookies(url, rotated, emptyList()).associate { it.name to it.value }
        assertEquals(mapOf("Rsi-Token" to "token-b", "_rsi_device" to "device-b", "Rsi-Account-Auth" to "site-b"), afterRestart)
        assertFalse(rsiRequestCookies(url.resolve("/graphql")!!, rotated, emptyList()).any { it.name == "Rsi-Account-Auth" })
        assertTrue(rotated.tokenRevision > initial.tokenRevision && rotated.deviceRevision > initial.deviceRevision)
    }

    @Test fun delayedResponsesCannotRollBackCredentialsEvenAfterSameValueReturns() {
        val b = mergeIssuedRsiCredentials(initial, initial, url, issued("Rsi-Token=b; Path=/; Secure"))!!
        val a = mergeIssuedRsiCredentials(b, b, url, issued("Rsi-Token=token-a; Path=/; Secure"))!!
        val late = mergeIssuedRsiCredentials(initial, a, url, issued("Rsi-Token=late; Path=/; Secure",
            "_rsi_device=device-b; Path=/; Secure"))!!
        assertEquals("token-a", late.token)
        assertEquals("device-b", late.device)
        assertEquals(a.tokenRevision, late.tokenRevision)
        val older = mergeIssuedRsiCredentials(initial, late, url, issued("_rsi_device=late; Path=/; Secure"))!!
        assertEquals(late, older)
        assertNull(mergeIssuedRsiCredentials(initial, initial.copy(generation = 6), url, issued("Rsi-Token=x; Path=/; Secure")))
        assertNull(mergeIssuedRsiCredentials(initial, initial.copy(email = "other"), url, issued("Rsi-Token=x; Path=/; Secure")))
    }

    @Test fun cancelingAnUnfinishedLoginDoesNotDisableTheActiveSession() {
        val activeJar = RsiCookieJar { initial }
        val challengeJar = RsiCookieJar(keepChallengeCredentials = true) { null }
        val challenge = url.resolve("/api/launcher/v3/signin")!!
        val cookies = issued("Rsi-Token=challenge-token; Path=/; Secure", "captcha=fixture; Path=/; Secure")
        challengeJar.saveFromResponse(challenge, cookies)
        assertEquals("challenge-token", challengeJar.loadForRequest(challenge).single { it.name == "Rsi-Token" }.value)
        assertEquals(initial.token, activeJar.loadForRequest(url).single { it.name == "Rsi-Token" }.value)
        assertFalse(activeJar.loadForRequest(url).any { it.name == "captcha" })
        challengeJar.clear()
        assertTrue(challengeJar.loadForRequest(challenge).isEmpty())
        assertEquals(initial.device, activeJar.loadForRequest(url).single { it.name == "_rsi_device" }.value)
    }

    @Test fun independentPathsSurviveColdRestoreAndScopedRevocation() {
        val prior = initial.copy(accountAuth = "site-wide", accountAuthPath = "/")
        val page = mergeIssuedRsiCredentials(prior, prior, url, issued("Rsi-Account-Auth=only-account; Path=/account; Max-Age=900; Secure"))!!
        val exchange = url.resolve("/api/account/v2/setAuthToken")!!
        // The other response was already in flight and has the earlier baseline.
        val both = acceptedWebSessionCookies(prior, page, exchange,
            listOf(Cookie.parse(exchange, "Rsi-Account-Auth=only-api; Secure")!!))!!
        val restored = initial.copy(siteCookies = decodeSiteCookies(encodeSiteCookies(both.scopedSiteCookies())))
        fun siteValues(s: RsiSession?, path: String) =
            rsiRequestCookies(url.resolve(path)!!, s, emptyList()).filter { it.name == "Rsi-Account-Auth" }.map { it.value }
        assertEquals(listOf("only-account", "site-wide"), siteValues(restored, "/account/pledges"))
        assertEquals(listOf("only-api", "site-wide"), siteValues(restored, "/api/account/v2/setAuthToken"))
        assertEquals(listOf("site-wide"), siteValues(restored, "/graphql"))
        assertEquals(both.scopedSiteCookies().getValue("/account").expiresAt, restored.scopedSiteCookies().getValue("/account").expiresAt)
        val revoked = mergeIssuedRsiCredentials(restored, restored, url,
            issued("Rsi-Account-Auth=; Max-Age=0; Path=/account; Secure"))!!
        assertEquals(listOf("site-wide"), siteValues(revoked, "/account/pledges"))
        val stale = mergeIssuedRsiCredentials(restored, revoked, url, issued("Rsi-Account-Auth=late; Path=/account; Secure"))!!
        assertEquals(revoked, stale)
        assertEquals(listOf("only-api", "site-wide"), siteValues(stale, "/api/account/v2"))
        assertTrue(siteValues(null, "/account/pledges").isEmpty())
        assertNull(mergeIssuedRsiCredentials(prior, initial.copy(generation = 6), url, issued("Rsi-Account-Auth=x; Path=/")))
        assertNull(mergeIssuedRsiCredentials(prior, initial.copy(email = "other"), url, issued("Rsi-Account-Auth=x; Path=/")))
        val legacyImplicit = initial.copy(accountAuth = "legacy", accountAuthPath = "")
        assertTrue(siteValues(legacyImplicit, "/graphql").isEmpty())
        assertEquals(listOf("legacy"), siteValues(legacyImplicit, "/api/account/v2"))
    }

    @Test fun expiredScopedAndAnonymousCredentialsCannotReplaceValidLogin() {
        assertEquals(initial, mergeIssuedRsiCredentials(initial, initial, url, issued(
            "Rsi-Token=expired; Path=/; Max-Age=0", "_rsi_device=wrong; Path=/internal",
            "Rsi-Account-Auth=; Path=/; Secure",
        )))
        val unexpected = issued("Rsi-Account-Auth=anonymous; Path=/; Secure")
        assertFalse(rsiRequestCookies(url, initial, unexpected).any { it.name == "Rsi-Account-Auth" })
        assertNull(mergeIssuedRsiCredentials(initial, initial, "https://cdn.robertsspaceindustries.com/".toHttpUrl(), unexpected))
        fun account(anonymous: Boolean, email: String) = JSONObject().put("data", JSONObject()
            .put("account", JSONObject().put("isAnonymous", anonymous).put("email", email)))
        assertTrue(authenticatedAccountRead(account(false, initial.email), initial))
        assertFalse(authenticatedAccountRead(account(true, initial.email), initial))
        assertFalse(authenticatedAccountRead(account(false, "someone-else"), initial))
        assertFalse(authenticatedRsiPage("/account/pledges", "<h1>Restricted Area</h1><div class='list-items'></div>"))
        assertFalse(authenticatedRsiPage("/en/login", "<div class='list-items'></div>"))
        assertTrue(authenticatedRsiPage("/account/pledges", "<div class='list-items'></div>"))
    }
}
