package com.refuge.next.data

import com.refuge.next.data.ShipLoadQueue.Key
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Request
import org.junit.Assert.*
import org.junit.Test
import org.junit.Rule
import org.junit.rules.TemporaryFolder
import java.io.IOException
import java.util.concurrent.CompletableFuture
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

class ShipLoadQueueTest {
    @get:Rule val folder = TemporaryFolder()
    private val direct = java.util.concurrent.Executor { it.run() }
    private val a = Key(325, "centaurus")
    private val b = Key(308, "clipper")
    private val c = Key(244, null)

    @Test fun thirdShipCanOpenWhileTwoPreviousDownloadsAreStalled() {
        val workers = Executors.newFixedThreadPool(2)
        val queue = ShipLoadQueue<String>(workers)
        val started = CountDownLatch(2)
        val finish = CountDownLatch(1)
        val cancelled = CountDownLatch(1)
        val attempts = AtomicInteger(0)
        val client = OkHttpClient()
        val base = client.newCall(Request.Builder().url("https://example.invalid/").build())
        val connection = object : Call by base {
            override fun cancel() {
                base.cancel()
                cancelled.countDown()
            }
        }
        val dir = folder.newFolder("ships")
        try {
            val first = queue.load(a) { transfer ->
                val ship = ShipAsset(a.id, "scene", "flight/325.flight", "f".repeat(40), "0".repeat(64))
                ship.resolve(dir) { _, _ ->
                    attempts.incrementAndGet()
                    transfer.fetch(connection) {
                        started.countDown()
                        check(cancelled.await(8, TimeUnit.SECONDS))
                        throw IOException("Call cancelled")
                    }
                }
                error("Discarded ship must not be installed")
            }
            val second = queue.load(b) {
                started.countDown()
                check(finish.await(8, TimeUnit.SECONDS))
                CompletableFuture.completedFuture("Clipper")
            }
            assertTrue(started.await(5, TimeUnit.SECONDS))
            val packaged = queue.load(c) { CompletableFuture.completedFuture("Galaxy") }
            assertEquals("Galaxy", packaged.get(3, TimeUnit.SECONDS))
            assertTrue(connection.isCanceled())
            assertTrue(first.isCompletedExceptionally)
            assertFalse(second.isDone)
            finish.countDown()
            assertEquals("Clipper", second.get(3, TimeUnit.SECONDS))
            assertEquals(1, attempts.get())
            assertEquals("Galaxy", queue.load(c) { error("Should still be warm") }.join())
        } finally {
            cancelled.countDown()
            finish.countDown()
            workers.shutdownNow()
            workers.awaitTermination(3, TimeUnit.SECONDS)
        }
    }

    @Test fun revisitingTheFirstShipRetainsItsTransferAndCancelsTheOther() {
        val queue = ShipLoadQueue<Int>(direct)
        val painting = CompletableFuture<Int>()
        val first = queue.load(a) { painting }
        val second = queue.load(b) { CompletableFuture() }
        assertSame(first, queue.load(a) { error("Duplicate download") })
        assertEquals(244, queue.load(c) { CompletableFuture.completedFuture(244) }.join())
        assertTrue(second.isCancelled)
        painting.complete(325)
        assertEquals(325, first.join())
        assertEquals(244, queue.load(c) { error("Late callback replaced current ship") }.join())
    }

    @Test fun failedPaintAndUpdatedRevisionsReloadInsteadOfReusingOldGeometry() {
        val queue = ShipLoadQueue<String>(direct)
        val textures = CompletableFuture<String>()
        val failed = queue.load(a) { textures }
        textures.completeExceptionally(IOException("texture"))
        assertTrue(failed.isCompletedExceptionally)
        assertEquals("old", queue.load(a) { CompletableFuture.completedFuture("old") }.join())
        assertEquals("new", queue.load(a.copy(digest = "new")) {
            CompletableFuture.completedFuture("new")
        }.join())
    }
}
