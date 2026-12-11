package com.refuge.next.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TerminalWikiParserTest {
    @Test fun purchaseLocationsRoundTripWithReportedBuildAndLatestQuote() {
        val item = TerminalItem("id", "M5A Cannon", "Behring", TerminalCategory.SHIP_COMPONENTS, emptyList(), "—", "—", "")
        fun listing(price: Int, date: String, build: String) = mapOf("terminal_name" to "CRU-L5", "price_buy" to price,
            "starmap_location" to mapOf("name" to "Beautiful Glen"), "date_updated" to date, "game_version" to build)
        val build = "4.10.3-LIVE.13165946"
        val source = mapOf("uex_prices" to mapOf("purchase" to listOf(listing(1, "2026-11-20", build),
            listing(75145, "2026-11-30", build), listing(42, "2026-12-01", "4.11-PTU"), listing(0, "2026-12-02", build))))
        val enriched = TerminalWikiParser.enrich(item, source)
        assertEquals(listOf(ComponentShop("CRU-L5", "Beautiful Glen", 75145.0, build, "2026-11-30")), enriched.shops)
        assertEquals(enriched.shops, TerminalWikiParser.enrich(item, TerminalWikiParser.snapshot(enriched)).shops)
    }

    @Test fun shieldArtworkUsesGameIdentityInExistingSnapshots() {
        val id = "a7dd60d3-10bf-473d-9de5-747071885573"
        val item = TerminalItem(id, "Citadel", "Basilisk", TerminalCategory.SHIELDS, emptyList(), "—", "—", "",
            imageUrl = "https://media.starcitizen.tools/a/a0/Citadel_armor_set.jpg")
        val corrected = item.withComponentArtwork()
        assertEquals("https://cstone.space/uifimages/$id.png", corrected.imageUrl)
        assertEquals(listOf(corrected.imageUrl), corrected.imageUrls)
    }

    @Test
    fun imageParserUsesAllSourceVariantsAndRejectsJsonNull() {
        val images = TerminalWikiParser.imageUrls(
            mapOf(
                "images" to listOf(
                    mapOf("thumbnail_url" to "null", "original_url" to "//cdn.example.test/ship.jpg"),
                    mapOf("thumbnail_url" to "https://img.example.test/ship.webp"),
                ),
            ),
        )

        assertEquals("https://cdn.example.test/ship.jpg", images.first())
        assertTrue(images.contains("https://img.example.test/ship.webp"))
        assertNull(normalizeImageUrl("null"))
    }

    @Test
    fun parserKeepsEnglishNameAndBuildsStableNestedPortIds() {
        val item = TerminalWikiParser.enrich(
            TerminalItem("ship", "Avenger Stalker", "Aegis", TerminalCategory.VEHICLES, emptyList(), "—", "—", ""),
            mapOf(
                "version" to "4.10.0",
                "mass" to 48_986,
                "mass_total" to 55_317,
                "images" to listOf(mapOf("original_url" to "https://img.example.test/ship.jpg")),
                "ports" to listOf(
                    mapOf(
                        "name" to "turret_left", "editable" to true,
                        "compatible_types" to listOf(mapOf("type" to "Turret", "sub_types" to listOf("GunTurret"))),
                        "ports" to listOf(mapOf("name" to "gun", "editable" to true, "type" to "WeaponGun")),
                    ),
                ),
            ),
            fullPorts = true,
        )

        assertEquals("Avenger Stalker", item.name)
        assertEquals(55_317.0, item.performance?.massTotalKg!!, 0.01)
        assertEquals(listOf("0:turret_left", "0:turret_left/0:gun"), item.ports.map { it.id })
        assertEquals("https://img.example.test/ship.jpg", item.imageUrl)
    }

    @Test
    fun wikiTitleMatchingAllowsPunctuationButRejectsUnrelatedSearchResults() {
        assertEquals(1.0, wikiTitleSimilarity("A03 Canuto Sniper Rifle", "A03 \"Canuto\" Sniper Rifle"), 0.0)
        assertTrue(wikiTitleSimilarity("A03 Canuto Sniper Rifle", "A03 Canuto Sniper Rifle Weapon") >= .72)
        assertTrue(wikiTitleSimilarity("A03 Canuto Sniper Rifle", "Pioneer Mining Laser") < .72)
    }
}
