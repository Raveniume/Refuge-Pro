package com.refuge.next.data

import java.io.File
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class FieldGuideTest {
    private val folder = File("src/main/assets/data")

    private fun asset(name: String) = JSONObject(File(folder, "field/$name.json").readText())

    private val market by lazy { MarketDirectory(asset("market")) }

    @Test
    fun boxPlansMaximizeLoadThenMinimizeHandling() {
        // Independent brute-force coin-change oracle. In particular 48 is
        // pair of 24s and not the remainder from a 32 SCU first choice.
        for (sizes in
            listOf(
                listOf(24, 32),
                listOf(4, 8, 16),
                listOf(1, 2, 4, 8, 16, 24, 32),
                listOf(2, 5, 7),
                listOf(16, 24, 32),
            )) {
            val solver = BoxPlan(sizes)
            val dp = IntArray(5082) { 5082 }
            dp[0] = 0
            var best = 0
            for (amount in dp.indices) {
                for (box in sizes) if (amount >= box)
                    dp[amount] = minOf(dp[amount], 1 + dp[amount - box])
                if (dp[amount] < 5082) best = amount
                val result = solver.fill(amount)
                assertTrue(result.keys.all { it in sizes })
                assertEquals(best, result.entries.sumOf { it.key * it.value })
                assertEquals(dp[best], result.values.sum())
            }
        }
        assertTrue(BoxPlan(emptyList()).fill(100).isEmpty())
        assertEquals(mapOf(32 to 3125), BoxPlan(listOf(24, 32)).fill(100000))
    }

    @Test
    fun chargeOnlyForBoxesThatFitBothPortsAndCanBeSold() {
        val seed = market.ports.values.first()
        val a = seed.copy(id = 1, box = 24, system = "Stanton")
        val b = seed.copy(id = 2, box = 16, system = "Pyro")
        val goods = market.goods.values.first().copy(restricted = false)
        val seller = MarketQuote(goods, a, 505, 0, 21, 0, 120, listOf(8, 16, 24, 32))
        val buyer = MarketQuote(goods, b, 0, 793, 0, 20, 133, listOf(8, 16, 24, 32))
        fun trip(params: CargoSelection, x: MarketQuote = seller, y: MarketQuote = buyer) =
            PriceBook(listOf(x, y)).trips(params)
        val large = CargoSelection(32)
        val run = trip(large).single()
        assertEquals(16, run.quantity)
        assertEquals(8080L, run.outlay)
        assertEquals(4608L, run.profit)
        assertEquals(120L, run.oldest)
        assertTrue(trip(CargoSelection(7)).isEmpty())
        assertEquals(8, trip(large.copy(budget = 4040)).single().quantity)
        assertTrue(trip(large.copy(budget = 4039)).isEmpty())
        assertTrue(trip(large.copy(minimumDate = 121)).isEmpty())
        assertTrue(trip(large.copy(local = true)).isEmpty())
        assertTrue(trip(large.copy(maxBox = 4)).isEmpty())
        assertTrue(trip(large.copy(start = 2)).isEmpty())
        assertTrue(trip(large, y = buyer.copy(room = 0)).isEmpty())
        assertTrue(trip(large, y = buyer.copy(sell = seller.buy)).isEmpty())
        assertTrue(trip(large, y = buyer.copy(port = a)).isEmpty())
        assertTrue(trip(large, x = seller.copy(cargo = goods.copy(restricted = true))).isEmpty())
        assertEquals(
            1,
            trip(large.copy(legal = false), x = seller.copy(cargo = goods.copy(restricted = true)))
                .size,
        )
    }

    @Test
    fun excludeFullUnreportedAndOtherBuilds() {
        val row = asset("prices").getJSONArray("data").getJSONObject(0)
        row.put("scu_sell_stock", 61)
            .put("scu_sell", 90)
            .put("status_sell", 3)
            .put("price_sell", 31.04)
        val quote = MarketQuote.parse(row, market)!!
        assertEquals(29, quote.room)
        assertEquals(3104L, quote.sell)
        assertEquals(0, MarketQuote.parse(row.put("status_sell", 7), market)!!.room)
        assertEquals(0, MarketQuote.parse(row.put("status_sell", 0), market)!!.room)
        assertEquals(
            0,
            MarketQuote.parse(row.put("status_sell", 2).put("scu_sell_stock", 100), market)!!.room,
        )
        assertNull(MarketQuote.parse(row.put("date_modified", market.start - 1), market))
    }

    @Test
    fun validateCurrentSnapshotsAndMoney() {
        val prices = PriceBook.parse(asset("prices"), market)
        val offers = OfferBook.parse(asset("purchases"), market)
        assertTrue(offers.byId.values.sumOf { it.size } > 9000)
        assertTrue(offers.byId.values.flatten().any { it.type == "rent" })
        assertTrue(offers.byId.values.flatten().any { it.type == "buy" })
        assertTrue(prices.quotes.size > 2000)
        val trips = prices.trips(CargoSelection(32, budget = 50000000))
        assertTrue(trips.size > 100)
        assertTrue(trips.zipWithNext().all { (a, b) -> a.profit >= b.profit })
        trips.forEach {
            assertTrue(it.quantity <= minOf(it.from.supply, it.to.room, 32) && it.quantity > 0)
            assertTrue(it.profit > 0 && !it.from.cargo.restricted && it.outlay <= 50000000)
            assertNotEquals(it.from.port, it.to.port)
        }
        assertThrows(IllegalArgumentException::class.java) {
            OfferBook.parse(asset("purchases").put("version", "0.0.0"), market)
        }
    }

    @Test
    fun completeMaterialsListUsesExactDecimalsAndKeepsQualityBuckets() {
        val b =
            JSONObject(
                """{"slots":[{"slotIndex":0,"options":[{"materialName":"Iron","standardCargoUnits":0.0078,"minQuality":200}]},{"slotIndex":1,"options":[{"materialName":"Iron","standardCargoUnits":0.017},{"materialName":"Gold","quantity":4}]}],"craftTimeSeconds":33}"""
            )
        val example = CraftPlan(b, 3, null)
        assertEquals("0.0744 SCU", example.shopping.single().quantityText())
        assertEquals(99L, example.seconds)
        assertEquals("0.0744", example.volume)
        val grades = CraftPlan(b, 1, mapOf("0" to mapOf("quality" to 0)))
        assertEquals(2, grades.shopping.size)
        assertEquals(200, grades.shopping.first().quality)
        val choice = CraftPlan(b, 2, mapOf("1" to mapOf("option" to "1")))
        assertEquals("8", choice.shopping.last().quantityText())
        assertEquals("0.0156", choice.volume)
    }

    @Test
    fun everyOfflineBlueprintIsIdentifiedResolvableAndComputable() {
        val source = CraftDirectory(asset("recipes"))
        val index = JSONObject(File(folder, "blueprints_live.json").readText())
        val release = index.getString("version")
        val plans = index.objects("rows")
        assertTrue(plans.size > 1700)
        assertNull(source.detail(plans.first(), "3.15.1"))
        assertTrue(source.byMaterial.getValue("Iron").isNotEmpty())
        var effects = 0
        for (row in plans) {
            val detail = source.detail(row, release)!!
            checkedBlueprint(detail, row.getLong("id"), release, row)
            val plan = CraftPlan(detail, 2, null)
            assertTrue(plan.shopping.isNotEmpty())
            for (pick in plan.slots) {
                assertTrue(
                    row.getString("recordGuid").lowercase() in
                        source.byMaterial.getValue(pick.material)
                )
                for (move in craftEffects(pick.option, 1000, true)) if (move.additive) {
                    assertFalse(move.formatted().contains("%"))
                    assertTrue(move.delta in -10.0..10.0)
                    effects++
                }
            }
        }
        assertTrue(effects > 0)
    }

    @Test
    fun mixedSearchKeepsIdentityAndPrioritizesMainWeapon() {
        val rifle = ReferenceEntry("terminal", "a", "P4-AR Rifle", "P4-AR 步枪", group = "p4")
        val gold =
            ReferenceEntry("terminal", "b", "P4-AR Gold", "P4-AR 金", group = "p4", standard = false)
        val index =
            ReferenceIndex(
                listOf(gold, rifle, ReferenceEntry("blueprints", "a", "P4-AR Rifle", "P4-AR 步枪"))
            )
        assertEquals(listOf("terminal/a", "blueprints/a"), index.search("p4ar 步枪").map { it.key })
        assertEquals(listOf("terminal/b"), index.search("P4 AR 金").map { it.key })
        assertEquals("terminal/a", index.search("Ｐ４－ＡＲ").first().key)
        assertEquals(0, index.search("#").size)
    }

    @Test
    fun standaloneWordsOutrankMineralPrefixes() {
        val titanium = ReferenceEntry("minerals", "Titanium", "Titanium", "钛")
        val titan = ReferenceEntry("terminal", "a", "Avenger Titan", "复仇者 泰坦")
        assertEquals(titan, ReferenceIndex(listOf(titanium, titan)).search("titan").first())
    }

    @Test
    fun deduplicatedShopHitsKeepEachSavedDestination() {
        val index =
            ReferenceIndex(
                listOf(
                    ReferenceEntry("terminal", "gun", "Rifle", "步枪", "PERSONAL"),
                    ReferenceEntry("terminal", "ship", "100i", "100i", "VEHICLES"),
                    ReferenceEntry("retail", "ammo", "Magazine", "弹匣"),
                    ReferenceEntry(
                        "minerals",
                        "Quantainium",
                        "Quantainium",
                        "量子矿",
                        subtitle = "RS 3170",
                    ),
                )
            )
        assertEquals(listOf("terminal/gun"), index.search("步枪").map { it.key })
        val lookup = index.resolve("retail/gun", true)!!
        assertEquals("retail", lookup["kind"])
        assertEquals("", lookup["category"])
        assertEquals("步枪", lookup["name"])
        assertEquals(false, lookup["vehicle"])
        assertEquals(true, index.resolve("retail/ship", false)?.get("vehicle"))
        assertEquals("terminal", index.resolve("terminal/gun", true)?.get("kind"))
        assertEquals("Magazine", index.resolve("retail/ammo", false)?.get("name"))
        assertNull(index.resolve("missions/gun", true))
        assertNull(index.resolve("retail/removed", true))
        assertEquals("Quantainium", index.search("RS 3170").single().id)
    }

    @Test
    fun visitsAndPinsAreSeparateAndIdempotent() {
        var saved = ReferenceHistory().bookmark("terminal/1", true).bookmark("terminal/1", true)
        (1..46).forEach { saved = saved.visit("missions/$it") }
        saved = saved.visit("missions/44")
        assertEquals(24, saved.recent.size)
        assertEquals("missions/44", saved.recent.first())
        assertEquals(listOf("terminal/1"), saved.saved)
        assertEquals(saved, ReferenceHistory.parse(saved.json()))
        assertTrue(ReferenceHistory.parse("{").recent.isEmpty())
    }

    @Test
    fun validateCrosswalkAndAllRetailIdentities() {
        val directory = RetailDirectory(asset("retail"), market.version)
        val offers = OfferBook.parse(asset("purchases"), market)
        assertEquals(
            offers.byId.filterValues { prices -> prices.any { it.type == "item" } }.keys,
            directory.items.keys,
        )
        assertTrue(directory.items.size > 1750)
        val vehicles = market.vehicles
        assertEquals(
            vehicles.length(),
            vehicles.keys().asSequence().map { vehicles.getString(it) }.toSet().size,
        )
        val wiki =
            JSONObject(File(folder, "wiki_directory.json").readText())
                .objects("vehicles")
                .associateBy { it.getString("uuid") }
        val identities =
            mapOf(
                149 to "ESPR_Prowler",
                262 to "ESPR_Prowler_Utility",
                239 to "MRAI_Guardian_QI",
                257 to "MRAI_Guardian_MX",
                45 to "RSI_Constellation_Andromeda_GS",
                46 to "RSI_Constellation_Aquila_GS",
            )
        for ((source, model) in identities) {
            val record = wiki.getValue(vehicles.getString(source.toString()))
            assertEquals(model, record.getString("class_name"))
        }
        assertEquals(
            "ATVS Repeater",
            directory.items.getValue("d60d2103-fdc4-446e-8a3b-0af114f2e23e").name,
        )
        assertEquals(
            "Axiom L-22 Repeater",
            directory.items.getValue("890880a7-afa7-41f9-bc1c-925d7958a436").name,
        )
        assertEquals(directory.bySourceId.size, directory.items.size)
        assertEquals(
            3,
            directory.items.values
                .filter { it.name.startsWith("Calamity XII-") }
                .map { it.id }
                .distinct()
                .size,
        )
        assertTrue(offers.byId.values.flatten().any { it.port.id == 130 && it.date < market.start })
        assertFalse(market.current("unmatched", 130, market.start - 7))
        for ((id, list) in offers.byId) {
            assertTrue(id in wiki || id in directory.items)
            assertEquals(list.size, list.map { it.type to it.port.id }.distinct().size)
        }
        assertThrows(IllegalArgumentException::class.java) {
            RetailDirectory(asset("retail"), "3.15.1")
        }
    }

    @Test
    fun skipConcatenatedCrateCodesAndDecodeOnlyWithinLimit() {
        val sample = asset("prices").getJSONArray("data").getJSONObject(0)
        sample
            .put("status_sell", 1)
            .put("price_sell", 18)
            .put("container_sizes", "1,2,4,8,16")
            .put("scu_sell_stock", 124816)
            .put("scu_sell", 873712)
        val quote = MarketQuote.parse(sample, market)!!
        assertEquals(0, quote.room)
        assertFalse(quote.roomKnown)
        assertThrows(java.io.IOException::class.java) {
            PriceStream(ByteArray(20).inputStream(), 19).readBytes()
        }
        assertArrayEquals(ByteArray(20), PriceStream(ByteArray(20).inputStream(), 20).readBytes())
    }

    @Test
    fun reportedOreGradesAndOptionsRespectTheMinimum() {
        val data = asset("mining")
        val ore = data.objects("ores").associateBy { it.getString("key") }
        val levels = ore.getValue("Quantainium").getJSONArray("grades")
        assertEquals(974, levels.getInt(6))
        val list = ore.values.filter { it.has("grades") }
        assertEquals(38, list.size)
        for (row in list) {
            val numbers = (0 until 8).map { row.getJSONArray("grades").getInt(it) }
            assertEquals(1000, numbers.last())
            assertEquals(numbers, numbers.distinct().sorted())
        }
    }

    @Test
    fun shoppingTakesOnlyTheNetIncreaseAcrossAllSwappableHardpoints() {
        fun part(path: String, ref: String, fixed: Boolean = false) =
            ErkulSlot(
                path,
                JSONObject("""{"flags":{"editable":true}}"""),
                JSONObject().put("ref", ref),
                null,
                pilot = true,
                depth = path.count { it == '/' },
                fixed = fixed,
            )
        val stock =
            listOf(
                part("left", "A"),
                part("right", "B"),
                part("port/one", "M"),
                part("built_in", "X", true),
            )
        val fitted =
            listOf(
                part("right", "A"),
                part("left", "B"),
                part("port/one", "M"),
                part("port/two", "M"),
                part("starboard/one", "M"),
                part("starboard/two", "C"),
                part("fixed", "F", true),
            )
        assertTrue(fittingNeeds(stock, stock).isEmpty())
        val needed = fittingNeeds(stock, fitted).associate { it.id to it.quantity }
        assertEquals(mapOf("m" to 2, "c" to 1), needed)
    }

    @Test
    fun supplyPlanDistinguishesCountersFromDestinations() {
        val base = market.ports.values.first()
        fun quote(
            item: String,
            place: String,
            terminal: Int,
            price: Double,
            type: String = "item",
        ) =
            GameOffer(
                item,
                type,
                base.copy(
                    id = terminal,
                    hub = place,
                    system = if (place == "a") "Pyro" else "Stanton",
                ),
                price,
                734,
            )
        val book =
            OfferBook(
                listOf(
                    quote("rifle", "a", 1, 25.0),
                    quote("ammo", "a", 2, 7.3),
                    quote("ammo", "a", 3, 7.2),
                    quote("rifle", "b", 4, 21.0),
                    quote("ammo", "c", 5, 4.1),
                    quote("ship", "c", 5, 1.0, "rent"),
                    quote("ship", "d", 6, 90.0, "buy"),
                )
            )
        val list = SupplyList().set("rifle", 1).set("ammo", 3)
        val one = book.plan(list, "", false)
        assertEquals(4660L, one.total)
        assertEquals(setOf("a"), one.stops.keys)
        assertEquals(setOf(1, 3), one.lines.map { it.offer.port.id }.toSet())
        val low = book.plan(list, "", true)
        assertEquals(3330L, low.total)
        assertEquals(setOf("b", "c"), low.stops.keys)
        val shuttle = list.set("ship", 1)
        val pair = book.plan(shuttle, "", false)
        assertEquals(setOf("a", "d"), pair.stops.keys)
        assertEquals(13660L, pair.total)
        assertTrue(pair.missing.isEmpty())
        val restricted = book.plan(shuttle, "Pyro", false)
        assertEquals(setOf("ship"), restricted.missing)
        assertEquals(one.total, restricted.total)
        val three = book.plan(shuttle, "Stanton", false)
        assertEquals(setOf("b", "c", "d"), three.stops.keys)
        assertEquals(12330L, three.total)
        assertEquals(list, SupplyList.decode(shuttle.encode()).set("ship", 0))
        assertEquals(emptyMap<String, Int>(), SupplyList.decode("[").counts)
        assertThrows(IllegalArgumentException::class.java) { list.set("ammo", 1000) }
    }

    @Test
    fun supplyPlanSkipsRentalsAndKeepsEveryActiveItemPriced() {
        val directory = RetailDirectory(asset("retail"), market.version)
        val book = OfferBook.parse(asset("purchases"), market)
        val stocks = book.byId.filter { (_, values) -> values.any { it.type != "rent" } }
        assertTrue(directory.items.keys.all { it in stocks })
        val hubs = stocks.values.flatten().filter { it.type != "rent" }
        assertTrue(hubs.all { it.port.hubName.isNotBlank() })
        assertTrue(hubs.map { it.port.hub }.distinct().size > 40)
        for (selection in stocks.keys.chunked(42)) {
            val list = SupplyList(selection.associateWith { 2 })
            val nearest = book.plan(list, "", false)
            val cheapest = book.plan(list, "", true)
            for (plan in listOf(nearest, cheapest)) {
                assertTrue(plan.missing.isEmpty())
                assertEquals(selection.size, plan.lines.size)
                assertTrue(plan.lines.none { it.offer.type == "rent" })
                assertEquals(selection.toSet(), plan.lines.map { it.offer.uuid }.toSet())
            }
            assertTrue(cheapest.total <= nearest.total)
            assertEquals(
                selection.sumOf { id ->
                    (stocks.getValue(id).first { it.type != "rent" }.price * 200).toLong()
                },
                cheapest.total,
            )
        }
    }

    @Test
    fun blueprintsOnlyContinueOfflineForIdenticalPageBoundaries() {
        val a = JSONObject().put("id", 1)
        val b = JSONObject().put("id", 2)
        val local = BlueprintPage(listOf(a, b), 60, "5.0.0", localOrder = true)
        val live = BlueprintPage(listOf(a, b), 60, "5.0.0")
        assertEquals(local.pageToken, live.withLocalContinuation(local).pageToken)
        assertFalse(live.copy(total = 61).withLocalContinuation(local).localOrder)
        assertFalse(live.copy(version = "5.0.1").withLocalContinuation(local).localOrder)
        assertFalse(live.copy(rows = listOf(b, a)).withLocalContinuation(local).localOrder)
    }

    @Test
    fun haulingGroupsKeepAlternativeUnitsAndExactMaterials() {
        val source = JSONObject(File(folder, "missions_live.json").readText())
        val game = source.getJSONObject("game")
        val catalog =
            MissionCatalog(game.getString("version"), game, source.getJSONObject("language"))
        val groups = catalog.missions.filter { !it.isNull("haulingOrders") }
        assertEquals(601, groups.size)
        assertEquals(13, groups.count { it.optJSONObject("haulingOrders") != null })
        for (row in groups) {
            val orders = catalog.shipments(row)
            assertTrue(row.getString("debugName"), orders.isNotEmpty())
            assertTrue(orders.flatten().all { it.name.isNotBlank() && it.high >= it.low })
            assertTrue(
                orders.flatten().all { '\n' !in it.label(true) && it.label(true).isNotBlank() }
            )
        }
        val sample = groups.first {
            it.optString("debugName").contains("SMine_Nyx_MediumQuantity_Alum")
        }
        assertEquals("10 SCU", catalog.shipments(sample).single().first().quantity())
        assertTrue("Copper" in catalog.objectiveTerms(sample))
        assertTrue("铜" in catalog.objectiveTerms(sample))
        assertTrue("Nyx" in catalog.systems(sample))
        assertTrue(catalog.missions.count { catalog.hasBlueprintReward(it) } > 500)
        val ambush = catalog.missions.first { it.optString("title") == "Ambush Op" }
        assertTrue("5" in catalog.present(ambush, "description", true))
        assertTrue("[SCRIPAMOUNT]" in catalog.markedText(ambush, "description", true))
        for (row in catalog.missions) {
            for (lang in listOf(true, false)) for (key in
                listOf("locations", "destinations")) assertFalse(
                catalog.locations(row, key, lang).any {
                    '_' in it || it.startsWith('@') || it.isBlank()
                }
            )

            assertFalse(catalog.present(row, "title", true).contains("[LOCATION]"))
            for (intro in row.objects("requiredIntros")) assertNotNull(
                catalog.find(intro.getString("debugName"))
            )
        }
    }
}
