package com.refuge.next.material

import android.content.Context
import android.content.ContextWrapper
import androidx.test.platform.app.InstrumentationRegistry
import com.refuge.next.data.MarketRepository
import com.refuge.next.data.ProductionTranslationRepository
import com.refuge.next.data.TerminalCategory
import com.refuge.next.data.WikiTerminalRepository
import com.refuge.next.data.readFieldAsset
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.*
import org.junit.Test

/** Isolated disk and HTTP fixtures. The real signed-in app cache is never modified. */
class MarketCacheTest {
    @Test
    fun openingVehiclesLeavesOtherCategoriesUnloadedAndMigratesOldRows() = runBlocking {
        val host = InstrumentationRegistry.getInstrumentation().targetContext
        val scratch = Files.createTempDirectory(host.cacheDir.toPath(), "category-test-").toFile()
        val ctx =
            object : ContextWrapper(host) {
                override fun getApplicationContext(): Context = this

                override fun getFilesDir(): File = scratch
            }
        val file = File(scratch, "terminal_items.json")
        try {
            val repo = WikiTerminalRepository(ctx, ProductionTranslationRepository(host))
            val initial = repo.awaitCategory(TerminalCategory.VEHICLES)
            assertTrue(initial.size > 250)
            assertEquals(initial.size, repo.cachedItems().size)
            assertTrue(repo.cachedItems().all { it.category == TerminalCategory.VEHICLES })
            val guns = repo.awaitCategory(TerminalCategory.PERSONAL)
            assertTrue(guns.any { it.name.contains("P4-AR") })
            assertEquals(initial.size + guns.size, repo.cachedItems().size)
            file.writeText(
                """[{"id":"demo","category":"VEHICLES","name":"Legacy ship"},{"id":"t","category":"PERSONAL","name":"Demo gear"}]"""
            )
            val previous = WikiTerminalRepository(ctx, ProductionTranslationRepository(host))
            assertEquals("demo", previous.awaitCategory(TerminalCategory.VEHICLES).single().id)
            assertFalse(previous.cachedItems().any { it.category == TerminalCategory.PERSONAL })
            assertTrue(previous.awaitCategory(TerminalCategory.PERSONAL).any { it.id == "t" })
            assertTrue(previous.awaitCategory(TerminalCategory.COOLERS).size > 10)
            assertEquals("demo", previous.awaitCategory(TerminalCategory.VEHICLES).single().id)
            file.writeText(
                """[{"id":"old","category":"VEHICLES","name":"Old ship","loadoutData":{"version":"4.10.3-LIVE.13165946"}}]"""
            )
            val upgraded = WikiTerminalRepository(ctx, ProductionTranslationRepository(host))
            assertEquals(
                initial.map { it.id },
                upgraded.awaitCategory(TerminalCategory.VEHICLES).map { it.id },
            )
        } finally {
            file.delete()
            File(scratch, "wiki-details").delete()
            scratch.delete()
        }
        Unit
    }

    @Test
    fun expiredIncompleteAndCorruptPriceUpdatesPreserveUsableQuotes() = runBlocking {
        val host = InstrumentationRegistry.getInstrumentation().targetContext
        val scratch = Files.createTempDirectory(host.cacheDir.toPath(), "quote-test-").toFile()
        val ctx =
            object : ContextWrapper(host) {
                override fun getApplicationContext(): Context = this

                override fun getFilesDir(): File = scratch
            }
        val release = readFieldAsset(ctx, "market").getString("version")
        val server = readFieldAsset(ctx, "prices").put("status", "ok").toString()
        val control = AtomicInteger(0)
        val calls = AtomicInteger(0)
        val client =
            OkHttpClient.Builder()
                .addInterceptor { chain ->
                    calls.incrementAndGet()
                    val req = chain.request()
                    check(req.header("Cookie") == null && req.header("Authorization") == null)
                    val body =
                        when {
                            control.get() == 1 -> throw IOException("offline")
                            req.url.encodedPath.endsWith("game_versions") -> {
                                val live = if (control.get() == 2) "newer-release" else release
                                """{"status":"ok","data":{"live":"$live"}}"""
                            }
                            control.get() == 3 -> """{"status":"ok","data":[]}"""
                            else -> server
                        }
                    Response.Builder()
                        .request(req)
                        .protocol(Protocol.HTTP_1_1)
                        .code(200)
                        .message("OK")
                        .body(body.toResponseBody())
                        .build()
                }
                .build()
        val folder = File(scratch, "verse-market")
        val file = File(folder, "prices-$release.json")
        try {
            val repo = MarketRepository(ctx, client)
            val baseline = repo.prices()
            assertFalse(file.exists())
            // Multiple views share a single manifest + price request.
            val results = List(4) { async { repo.checkPrices(true) } }.awaitAll()
            assertEquals(2, calls.get())
            val live = results.first()
            assertNotSame(baseline, live)
            assertTrue(results.all { it === live })
            val saved = file.readText()
            val reopened = MarketRepository(ctx, client)
            assertSame(reopened.prices(), reopened.checkPrices(force = false))
            assertEquals(2, calls.get())
            for (mode in 1..3) {
                control.set(mode)
                val error = runCatching { repo.checkPrices(true) }.exceptionOrNull()
                assertNotNull(error)
                assertSame(live, repo.prices())
                assertEquals(saved, file.readText())
            }
            file.writeText("{")
            assertEquals(baseline.quotes, MarketRepository(ctx, client).prices().quotes)
            file.writeText(server.replace(release, "old-release"))
            assertEquals(baseline.quotes, MarketRepository(ctx, client).prices().quotes)
            control.set(0)
            assertEquals(baseline.quotes, MarketRepository(ctx, client).checkPrices(false).quotes)
            assertEquals(saved, file.readText())
        } finally {
            file.delete()
            folder.delete()
            scratch.delete()
        }
        Unit
    }
}
