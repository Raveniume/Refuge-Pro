package com.refuge.next.data

import okhttp3.Cookie
import okhttp3.HttpUrl
import org.json.JSONArray
import org.json.JSONObject
import org.jsoup.Jsoup
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutionException
import java.util.concurrent.FutureTask

/** Coalesce overlapping home-page requests that would otherwise rotate one login twice. */
internal class RsiCsrfRefresh {
    private val pending = ConcurrentHashMap<RsiSession, FutureTask<RsiSession>>()

    fun read(snapshot: RsiSession, request: () -> RsiSession): RsiSession {
        val newRead = FutureTask(request)
        val existing = pending.putIfAbsent(snapshot, newRead)
        val task = existing ?: newRead
        try {
            if (existing == null) task.run()
            return task.get()
        } catch (failure: ExecutionException) {
            throw failure.cause ?: failure
        } finally {
            if (existing == null) pending.remove(snapshot, task)
        }
    }
}

internal val rsiCredentialNames = setOf("Rsi-Token", "_rsi_device", "Rsi-Account-Auth")

data class RsiSiteCookie(val value: String, val expiresAt: Long, val revision: Long)

internal fun RsiSession.scopedSiteCookies(): Map<String, RsiSiteCookie> {
    if (siteCookies.isNotEmpty() || accountAuth.isBlank()) return siteCookies
    // Earlier builds used an empty string to identify the setAuthToken default directory.
    val path = accountAuthPath.ifEmpty { "/api/account/v2" }
    return if (path.startsWith('/')) mapOf(path to RsiSiteCookie(accountAuth, accountAuthExpiresAt, authRevision)) else emptyMap()
}

internal fun encodeSiteCookies(grants: Map<String, RsiSiteCookie>): String = JSONArray().apply {
    grants.forEach { (path, item) ->
        put(JSONObject().put("path", path).put("value", item.value).put("expiry", item.expiresAt).put("revision", item.revision))
    }
}.toString()

internal fun decodeSiteCookies(encoded: String?): Map<String, RsiSiteCookie> {
    if (encoded == null) return emptyMap()
    return runCatching {
        val rows = JSONArray(encoded)
        buildMap {
            for (i in 0 until rows.length()) {
                val row = rows.getJSONObject(i)
                val path = row.getString("path")
                if (path.startsWith('/')) put(path, RsiSiteCookie(row.getString("value"), row.getLong("expiry"), row.getLong("revision")))
            }
        }
    }.getOrDefault(emptyMap())
}

/** Compare each cookie against the state at dispatch. Parallel requests may rotate
 * different cookies; an earlier request must never overwrite a newer value for one. */
internal fun mergeIssuedRsiCredentials(
    requested: RsiSession, current: RsiSession, url: HttpUrl, cookies: List<Cookie>,
    now: Long = System.currentTimeMillis(),
): RsiSession? {
    if (!isRsiOrigin(url) || requested.generation != current.generation || requested.email != current.email) return null
    val issued = cookies.filter { it.domain == url.host && it.name in rsiCredentialNames }
        .associateBy { it.name }.filterValues { it.expiresAt > now && it.value.isNotBlank() }
    var next = current
    val token = issued["Rsi-Token"]
    if (token != null && token.path == "/" && requested.tokenRevision == current.tokenRevision &&
        requested.token == current.token && current.token != token.value) {
        next = next.copy(token = token.value, tokenRevision = current.tokenRevision + 1)
    }
    val device = issued["_rsi_device"]
    if (device != null && device.path == "/" && requested.deviceRevision == current.deviceRevision &&
        requested.device == current.device && current.device != device.value) {
        next = next.copy(device = device.value, deviceRevision = current.deviceRevision + 1)
    }
    val initial = requested.scopedSiteCookies()
    val stored = current.scopedSiteCookies()
    val changed = stored.toMutableMap()
    cookies.filter { it.name == "Rsi-Account-Auth" && it.domain == url.host }.associateBy { it.path }.forEach { (path, site) ->
        val previous = stored[path]
        if (initial[path] != previous) return@forEach
        val expired = site.expiresAt <= now
        if (!expired && site.value.isBlank()) return@forEach
        val value = if (expired) "" else site.value
        val expiry = if (expired) 0L else site.expiresAt
        if (previous?.value != value || previous.expiresAt != expiry) {
            // Keep a revision for deletions: a late concurrent request must not resurrect this path.
            changed[path] = RsiSiteCookie(value, expiry, (previous?.revision ?: 0) + 1)
        }
    }
    if (changed != stored) next = next.copy(siteCookies = changed, accountAuth = "", accountAuthPath = "/",
        accountAuthExpiresAt = Long.MAX_VALUE, authRevision = current.authRevision + 1)
    return next
}

