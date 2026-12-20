package com.refuge.next.data

import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.UUID

/** Export only dates the user entered. No order, login or calendar permissions. */
internal fun saleCalendar(
    title: String, startMillis: Long, count: Int, intervalHours: Int, now: Instant = Instant.now()
): String {
    val start = Instant.ofEpochMilli(startMillis)
    require(start > now && count in 1..8 && intervalHours in 1..24) { "请检查开售时间" }
    val label = title.trim()
    require(label.length in 1..60 && title.none(Char::isISOControl)) { "请输入舰船名称" }
    val escaped = label.replace("\\", "\\\\").replace(",", "\\,").replace(";", "\\;")
    val stamp = DateTimeFormatter.ofPattern("yyyyMMdd'T'HHmmss'Z'", Locale.ROOT).withZone(ZoneOffset.UTC)
    return buildString {
        // Fold at 75 octets without splitting UTF-8 sequences.
        fun line(value: String) {
            var used = 0
            value.codePoints().forEachOrdered { point ->
                val bytes = when {
                    point < 128 -> 1
                    point < 2048 -> 2
                    point < 65536 -> 3
                    else -> 4
                }
                if (used + bytes > 75) { append("\r\n "); used = 1 }
                appendCodePoint(point)
                used += bytes
            }
            append("\r\n")
        }
        line("BEGIN:VCALENDAR")
        line("VERSION:2.0")
        line("PRODID:-//Refuge Pro//RSI Sale//EN")
        repeat(count) { i ->
            val sale = start.plusSeconds(i * intervalHours * 3600L)
            val event = if (count == 1) escaped else "$escaped  (${i + 1}/$count)"
            line("BEGIN:VEVENT")
            line("UID:${UUID.nameUUIDFromBytes(("$event/$sale").toByteArray())}@refuge.local")
            line("DTSTAMP:${stamp.format(now)}")
            line("DTSTART:${stamp.format(sale)}")
            line("DTEND:${stamp.format(sale.plusSeconds(900))}")
            line("SUMMARY:$event")
            line("URL:https://robertsspaceindustries.com/en/pledge/ships")
            line("BEGIN:VALARM")
            line("ACTION:DISPLAY")
            line("TRIGGER:-PT5M")
            line("DESCRIPTION:$event")
            line("END:VALARM")
            line("END:VEVENT")
        }
        line("END:VCALENDAR")
    }
}
