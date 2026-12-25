package com.refuge.next.data

import java.time.Instant
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import org.jsoup.Jsoup

// RefugeNext 85a0812, network/graphql/{promote,luminalia}.dart.
// validate can grant the reward. Never send it while browsing available rewards.
private const val VALIDATE = """
query PromotionCodeQuery(${'$'}code: String!, ${'$'}id: ID!) {
  promotionalCode { validate(query: {code: ${'$'}code, id: ${'$'}id}) { isValid error } }
}"""
private const val STATUS = """
query LuminaliaCalendar(${'$'}query: GetRewardsInput!) {
  account { isAnonymous ... on RsiAuthenticatedAccount { email nickname username } }
  rewardBundle { getRewards(query: ${'$'}query) { redeemed reward { slug name publishStart publishEnd } } }
}"""
private const val CLAIM = """
mutation LuminaliaGift(${'$'}token: String!, ${'$'}rewardSlug: String!) {
  rewardBundle { redeemReward(token: ${'$'}token, rewardSlug: ${'$'}rewardSlug) { success code } }
}"""

internal class Reward(
    val label: String, val item: String, val secret: String, val calendar: Boolean = false,
    val claimed: Boolean = false, val end: Instant? = null,
) {
    fun payload(): JSONObject = if (calendar) JSONObject().put("token", secret).put("rewardSlug", item)
        else JSONObject().put("code", secret).put("id", item)
}

internal fun promotionOffers(body: String): List<Reward> {
    val rows = JSONArray(body)
    return (0 until rows.length()).mapNotNull { i ->
        val row = rows.optJSONObject(i) ?: return@mapNotNull null
        if (!row.optBoolean("enabled", true)) return@mapNotNull null
        val promo = (row.opt("promo") as? String)?.trim().orEmpty()
        val code = (row.opt("code") as? String)?.trim().orEmpty()
        val title = (row.opt("chinese_title") as? String)?.trim().orEmpty()
        if (promo.isEmpty() || code.isEmpty() || title.isEmpty()) return@mapNotNull null
        Reward(title, promo, code)
    }.distinctBy { it.item to it.secret }
}

internal fun officialEventPage(url: String, content: Boolean = false): String {
    val uri = url.toHttpUrl()
    require(isRsiOrigin(uri) && uri.username.isEmpty() && uri.password.isEmpty() && uri.fragment == null)
    if (content) require(uri.encodedPath.startsWith("/alexandria/html/"))
    return uri.toString()
}

internal class CalendarWidget(val token: String, val slugs: List<String>, val page: String? = null) {
    private val season = page?.let { Regex("(?i)luminalia-(\\d{4})").find(it)?.groupValues?.get(1) }

    fun available(data: JSONObject, now: Instant): List<Reward> {
        val statuses = data.getJSONObject("rewardBundle").getJSONArray("getRewards")
        val bySlug = (0 until statuses.length()).map { statuses.getJSONObject(it) }
            .associateBy { it.getJSONObject("reward").getString("slug") }
        return slugs.mapIndexedNotNull { index, slug ->
            val entry = bySlug[slug] ?: return@mapIndexedNotNull null
            val reward = entry.getJSONObject("reward")
            val until = Instant.parse(reward.getString("publishEnd"))
            if (now < Instant.parse(reward.getString("publishStart")) || now >= until) return@mapIndexedNotNull null
            val label = (reward.opt("name") as? String)?.trim().orEmpty().ifEmpty {
                "Luminalia${season?.let { " $it" }.orEmpty()} Day ${index + 1}"
            }
            Reward(label, slug, token, true, entry.getBoolean("redeemed"), until)
        }
    }

    companion object {
        fun parse(html: String, page: String? = null): CalendarWidget {
            val raw = Jsoup.parseBodyFragment(html).selectFirst("rsi-store-component[name=RewardsWidget]")
                ?.attr("data-rewards").orEmpty()
            require(raw.startsWith("json://"))
            val data = JSONObject(raw.removePrefix("json://"))
            val token = data.getString("rewardsToken")
            val slugs = data.objects("items").map { it.getString("slug") }
            require(token.isNotBlank() && slugs.isNotEmpty() && slugs.none { it.isBlank() } && slugs.distinct() == slugs)
            return CalendarWidget(token, slugs, page?.let { officialEventPage(it) })
        }
    }
}

internal fun promotionAcknowledgement(data: JSONObject): Map<String, Any> {
    val result = data.getJSONObject("promotionalCode").getJSONObject("validate")
    val valid = result.getBoolean("isValid")
    return mapOf("claimed" to valid, "message" to if (valid) "兑换码已通过验证" else
        (result.opt("error") as? String)?.trim()?.takeIf(String::isNotEmpty) ?: "兑换码不可用")
}

// A successful redemption is authoritative even while the calendar replica is stale.
// Recover a lost or negative response with status reads only, never a second mutation.
internal suspend fun confirmCalendarClaim(send: suspend () -> JSONObject, read: suspend () -> Boolean): Boolean {
    val receipt = try {
        send().optJSONObject("rewardBundle")?.optJSONObject("redeemReward")
    } catch (_: java.io.IOException) {
        null
    } catch (_: org.json.JSONException) {
        null
    }
    if (receipt?.optBoolean("success") == true) return true
    repeat(3) { poll ->
        if (poll > 0) delay(600L * poll)
        try { if (read()) return true } catch (failure: java.io.IOException) { if (poll == 2) throw failure }
    }
    return false
}

