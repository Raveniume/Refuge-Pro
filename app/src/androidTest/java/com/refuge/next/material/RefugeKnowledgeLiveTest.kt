package com.refuge.next.material

import androidx.test.platform.app.InstrumentationRegistry
import com.refuge.next.data.*
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class RefugeKnowledgeLiveTest {
    @Test fun marketQuotesAndRentalCountersRevalidateAndReopen() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val market = MarketRepository(context)
        val packaged = market.prices()
        val cached = market.offers()
        val fresh = market.checkPrices(force = true)
        val shops = market.checkOffers(force = true)
        assertNotSame(packaged, fresh)
        assertNotSame(cached, shops)
        assertTrue(fresh.latest >= packaged.latest)
        assertTrue(fresh.trips(CargoSelection(capacity = 32)).isNotEmpty())
        val counts = shops.byId.values.flatten().groupingBy { it.type }.eachCount()
        assertEquals(setOf("buy", "rent", "item"), counts.keys)
        val rifle = market.retail.bySourceId.getValue(1597)
        val individual = market.checkOffers(force = true,vehicles = false,items = true,itemId = rifle.id)
        assertNotSame(shops, individual)
        assertTrue(individual[rifle.id].isNotEmpty())
        assertEquals(shops.byId - rifle.id, individual.byId - rifle.id)
        val reopened = MarketRepository(context)
        assertEquals(fresh.quotes, reopened.prices().quotes)
        assertEquals(individual.byId, reopened.offers().byId)
        assertSame(reopened.offers(), reopened.checkOffers(force = false))
        assertSame(reopened.prices(), reopened.checkPrices(force = false))
        evidenceFile("live-markets.txt").writeText(
            listOf(market.directory.version, fresh.latest, fresh.quotes.size, counts).joinToString("  ")
        )
    }

    @Test fun publicEquipmentPricesResolveByUuid() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val repository = WikiTerminalRepository(context, ProductionTranslationRepository(context))
        val samples = listOf(
            "f72ca643-b48c-4f6e-abb7-d5bc8eb261aa" to TerminalCategory.SHIP_COMPONENTS,
            "a7dd60d3-10bf-473d-9de5-747071885573" to TerminalCategory.SHIELDS,
        )
        // Check both live endpoints used on the item page. The Wiki 5.0 response
        // for these two UUIDs has an empty uex_prices.purchase array.
        val market = MarketRepository(context)
        val evidence = samples.map { (id, category) ->
            val response = repository.detail(TerminalItem(id, "", "", category, emptyList(), "", "", ""))
            assertEquals(id, response.id)
            assertEquals(market.retail.items.getValue(id).name, response.name)
            assertTrue(matchingKnowledgeVersions(market.directory.version, response.sourceVersion.orEmpty()))
            val before = market.offers()
            val prices = market.checkOffers(force = true, vehicles = false, items = true, itemId = id)
            assertNotSame(before, prices)
            val listing = prices[response.id].first {
                it.uuid == id && it.type == "item" && it.price > 0 && it.port.name.isNotBlank()
            }
            "${response.name}  ${listing.port.name}  ${listing.price} aUEC  ${response.sourceVersion}  Wiki rows ${response.shops.size}"
        }
        evidenceFile("live-component-shops.txt").writeText(evidence.joinToString("\n"))
    }

    @Test fun missionsResolveBilingualObjectives() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val knowledge = TerminalKnowledgeRepository(context)
        val missions = knowledge.missions()
        assertTrue(missions.missions.size > 100)
        val errand = missions.missions.first { it.optString("title") == "[DESTINATION] Errand" }
        assertEquals("[DESTINATION] Errand", missions.text(errand, "title", false))
        assertTrue(missions.text(errand, "title", true).let { "[DESTINATION]" in it && it != errand.optString("title") })
        assertEquals(missions.version, TerminalKnowledgeRepository(context).cachedMissionCatalog()?.version)
        evidenceFile("live-missions.txt").writeText("${missions.version}  ${missions.missions.size}")
    }

    @Test fun blueprintVersionAndMaterialsAreLive() = runBlocking {
        val knowledge = TerminalKnowledgeRepository(InstrumentationRegistry.getInstrumentation().targetContext)
        val blueprints = knowledge.blueprints("", "FPSWeapons", 1, false, refresh = true)
        assertTrue(blueprints.total > 0)
        assertTrue("SCM website config must supply a real version", blueprints.version.isNotBlank())
        val detail = knowledge.blueprint(blueprints.rows.first().getLong("id"), refresh = true)
        assertTrue(detail.objects("slots").isNotEmpty())
        evidenceFile("live-blueprints.txt").writeText("${blueprints.version}  ${blueprints.total}")
    }

    @Test fun erkulManifestAndShipPerformanceAreLive() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val erkul = ErkulLoadoutRepository.shared(context)
        val catalog = erkul.catalog("LIVE", refresh = true)
        assertFalse("Erkul manifest must have been checked online", catalog.offline)
        assertTrue(catalog.ships.size > 100)
        assertEquals(catalog.version, ErkulLoadoutRepository(context).restoreCatalog("LIVE")?.version)
        val vessel = erkul.ship(catalog, catalog.ships.first { it.optString("className") == "aegs_avenger_stalker" })
        val publishedBurst = vessel.obj("precomputed").obj("dps").getDouble("burst")
        val slots = resolveErkulSlots(vessel, catalog, org.json.JSONObject())
        assertEquals(publishedBurst, calculateErkulMetrics(vessel, slots, org.json.JSONObject()).burst, 0.5)
        evidenceFile("live-erkul.txt").writeText("${catalog.version}  ${catalog.ships.size}  Avenger Stalker DPS $publishedBurst")
    }
}
