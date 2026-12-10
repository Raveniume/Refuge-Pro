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
    }
}