internal fun authenticatedAccountRead(body: JSONObject, requested: RsiSession): Boolean {
    if ((body.optJSONArray("errors")?.length() ?: 0) != 0) return false
    val identity = body.optJSONObject("data")?.optJSONObject("account") ?: return false
    return identity.opt("isAnonymous") == false && listOf("email", "nickname", "username").any {
        identity.optString(it).equals(requested.email, ignoreCase = true)
    }
}

/** The candidate login is isolated from the stored session. Never forward
 * credentials to a different origin, an account action or a login redirect. */
internal fun localizedRsiHome(from: HttpUrl, location: String?): HttpUrl? {
    if (!isRsiOrigin(from) || from.encodedPath != "/") return null
    val next = from.resolve(location ?: return null) ?: return null
    if (!isRsiOrigin(next) || next.username.isNotEmpty() || next.password.isNotEmpty() ||
        next.query != null || next.fragment != null) return null
    return next.takeIf { rsiLocale.matches(it.encodedPath.trim('/')) }
}

/** The RSI site redirects /account/... to /en/account/... before returning its HTML. */
internal fun rsiPageRoute(url: HttpUrl): String? {
    if (!isRsiOrigin(url)) return null
    val segments = url.encodedPath.trim('/').split('/')
    val canonical = if (segments.size >= 2 && rsiLocale.matches(segments.first())) segments.drop(1) else segments
    return "/" + canonical.joinToString("/")
}
private val rsiLocale = Regex("[a-z]{2}(?:-[A-Za-z]{2})?")

internal fun authenticatedRsiPage(path: String, html: String): Boolean {
    if (path != "/account/pledges" && path != "/account/buy-back-pledges") return false
    val doc = Jsoup.parse(html)
    if (isRestrictedRsiPage(doc) || doc.selectFirst("#challenge-form, script[src*=/cdn-cgi/challenge-platform/]") != null) return false
    return if (path == "/account/pledges") doc.selectFirst(".list-items") != null
        else doc.selectFirst("article.pledge") != null
}

/** Only root cookies visible at the official site root may seed launcher recovery. */
internal fun checkoutLauncherPair(origin: HttpUrl, header: String?): List<Cookie> {
    if (!isRsiOrigin(origin) || origin.encodedPath != "/" || header.isNullOrBlank()) return emptyList()
    val values = mutableMapOf<String, String>()
    for (part in header.split(';')) {
        val name = part.substringBefore('=').trim()
        if (name != "Rsi-Token" && name != "_rsi_device") continue
        val value = part.substringAfter('=', "").trim()
        if (value.isEmpty() || (values.put(name, value)?.let { it != value } == true)) return emptyList()
    }
    if (values.size != 2) return emptyList()
    return values.mapNotNull { (k, v) -> Cookie.parse(origin, "$k=$v; Secure; Path=/") }
}

internal fun JSONObject.confirmsAnonymousAccount(): Boolean =
    (optJSONArray("errors")?.length() ?: 0) == 0 &&
        optJSONObject("data")?.optJSONObject("account")?.opt("isAnonymous") == true

internal class RsiGraphqlUnauthorized : IllegalStateException("RSI GraphQL 请求失败：401")

// Repeat only read-only account and catalogue queries after renewal.
internal suspend fun readRsiCatalogOrAccountWithRenewal(
    renew: suspend () -> Unit,
    read: suspend () -> JSONObject,
): JSONObject {
    val first = try {
        read()
    } catch (_: RsiGraphqlUnauthorized) {
        null
    }
    if (first != null && !first.confirmsAnonymousAccount()) return first
    renew()
    // A second HTTP 401 rejects this request. Only an explicit anonymous account
    // response is grounds for showing the account-wide sign-in notice.
    return read().also { if (it.confirmsAnonymousAccount()) throw RsiWebSessionExpired() }
}
