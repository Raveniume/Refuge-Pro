package com.refuge.next.data

import java.io.IOException
import java.time.Instant
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class RsiGiftRepositoryTest {
    @Test fun promotionsRequireCodeAndCampaignAndSkipDisabledRows() {
        val rewards = promotionOffers("""[
            {"code":"A","promo":"101","chinese_title":"Test","enabled":true},
            {"code":"A","promo":"101","chinese_title":"Test","enabled":true},
            {"code":"B","promo":"102","chinese_title":"Other","enabled":false},
            {"promo":"101","chinese_title":"Partial"}]""")
        val only = rewards.single()
        assertEquals("A", only.payload().getString("code"))
        assertEquals("101", only.payload().getString("id"))
        assertEquals("Expired", promotionAcknowledgement(JSONObject(
            """{"promotionalCode":{"validate":{"isValid":false,"error":"Expired"}}}"""))["message"])
        assertEquals(true, promotionAcknowledgement(JSONObject(
            """{"promotionalCode":{"validate":{"isValid":true}}}"""))["claimed"])
        assertTrue(runCatching { promotionAcknowledgement(JSONObject()) }.isFailure)
    }

    @Test fun widgetStatusOnlyOffersPublishedSlugsAndUsesOfficialOrigin() {
        val widget = CalendarWidget.parse("""<rsi-store-component name="RewardsWidget"
            data-rewards='json://{"rewardsToken":"test","items":[{"slug":"a"},{"slug":"b"}]}'></rsi-store-component>""")
        val body = JSONObject("""{"rewardBundle":{"getRewards":[
            {"redeemed":true,"reward":{"slug":"a","name":"Already","publishStart":"2025-12-01T00:00:00Z","publishEnd":"2025-12-31T00:00:00Z"}},
            {"redeemed":false,"reward":{"slug":"b","name":"Upcoming","publishStart":"2025-12-20T00:00:00Z","publishEnd":"2025-12-31T00:00:00Z"}},
            {"redeemed":false,"reward":{"slug":"c","name":"Unknown","publishStart":"2025-12-01T00:00:00Z","publishEnd":"2025-12-31T00:00:00Z"}}
        ]}}""")
        assertTrue(widget.available(body, Instant.parse("2025-12-10T00:00:00Z")).single().claimed)
        assertEquals(2, widget.available(body, Instant.parse("2025-12-20T00:00:00Z")).size)
        assertTrue(widget.available(body, Instant.parse("2025-12-31T00:00:00Z")).isEmpty())
        for (url in listOf("http://robertsspaceindustries.com/alexandria/html/a", "https://other.invalid/alexandria/html/a",
            "https://robertsspaceindustries.com/account/pledges", "https://a@robertsspaceindustries.com/alexandria/html/a"))
            assertTrue(runCatching { officialEventPage(url, true) }.isFailure)
    }

    @Test fun officialSuccessWinsOverAStaleStatus() = runBlocking {
        val body = JSONObject("""{"rewardBundle":{"redeemReward":{"success":true,"code":"OK"}}}""")
        assertTrue(confirmCalendarClaim(send = { body }, read = { error("Receipt already confirms claim") }))
    }

    @Test fun missingOrNegativeReceiptDoesNotCountAsSuccess() = runBlocking {
        val body = JSONObject("""{"rewardBundle":{"redeemReward":{"success":false}}}""")
        var sends = 0
        assertFalse(confirmCalendarClaim(send = { sends++; body }, read = { false }))
        assertEquals(1, sends)
        assertTrue(confirmCalendarClaim(send = { JSONObject() }, read = { true }))
    }

    @Test fun calendarNamesUnopenedGiftsByOfficialPosition() {
        val calendar = CalendarWidget("token", listOf("old", "new"), "https://robertsspaceindustries.com/en/comm-link/transmission/21461-Luminalia-2956")
        val data = JSONObject("""{"rewardBundle":{"getRewards":[{"redeemed":false,"reward":{"slug":"new","name":null,
            "publishStart":"2026-12-10T00:00:00Z","publishEnd":"2027-01-11T00:00:00Z"}}]}}""")
        assertEquals("Luminalia 2956 Day 2", calendar.available(data, Instant.parse("2026-12-22T00:00:00Z")).single().label)
    }

    @Test fun lostClaimAcknowledgementOnlyRetriesRead() = runBlocking {
        var sends = 0
        var reads = 0
        assertTrue(confirmCalendarClaim(send = { sends++; throw IOException() }, read = { ++reads == 2 }))
        assertEquals(1, sends)
        assertEquals(2, reads)
    }
}