internal class RsiGiftRepository(private val auth: RsiAuthDataSource) {
    // Public directory clients have no RSI cookies, headers or redirect handling.
    private val public = OkHttpClient.Builder().recordNetwork().followRedirects(false).followSslRedirects(false)
        .callTimeout(10, TimeUnit.SECONDS).build()
    private val lock = Mutex()
    private var generation = -1L
    private var widget: CalendarWidget? = null
    // A pull-to-refresh can hit a lagging replica immediately after a successful claim.
    private val receipts = mutableSetOf<String>()
    private var selection: Map<String, Reward> = emptyMap()

    private fun fetch(url: String): String =
        public.newCall(Request.Builder().url(url).build()).execute().use {
            check(it.isSuccessful)
            checkNotNull(it.body).string()
        }

    private fun calendarPage(now: Instant): String? {
        // This season's official publication is independent of the community
        // directory. After the event window, discover subsequent seasons there.
        if (now >= Instant.parse("2026-12-10T16:00:00Z") && now < Instant.parse("2027-01-11T20:00:00Z"))
            return "https://robertsspaceindustries.com/en/comm-link/transmission/21461-Luminalia-2956"
        val config = JSONObject(fetch("https://image.biaoju.site/starcitizen/events/luminalia.json"))
        if (!config.getBoolean("enabled") || now < Instant.parse(config.getString("startTime")) ||
            now >= Instant.parse(config.getString("endTime"))) return null
        return officialEventPage(config.getString("url"))
    }

    private fun calendar(address: String): CalendarWidget {
        val page = Jsoup.parse(fetch(officialEventPage(address)))
        val props = page.selectFirst("[data-platform-client-props]")?.attr("data-platform-client-props").orEmpty()
        val content = JSONObject(props).getJSONObject("routerParams").getJSONObject("props")
            .getJSONObject("content").getString("htmlUrl")
        return CalendarWidget.parse(fetch(officialEventPage(content, true)), address)
    }

    private fun variables(calendar: CalendarWidget) =
        JSONObject().put("query", JSONObject().put("slugs", JSONArray(calendar.slugs)))

    private suspend fun status(calendar: CalendarWidget, owner: Long) =
        calendar.available(auth.giftStatus(STATUS, variables(calendar), owner), Instant.now())

    private suspend fun <T> optional(request: suspend () -> T): T? = try {
        request()
    } catch (cancel: CancellationException) { throw cancel }
      catch (expired: RsiWebSessionExpired) { throw expired }
      catch (_: Exception) { null }

    suspend fun load(): Map<String, Any> = lock.withLock {
        val active = auth.session() ?: error("请先登录 RSI")
        val (promotions, page) = coroutineScope {
            val codes = async { optional { promotionOffers(fetch("https://biaoju.site:6188/promotion/all")) } }
            val events = async { optional { calendarPage(Instant.now()) } }
            codes.await() to events.await()
        }
        val calendar = page?.let { optional { calendar(it) } }
        var anonymous = false
        val gifts = calendar?.let {
            try {
                optional { status(it, active.generation) }
            } catch (_: RsiWebSessionExpired) {
                anonymous = true
                optional { it.available(auth.publicGiftStatus(STATUS, variables(it)), Instant.now()) }
            }
        }
        check(auth.session()?.generation == active.generation) { "账户已切换" }
        if (generation != active.generation || widget?.page != calendar?.page || anonymous) receipts.clear()
        generation = active.generation
        widget = calendar
        val offers = (gifts.orEmpty() + promotions.orEmpty()).associateBy { UUID.randomUUID().toString() }
        selection = if (anonymous) emptyMap() else offers
        mapOf("needsLogin" to anonymous, "calendarUrl" to page.orEmpty(), "items" to offers.map { (id, reward) ->
            mapOf("id" to id, "title" to reward.label, "calendar" to reward.calendar,
                "claimed" to (reward.claimed || reward.calendar && reward.item in receipts))
        }, "incomplete" to (promotions == null || (page != null && gifts == null)))
    }

    suspend fun claim(id: String): Map<String, Any> = lock.withLock {
        check(auth.session()?.generation == generation) { "账户已切换" }
        val reward = checkNotNull(selection[id]) { "请刷新礼物列表" }
        check(!reward.claimed && (reward.end == null || Instant.now() < reward.end)) { "礼物已领取或已过期" }
        // A confirmation is consumed exactly once, even if its result is lost.
        selection = selection - id
        if (!reward.calendar) {
            promotionAcknowledgement(auth.submitGift(VALIDATE, reward.payload(), generation))
        } else {
            val calendar = checkNotNull(widget)
            suspend fun received() = checkNotNull(status(calendar, generation).find { it.item == reward.item }) {
                "请刷新礼物列表"
            }.claimed
            val claimed = reward.item in receipts || received() || confirmCalendarClaim(
                send = { auth.submitGift(CLAIM, reward.payload(), generation, calendar.page) },
                read = { received() },
            )
            if (claimed) receipts.add(reward.item)
            mapOf("claimed" to claimed, "message" to if (claimed) "已领取" else "未领取")
        }
    }
}
