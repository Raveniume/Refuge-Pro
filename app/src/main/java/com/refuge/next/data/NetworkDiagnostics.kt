package com.refuge.next.data

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import com.refuge.next.BuildConfig
import kotlinx.coroutines.*
import okhttp3.*
import java.io.IOException
import java.net.*
import java.time.Instant
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLException

/** Only fixed service labels, numeric transport timings and status codes enter the journal. */
internal object NetworkDiagnostics {
    private val history = ArrayDeque<String>()
    private val clock = java.time.format.DateTimeFormatter.ISO_INSTANT
    private val probes = listOf(
        "https://robertsspaceindustries.com/",
        "https://robertsspaceindustries.com/ship-matrix/index",
        "https://cdn.erkul.games/LIVE/catalog.bin",
        "https://api.star-citizen.wiki/api/vehicles?page%5Bsize%5D=1",
        "https://scmdb.net/data/versions.json",
        "https://scm.flowcld.com/app-api/system/website/config"
    )
    private val client by lazy { OkHttpClient.Builder().followRedirects(false).retryOnConnectionFailure(false)
        .callTimeout(12,TimeUnit.SECONDS).build() }

    private fun hostName(url: HttpUrl): String = when (url.host) {
        "robertsspaceindustries.com", "www.robertsspaceindustries.com" -> when {
            url.encodedPath == "/" -> "RSI Home"
            url.encodedPath.contains("signin") || url.encodedPath.contains("login") -> "RSI Login"
            url.encodedPath.startsWith("/account") -> "RSI Account"
            url.encodedPath.contains("graphql") -> "RSI GraphQL"
            url.encodedPath.startsWith("/ship-matrix") -> "RSI Matrix"
            else -> "RSI"
        }
        "cdn.erkul.games" -> "Erkul"
        "api.star-citizen.wiki" -> "Wiki"
        "scmdb.net" -> "SCMDB"
        "scm.flowcld.com" -> "SCM"
        "raw.githubusercontent.com" -> "GitHub"
        "api.github.com" -> "GitHub API"
        "cdn.jsdelivr.net" -> "jsDelivr"
        "biaoju.site","image.biaoju.site" -> "Biaoju"
        else -> "Other"
    }

    internal fun failure(e: Throwable): String = when(e) {
        is UnknownHostException -> "DNS"
        is SSLException -> "TLS"
        is SocketTimeoutException -> "Timeout"
        is ConnectException, is NoRouteToHostException -> "Connect"
        is java.io.InterruptedIOException -> "Timeout"
        is RsiWebSessionExpired -> "Session expired"
        is RsiStoreThrottled -> "Rate limited"
        is org.json.JSONException -> "Response format"
        else -> "I/O"
    }

    @Synchronized private fun add(row: String) {
        if (history.size >= 160) history.removeFirst()
        history.addLast(clock.format(Instant.now()) + "  " + row)
    }
    fun session(expired: Boolean) = add(if (expired) "RSI  Session expired" else "RSI  Sign-in rejected")
    @Synchronized fun clear() = history.clear()
    @Synchronized fun lines() = history.toList()

    class Trace : EventListener() {
        private var phase = "Request"
        private var started = System.nanoTime()
        private val stages = StringBuilder()
        private var previous = started
        private fun mark(name: String) {
            val now = System.nanoTime()
            if (stages.length < 120) stages.append(" $name=").append((now-previous)/1000000).append("ms")
            previous = now
        }
        override fun callStart(call: Call) { started = System.nanoTime(); previous = started }
        override fun dnsStart(call: Call, domainName: String) { phase = "DNS" }
        override fun dnsEnd(call: Call, domainName: String, inetAddressList: List<InetAddress>) {
            mark("DNS");phase = "Connect"
        }
        override fun connectStart(call: Call, inetSocketAddress: InetSocketAddress, proxy: Proxy) { phase = "Connect" }
        override fun secureConnectStart(call: Call) { mark("TCP"); phase = "TLS" }
        override fun secureConnectEnd(call: Call, handshake: Handshake?) { mark("TLS");phase = "Request" }
        override fun requestHeadersStart(call: Call) { phase = "Response" }
        override fun responseHeadersEnd(call: Call, response: Response) {
            phase = "HTTP " + response.code
            if (response.header("cf-mitigated") == "challenge") phase += " Challenge"
            if (response.header("Content-Type")?.contains("text/html")==true) phase += " HTML"
        }
        private fun finish(call: Call, status: String) {
            val duration = (System.nanoTime()-started)/1000000
            add(hostName(call.request().url) + "  " + status + "  " + duration + "ms" + stages)
        }
        override fun callEnd(call: Call) = finish(call,phase)
        override fun callFailed(call: Call, ioe: IOException) = finish(call,phase + " / " + failure(ioe))
    }

    private fun network(context: Context): String {
        val m = context.getSystemService(ConnectivityManager::class.java)
        val caps = m.getNetworkCapabilities(m.activeNetwork) ?: return "Offline"
        return listOf(NetworkCapabilities.TRANSPORT_WIFI to "Wi-Fi",
            NetworkCapabilities.TRANSPORT_CELLULAR to "Mobile",NetworkCapabilities.TRANSPORT_ETHERNET to "Ethernet",
            NetworkCapabilities.TRANSPORT_VPN to "VPN").filter { caps.hasTransport(it.first) }
            .joinToString("+") { it.second }.ifBlank { "Other" } +
            if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) "" else " (unvalidated)"
    }

    fun report(context: Context) = "Refuge " + BuildConfig.VERSION_NAME + "  Android " + Build.VERSION.SDK_INT +
        "  " + network(context) + "  UTC\n" + lines().joinToString("\n")

    suspend fun check(): List<Map<String,Any>> = coroutineScope {
        probes.map { address -> async(Dispatchers.IO) {
            val url = Request.Builder().url(address).build()
            val start = System.nanoTime()
            var ok = false
            val result = try {
                client.newCall(url).execute().use { response ->
                    ok = (response.isSuccessful || address == probes.first() && response.isRedirect &&
                        response.header("Location")?.let { url.url.resolve(it)?.host == url.url.host } == true) &&
                        response.header("cf-mitigated") != "challenge" &&
                        (address == probes.first() || response.header("Content-Type")?.contains("text/html") != true)
                    if (response.header("cf-mitigated") == "challenge") "Challenge" else "HTTP " + response.code
                }
            } catch (e: IOException) { failure(e) }
            val elapsed = (System.nanoTime()-start)/1000000
            add("Test " + hostName(url.url) + "  " + result + "  " + elapsed + "ms")
            mapOf("name" to hostName(url.url),"ms" to elapsed,"status" to result,"ok" to ok)
        }}.awaitAll()
    }
}

internal fun OkHttpClient.Builder.recordNetwork() =
    eventListenerFactory { NetworkDiagnostics.Trace() }
