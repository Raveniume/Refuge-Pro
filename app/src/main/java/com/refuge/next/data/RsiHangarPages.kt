package com.refuge.next.data

import org.jsoup.Jsoup
import org.jsoup.nodes.Element

internal class RsiHangarRestricted : IllegalStateException("RSI 暂未允许读取机库")
internal class RsiWebGrantRejected : IllegalStateException("RSI 未接受会话续期")

internal class RsiWebSessionExpired : IllegalStateException("RSI 登录已失效")

internal suspend fun <T> readHangarIndex(
    read: suspend () -> T,
    renew: suspend () -> Unit,
    isAnonymous: suspend () -> Boolean,
): T {
    try {
        return read()
    } catch (_: RsiHangarRestricted) {
        renew()
    }
    try {
        return read()
    } catch (restricted: RsiHangarRestricted) {
        if (isAnonymous()) throw RsiWebSessionExpired()
        throw restricted
    }
}

internal fun hangarPageCount(html: String): Int {
    val doc = Jsoup.parse(html)
    if (isRestrictedRsiPage(doc)) throw RsiHangarRestricted()
    check(doc.selectFirst(".list-items") != null) { "RSI 未返回机库分页，请检查登录状态" }
    val last = doc.selectFirst(".raquo.btn") ?: return 1
    val count = Regex("""[?&]page=(\d+)""").find(last.attr("href"))?.groupValues?.get(1)?.toIntOrNull()
    check(count != null && count > 0) { "RSI 机库分页信息无效" }
    return count
}

internal fun hangarPageRows(html: String): List<Element> {
    val container = Jsoup.parse(html).selectFirst(".list-items")
        ?: error("RSI 未返回机库清单，请检查登录状态")
    val rows = container.select(".row")
    check(container.select(".js-pledge-name").size == rows.size) { "RSI 机库条目结构已变更" }
    return rows
}

internal fun isRestrictedRsiPage(doc: org.jsoup.nodes.Document): Boolean =
    doc.title().startsWith("Access denied", ignoreCase = true) ||
        doc.select("h1,h2").any { it.text().trim().equals("Restricted Area", ignoreCase = true) }
