package com.refuge.next.data

import com.refuge.next.flutter.erkulPurchaseSections
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class ErkulEquipmentMergeTest {
    private fun component(id: String, cls: String) = JSONObject()
        .put("ref", id).put("className", cls).put("type", "Shield")
        .put("name", "Bulwark")

    @Test fun equalNamesRemainDistinctWhileKnownIdsAndClassNamesCollapse() {
        val first = component("ref-a", "shield_a")
        val second = component("ref-b", "shield_b")
        val cat = ErkulCatalog("LIVE", "v1", JSONObject(), emptyList(),
            mapOf("shield_a" to first, "shield_b" to second), emptyMap())
        val wiki = TerminalItem("ref-a", "Bulwark", "Basilisk", TerminalCategory.SHIELDS,
            emptyList(), "", "", "", className = "SHIELD_A")
        assertEquals(listOf("ref-b"), additionalErkulEquipment(listOf(wiki), cat).map { it.id })
        assertSame(first, cat.part("ref-a", "shield_a"))
        assertNull(cat.part("ref-a", "shield_b"))
    }

    @Test fun shopPricesRequireMatchingRefAndCatalogVersion() {
        val prices = JSONObject("""{"schemaVersion":2,"generatedAt":"2026-12-11T01:00:00Z","catalog":{"LIVE":"v1"},
            "terminals":{"1":{"name":"Outfitters","planet":"Hurston","system":"Stanton","station":null}},
            "items":{"ref-a":[{"terminal":1,"buy":198000}],"ref-b":[{"terminal":1,"rent":100}]}}""")
        val matched = erkulPurchaseSections(prices,"ref-a","LIVE","v1").single().toString()
        assertTrue("198,000 aUEC" in matched && "Stanton  Hurston  Outfitters" in matched)
        assertTrue(erkulPurchaseSections(prices, "ref-b", "LIVE", "v1").isEmpty())
        assertTrue(erkulPurchaseSections(prices, "ref-a", "PTU", "v1").isEmpty())
        assertTrue(erkulPurchaseSections(prices, "ref-a", "LIVE", "v2").isEmpty())
        assertTrue(erkulPurchaseSections(prices, "ref-a", "LIVE", null).isEmpty())
    }

    @Test fun pricesKeepEachSourcesBuildAndDateAndOnlyCollapseIdenticalOutletQuotes() {
        val prices = JSONObject("""{"catalog":{"LIVE":"4.10.3-live.13220821"},"generatedAt":"2026-12-10T01:00Z",
            "terminals":{"1":{"system":"Nyx","station":"Levski","name":"Teach's Item Shop"}},
            "items":{"ref":[{"buy":63000,"terminal":1}]}}""")
        val version = "4.10.3-LIVE.13165946"
        val rows = listOf(
            ComponentShop("Teach's Item Shop - Levski", "Levski", 63000.0, version, "2026-12-07"),
            ComponentShop("Other Shop", "Levski", 62000.0, version, "2026-12-08"),
            ComponentShop("Teach's Item Shop", "Orison", 63000.0, version, "2026-12-07"),
            ComponentShop("Teach's Item Shop", "Levski", 64000.0, version, "2026-12-06"),
        )
        val sections = com.refuge.next.flutter.equipmentPurchaseSections(prices, "ref", "LIVE", "4.10.3-live.13220821", rows)
        val combined = sections.single { " / " in it["title"].toString() }
        assertTrue(listOf("13220821", "13165946", "2026-12-10", "2026-12-07").all { it in combined["title"].toString() })
        assertEquals(4, sections.sumOf { (it["rows"] as List<*>).size })
    }

    @Test fun documentedLiveBuildsCanSupplySeparateReferenceStatsForExactlyTheSameEquipment() {
        val firstId = "ecc8d200-548c-4de0-a60e-d1e316515170"
        val otherId = "4a4a2a9c-040f-4f36-befe-7101b230fa53"
        val cls = "SHLD_ASAS_S01_Shimmer_SCItem"
        val part = component(firstId, cls)
        val build = "4.10.3-LIVE.13165946"
        val cat = ErkulCatalog("LIVE", build, JSONObject(), emptyList(), mapOf(cls.lowercase() to part), emptyMap())
        val wiki = TerminalItem(firstId, "Shimmer", "ASAS", TerminalCategory.SHIELDS,
            emptyList(), "", "", "", className = cls, sourceVersion = build)
        assertSame(part, cat.referenceEquipment(wiki))
        assertSame(part, cat.copy(version = "4.10.3-live.13220821").referenceEquipment(wiki))
        assertNull(cat.referenceEquipment(wiki.copy(sourceVersion = "4.10.3-PTU.13220821")))
        assertNull(cat.referenceEquipment(wiki.copy(sourceVersion = "4.10.3")))
        assertNull(cat.referenceEquipment(wiki.copy(sourceVersion = null)))
        assertNull(cat.referenceEquipment(wiki.copy(className = "another_shield")))
        assertNull(cat.referenceEquipment(wiki.copy(category = TerminalCategory.PERSONAL)))
        assertNull(cat.copy(branch = "PTU").referenceEquipment(wiki))
        assertNull(cat.referenceEquipment(wiki.copy(id = otherId)))
        assertEquals(listOf(firstId), additionalErkulEquipment(listOf(wiki.copy(id = otherId)), cat).map { it.id })
        val duplicate = component(firstId, "another_shield")
        val ambiguous = cat.copy(components = cat.components + ("another_shield" to duplicate))
        assertNull(ambiguous.referenceEquipment(wiki))
    }
}
