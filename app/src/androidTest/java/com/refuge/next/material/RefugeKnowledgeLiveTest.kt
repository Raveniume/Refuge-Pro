package com.refuge.next.material

import androidx.test.platform.app.InstrumentationRegistry
import com.refuge.next.data.*
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class RefugeKnowledgeLiveTest {
    @Test fun publicCataloguesLoadAndResolveRealDetails() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val knowledge = TerminalKnowledgeRepository(context)
        val missions = knowledge.missions()
        assertTrue(missions.missions.size > 100)
        val errand = missions.missions.first { it.optString("title") == "[DESTINATION] Errand" }
        assertEquals("[DESTINATION] Errand", missions.text(errand, "title", false))
        assertTrue(missions.text(errand, "title", true).let { "[DESTINATION]" in it && it != errand.optString("title") })
        assertEquals(missions.version, TerminalKnowledgeRepository(context).cachedMissionCatalog()?.version)
        val blueprints = knowledge.blueprints("", "FPSWeapons", 1, false, refresh = true)
        assertTrue(blueprints.total > 0)
        assertTrue("SCM website config must supply a real version", blueprints.version.isNotBlank())
        val detail = knowledge.blueprint(blueprints.rows.first().getLong("id"), refresh = true)
        assertTrue(detail.objects("slots").isNotEmpty())
        val erkul = ErkulLoadoutRepository.shared(context)
        val catalog = erkul.catalog("LIVE", refresh = true)
        assertFalse("Erkul manifest must have been checked online", catalog.offline)
        assertTrue(catalog.ships.size > 100)
        assertEquals(catalog.version, ErkulLoadoutRepository(context).restoreCatalog("LIVE")?.version)
        val vessel = erkul.ship(catalog, catalog.ships.first { it.optString("className") == "aegs_avenger_stalker" })
        val publishedBurst = vessel.obj("precomputed").obj("dps").getDouble("burst")
        val slots = resolveErkulSlots(vessel, catalog, org.json.JSONObject())
        assertEquals(publishedBurst, calculateErkulMetrics(vessel, slots, org.json.JSONObject()).burst, 0.5)
        evidenceFile("live-catalogues.txt").writeText("Missions ${missions.version}: ${missions.missions.size}\nBlueprints FPSWeapons: ${blueprints.total}\nErkul ${catalog.version}: ${catalog.ships.size}\nAvenger Stalker burst: $publishedBurst\n")
    }
}
