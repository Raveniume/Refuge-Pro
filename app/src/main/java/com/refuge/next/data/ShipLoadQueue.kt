package com.refuge.next.data

import okhttp3.Call
import java.io.IOException
import java.lang.ref.SoftReference
import java.util.concurrent.CancellationException
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executor
import java.util.concurrent.Executors

/** One active card, plus the ship the user can immediately go back to. */
internal class ShipLoadQueue<T : Any>(
    private val executor: Executor = Executors.newFixedThreadPool(2),
) {
    data class Key(val id: Int, val digest: String?)

    class Transfer {
        @Volatile private var stopped = false
        @Volatile private var current: Call? = null

        fun cancel() {
            stopped = true
            current?.cancel()
        }

        fun checkActive() {
            if (stopped) throw CancellationException("Ship view changed")
        }

        fun <R> fetch(call: Call, read: () -> R): R {
            current = call
            try {
                checkActive()
                return read()
            } catch (e: IOException) {
                // OkHttp reports a cancelled call as an IOException. Do not
                // treat it as a failed mirror and start another download.
                checkActive()
                throw e
            } finally {
                current = null
            }
        }
    }

    private class Load<T>(val transfer: Transfer, val result: CompletableFuture<T>)
    private val pending = LinkedHashMap<Key, Load<T>>(2, .75f, true)
    private var recent: SoftReference<Pair<Key, T>>? = null
    private var requested: Key? = null

    @Synchronized
    fun load(key: Key, read: (Transfer) -> CompletableFuture<T>): CompletableFuture<T> {
        requested = key
        recent?.get()?.takeIf { it.first == key }?.let {
            return CompletableFuture.completedFuture(it.second)
        }
        pending[key]?.let { return it.result }
        if (pending.size >= 2) {
            val oldest = pending.entries.first()
            pending.remove(oldest.key)
            oldest.value.transfer.cancel()
            oldest.value.result.cancel(false)
        }
        val transfer = Transfer()
        val result = CompletableFuture.supplyAsync({
            transfer.checkActive()
            read(transfer)
        }, executor).thenCompose { it }
        val job = Load(transfer, result)
        pending[key] = job
        result.whenComplete { model, failure ->
            synchronized(this) {
                if (pending.remove(key, job) && requested == key && failure == null) {
                    recent = SoftReference(key to model)
                }
            }
        }
        return result
    }
}
