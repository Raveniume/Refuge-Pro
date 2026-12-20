package com.refuge.next.data

import javax.crypto.KeyGenerator
import org.junit.Assert.*
import org.junit.Test
import okhttp3.Cookie
import okhttp3.HttpUrl.Companion.toHttpUrl

class RsiRememberedLoginTest {
    @Test fun encryptedAccountBoundEnvelopeUsesNewIvAndRetainsCase() {
        val key = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
        val vault = RsiRememberedLogin { key }
        val name = "Pilot@example.invalid"
        val sample = "  小写aB45?  "
        val envelope = vault.seal(name, sample)
        assertNotEquals(envelope, vault.seal(name, sample))
        assertFalse(sample in envelope)
        assertEquals(sample, vault.open(name.lowercase(), envelope))
        assertTrue(runCatching { vault.open("other@example.invalid", envelope) }.isFailure)
        val altered = (if (envelope.startsWith("A")) "B" else "A") + envelope.drop(1)
        assertTrue(runCatching { vault.open(name, altered) }.isFailure)
    }

    @Test fun automaticLoginOnlyRotatesTheSameOwnerAndInvalidatesEarlierCredentialResponses() {
        val prior = RsiSession("a@example.invalid", "d", "t", generation=8, tokenRevision=3, deviceRevision=5,
            siteCookies=mapOf("/account" to RsiSiteCookie("old", Long.MAX_VALUE, 4)))
        val fresh = RsiSession(prior.email, "d2", "t2")
        val restored = prior.reauthenticated(fresh)
        assertEquals(8L, restored.generation)
        assertEquals(4L, restored.tokenRevision)
        assertEquals(6L, restored.deviceRevision)
        assertTrue(runCatching { prior.reauthenticated(fresh.copy(email = "other@example.invalid")) }.isFailure)
        val origin = "https://robertsspaceindustries.com/account/pledges".toHttpUrl()
        val delayed = listOf("Rsi-Token=late; Path=/", "_rsi_device=late; Path=/","Rsi-Account-Auth=late; Path=/account")
            .map { Cookie.parse(origin, it)!! }
        assertEquals(restored, mergeIssuedRsiCredentials(prior, restored, origin, delayed))
        assertTrue(rsiRequestCookies(origin, restored, emptyList()).none { it.name == "Rsi-Account-Auth" })
    }
}
