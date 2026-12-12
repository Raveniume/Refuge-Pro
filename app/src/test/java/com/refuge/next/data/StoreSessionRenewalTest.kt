package com.refuge.next.data

import kotlinx.coroutines.runBlocking
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class StoreSessionRenewalTest {
    private fun account(anonymous: Boolean) = JSONObject("""{"data":{"account":{"isAnonymous":$anonymous}}}""")

    @Test fun eitherExpiredReadSignalRenewsOnceAndReturnsTheNewCatalog() = runBlocking {
        for (initial401 in listOf(false, true)) {
            var reads = 0
            var renewals = 0
            val catalog = account(false)
            val result = readRsiCatalogOrAccountWithRenewal({ renewals++ }) {
                if (++reads == 2) catalog else if (initial401) throw RsiGraphqlUnauthorized() else account(true)
            }
            assertSame(catalog, result)
            assertEquals(2, reads)
            assertEquals(1, renewals)
        }
    }

    @Test fun secondRejectionIsFinalAndOnlyExplicitAnonymityExpiresTheAccount() = runBlocking {
        for (second401 in listOf(false, true)) {
            var reads = 0
            var renewals = 0
            val failure = runCatching {
                readRsiCatalogOrAccountWithRenewal({ renewals++ }) {
                    if (++reads == 1 || second401) throw RsiGraphqlUnauthorized()
                    account(true)
                }
            }.exceptionOrNull()
            assertEquals(if (second401) RsiGraphqlUnauthorized::class.java else RsiWebSessionExpired::class.java, failure?.javaClass)
            assertEquals(2, reads)
            assertEquals(1, renewals)
        }
    }

    @Test fun throttlingAndServerErrorsNeverTriggerRenewal() = runBlocking {
        for (error in listOf(RsiStoreThrottled(), IllegalStateException("HTTP 503"))) {
            var reads = 0
            val failure = runCatching {
                readRsiCatalogOrAccountWithRenewal({ fail("no renewal") }) { reads++; throw error }
            }.exceptionOrNull()
            assertSame(error, failure)
            assertEquals(1, reads)
        }
    }

    @Test fun transportDoesNotFollowUpARejectedMutation() {
        val sends = java.util.concurrent.atomic.AtomicInteger()
        val server = com.sun.net.httpserver.HttpServer.create(java.net.InetSocketAddress("127.0.0.1", 0), 0)
        for (code in listOf(401, 503)) server.createContext("/$code") { exchange ->
            sends.incrementAndGet()
            exchange.requestBody.use { it.readBytes() }
            exchange.responseHeaders.add("Retry-After", "0")
            exchange.sendResponseHeaders(code, -1)
            exchange.close()
        }
        server.start()
        val client = okhttp3.OkHttpClient.Builder().retryOnConnectionFailure(false).followRedirects(false).build()
        try {
            for (code in listOf(401, 503)) {
                sends.set(0)
                val request = okhttp3.Request.Builder().url("http://127.0.0.1:${server.address.port}/$code")
                    .post(singleUseRsiBody("{}".toRequestBody())).build()
                client.newCall(request).execute().use { assertEquals(code, it.code) }
                assertEquals(1, sends.get())
            }
        } finally {
            client.connectionPool.evictAll()
            server.stop(0)
        }
    }

    @Test fun unauthorizedWriteIsNeverReplayed() = runBlocking {
        var sends = 0
        val result = submitUpgradeOnce({}, {}, { sends++; throw RsiGraphqlUnauthorized() },
            { fail("unexpected confirmation") }, { fail("ambiguous response must stay pending") })
        assertEquals(1, sends)
        assertEquals(UpgradeActionStatus.UNCERTAIN, result.status)
    }
}
