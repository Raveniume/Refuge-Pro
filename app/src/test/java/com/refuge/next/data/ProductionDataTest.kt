package com.refuge.next.data

import org.junit.Assert.assertEquals
import org.junit.Test

class ProductionDataTest {
    @Test fun idlessBuybacksConnectTheOwnedProwlerUpgradeAcrossBothRouteObjectives() {
        fun ship(id: String, name: String, dollars: Int) = CcuShip(id, name, dollars * 100, 0)
        val start = ship("a", "M80", 300).copy(owned = true, paidPrice = 14000)
        val tac = ship("b", "Starlancer TAC", 375)
        val galaxy = ship("c", "Galaxy", 400)
        val touring = ship("140", "600i Touring", 435)
        val prowler = ship("117", "Prowler", 440)
        val ironclad = ship("274", "Ironclad", 600)
        val liberator = ship("224", "Liberator", 600)
        val target = ship("36", "Merchantman", 650)
        val ships = listOf(start, tac, galaxy, touring, prowler, ironclad, liberator, target)
        val owned = listOf(
            OwnedCcu("1", "", 1500, "", start.name, tac.name),
            OwnedCcu("2", "", 500, "", tac.name, galaxy.name),
            OwnedCcu("3", "", 1000, "", galaxy.name, "600i Touring Module"),
            OwnedCcu("4", "", 1000, "", prowler.name, ironclad.name),
        )
        fun stack(from: Long, to: Long) = BuybackItem("Upgrade", "—", "", 0, isUpgrade = true,
            quantity = 2, fromShipId = from, toShipId = to)
        val market = plannerMarket(null, listOf(stack(140,117), stack(274,36))).copy(
            storePrices = mapOf(liberator.id to listOf(52500)),
            quotedSources = mapOf(touring.id to mapOf(liberator.id to 9000)))
        for (objective in CcuOptimization.entries) {
            val route = planCcuRoute(start, target, ships, owned, objective, market)!!
            assertEquals(listOf(tac, galaxy, touring, prowler, ironclad, target), route.steps.map { it.to })
            assertEquals(listOf(2, 2), route.steps.filter { it.missingBuybackQuote }.map { it.buybackCopies })
            assertEquals(23500, route.shipValue)
            assertEquals(5500, route.remainingPayment)
            assertEquals(true, route.estimatedTotal)
        }
    }

    @Test fun currentSourceQuotesReplaceGenericTargetPriceAndAbsentSku() {
        val a = CcuShip("1", "A", 5000, 0, owned = true, paidPrice = 3000)
        val b = CcuShip("2", "B", 10000, 0)
        val generic = PlannerMarket(storePrices = mapOf("2" to listOf(8000, 10000)))
        fun route(market: PlannerMarket) = planCcuRoute(a,b,listOf(a,b),emptyList(),market=market)!!
        val candidate = route(generic).steps.single()
        assertEquals(3000, candidate.purchasePrice)
        assertEquals(true, candidate.estimatedCost)
        val verified = route(generic.copy(quotedSources = mapOf("1" to mapOf("2" to 4900))))
        assertEquals(4900, verified.remainingPayment)
        assertEquals(false, verified.estimatedTotal)
        val rejected = route(generic.copy(quotedSources = mapOf("1" to emptyMap()))).steps.single()
        assertEquals(CcuOrigin.MISSING,rejected.origin)
        val uncertain = route(generic.copy(quotedSources = mapOf("1" to emptyMap()),unconfirmedPairs=setOf("1" to "2"))).steps.single()
        assertEquals(CcuOrigin.UNKNOWN,uncertain.origin)
    }

    @Test fun sourceQueryUsesOnlyPositiveInStockSkuDifferences() {
        val response = org.json.JSONObject("""{"data":{"app":{"pricing":{"currencyCode":"USD","isTaxInclusive":false}},
            "to":{"ships":[{"id":2,"skus":[{"id":5,"available":true,"unlimitedStock":true,"price":12000,"upgradePrice":1500},
            {"id":6,"available":false,"price":11000,"upgradePrice":500}]},
            {"id":3,"skus":[{"id":7,"available":true,"upgradePrice":2000}]}]}}}""")
        val offers = sourceUpgradeOffers(response)
        assertEquals(mapOf(5 to 1500), offers.byTarget[2])
        assertEquals(setOf(3), offers.uncertain)
    }

    @Test fun sameModelPledgesUseSelectedCostAndCheapestMatchingOwnedCopy() {
        val cheap = CcuShip("10", "A", 10000, 0, owned = true, paidPrice = 4000, inventoryKey = "p1")
        val selected = cheap.copy(paidPrice = 8000, inventoryKey = "p2")
        val to = CcuShip("20", "B", 15000, 0)
        val upgrades = listOf(OwnedCcu("a", "", 2000, "", "A", "B"), OwnedCcu("b", "", 500, "", "A", "B"))
        val route = planCcuRoute(selected, to, listOf(cheap, selected, to), upgrades)!!
        assertEquals("p2", route.steps.single().from.inventoryKey)
        assertEquals(2, route.steps.single().hangarCopies)
        assertEquals(500, route.ownedPurchasePrice)
        assertEquals(0, route.remainingPayment)
        assertEquals(8500, route.shipValue)
        assertEquals(false, route.estimatedTotal)
    }

    @Test fun unknownBuybackUsesIndicativeDeltaAndMarksTheEntireChainAsEstimated() {
        val start = CcuShip("1", "A", 10000, 0, owned = true, paidPrice = 7000)
        val end = CcuShip("2", "B", 14000, 0)
        val market = PlannerMarket(emptyMap(), mapOf(("1" to "2") to 1))
        val route = planCcuRoute(start,end,listOf(start,end),emptyList(),market=market)!!
        assertEquals(CcuOrigin.BUYBACK, route.steps.single().origin)
        assertEquals(true, route.steps.single().missingBuybackQuote)
        assertEquals(true, route.estimatedTotal)
        assertEquals(4000, route.remainingPayment)
        assertEquals(11000, route.shipValue)
        val noMarket = planCcuRoute(start,end,listOf(start,end),emptyList(),market=PlannerMarket(null,buybackKnown=false))!!
        assertEquals(CcuOrigin.UNKNOWN,noMarket.steps.single().origin)
        assertEquals(true,noMarket.estimatedTotal)
    }

    @Test fun savedBuybackAmountIsUsedOncePerPledgeAndIncompleteStockStaysUnknown() {
        val from = CcuShip("1", "A", 2000, 0)
        val to = CcuShip("2", "B", 5000, 0)
        val row = BuybackItem("Upgrade - A to B", "$12", "", 0, isUpgrade = true,
            id = 7, idList = listOf(7, 8), quantity = 2, fromShipId = 1, toShipId = 2)
        val market = plannerMarket(null, listOf(row, row.copy(id = 8, idList = listOf(8))))
        val buyback = planCcuRoute(from, to, listOf(from, to), emptyList(), market = market)!!.steps.single()
        assertEquals(CcuOrigin.BUYBACK, buyback.origin)
        assertEquals(1200, buyback.purchasePrice)
        assertEquals(2, buyback.buybackCopies)
        val uncertain = PlannerMarket(storePrices = emptyMap(), unverifiedTargets = setOf(to.id))
        assertEquals(CcuOrigin.UNKNOWN, planCcuRoute(from, to, listOf(from, to), emptyList(), market = uncertain)!!.steps.single().origin)
    }

    @Test fun plannerCarriesInitialPledgeThroughOwnedSaleBuybackAndMissingSteps() {
        val ships = listOf(30000, 37500, 40000, 43500, 44000, 60000, 65000).mapIndexed { i, msrp ->
            CcuShip(i.toString(), "Ship$i", msrp, 0)
        }
        val seed = ships.first().copy(owned = true, paidPrice = 14000, inventoryKey = "fixture/0")
        fun upgrade(i: Int, cost: Int, id: String) =
            OwnedCcu(id, "", cost, "", ships[i].name, ships[i + 1].name)
        val owned = listOf(upgrade(0, 1500, "a"), upgrade(1, 500, "b"), upgrade(1, 500, "c"), upgrade(4, 1000, "d"))
        val market = PlannerMarket(mapOf("3" to listOf(41000)), mapOf(("3" to "4") to 2))
        val route = planCcuRoute(seed, ships.last(), ships, owned, market = market)!!
        assertEquals(listOf(CcuOrigin.HANGAR, CcuOrigin.HANGAR, CcuOrigin.STORE, CcuOrigin.BUYBACK, CcuOrigin.HANGAR, CcuOrigin.MISSING),
            route.steps.map { it.origin })
        assertEquals(2, route.steps[1].hangarCopies)
        assertEquals(2, route.steps[3].buybackCopies)
        assertEquals(23500, route.shipValue)
        assertEquals(6500, route.remainingPayment)
    }

    @Test fun onlyTheIncludedUpgradeForThisRouteIsFoldedIntoTheIllustration() {
        val item = HangarItem("Upgrade - Marauder to Prospector Standard Edition", "$5", "", 0,
            isUpgrade = true, upgradeFrom = "Marauder", upgradeTo = "Prospector")
        assertEquals(true, item.isUpgradeRouteEntry("Upgrade - Marauder To Prospector"))
        assertEquals(false, item.isUpgradeRouteEntry("Upgrade - Marauder To Prospector Paint"))
        assertEquals(false, item.isUpgradeRouteEntry("Upgrade - Aurora To Prospector"))
        assertEquals(false, item.copy(isUpgrade = false).isUpgradeRouteEntry("Upgrade - Marauder To Prospector"))
        val module = item.copy(upgradeFrom = "Prowler", upgradeTo = "600i Explorer")
        assertEquals(true, module.isUpgradeRouteEntry("Upgrade – Prowler to 600i Exploration Module"))
        for (extra in listOf("600i Name Reservation", "120 Month Insurance", "600i - Best in Show Paint"))
            assertEquals(false, module.isUpgradeRouteEntry(extra))
    }

    @Test fun touringAndExplorerResolveToTheirOwnDirectoryPrices() {
        val prices = mapOf(shipAlias("600i Touring") to 43500, shipAlias("600i Explorer") to 47500)
        assertEquals(43500, prices[shipAlias("ORIGIN 600i Touring Module")])
        assertEquals(47500, prices[shipAlias("600i Exploration Module")])
    }

    @Test
    fun csrfMetaTokenIsExtractedWithoutExposingMarkup() {
        assertEquals(
            "csrf-example",
            parseRsiCsrfToken(
                "<meta charset='utf-8'><meta name=\"csrf-token\" content=\"csrf-example\"><meta name='other' content='ignored'>",
            ),
        )
        assertEquals(null, parseRsiCsrfToken("<meta name='csrf-token' content=''>"))
    }

    @Test
    fun accountSidebarHandleSupportsGraphqlFailureFallback() {
        val html = """
            <aside>
              <span class="c-account-sidebar__profile-info-displayname">Public Name</span>
              <a class="c-account-sidebar__profile-info-handle">@SidebarHandle</a>
            </aside>
        """.trimIndent()

        assertEquals("SidebarHandle", parseRsiAccountSidebarHandle(html))
        assertEquals(
            "SidebarHandle",
            resolveRsiProfileHandle(null, null, html, "RSI 账户"),
        )
    }

    @Test
    fun meaningfulCachedProfileFieldsSurvivePartialRefresh() {
        val old = ProfileData(
            handle = "CachedHandle",
            organizationName = "Cached Org",
            organizationRank = "Experienced",
            organizationLevel = 2,
            level = "2",
            totalSpent = "$100",
            isAuthenticated = true,
        )
        val refreshed = retainMeaningfulProfileSnapshot(
            old,
            ProfileData(handle = "CachedHandle", isAuthenticated = true),
        )

        assertEquals("Cached Org", refreshed.organizationName)
        assertEquals("Experienced", refreshed.organizationRank)
        assertEquals(2, refreshed.organizationLevel)
        assertEquals("2", refreshed.level)
        assertEquals("$100", refreshed.totalSpent)
    }

    @Test
    fun successfulDossierWithoutPublicOrganizationClearsStaleFleetFields() {
        val old = ProfileData(
            handle = "Citizen",
            organizationId = "OLDORG",
            organizationName = "Old Organization",
            organizationRank = "Officer",
            organizationLevel = 4,
            organizationImage = "https://example.invalid/old-org.png",
            rank = "Officer",
            level = "4",
            totalSpent = "$100",
            isAuthenticated = true,
        )

        val refreshed = retainRsiProfileRefresh(
            previous = old,
            refreshed = sanitizeCachedProfile(
                old.copy(
                    organizationId = null,
                    organizationName = null,
                    organizationRank = null,
                    organizationLevel = 0,
                    organizationImage = null,
                    rank = "—",
                    level = "—",
                ),
            ),
            citizenDossierAvailable = true,
        )

        assertEquals(null, refreshed.organizationId)
        assertEquals(null, refreshed.organizationName)
        assertEquals(null, refreshed.organizationRank)
        assertEquals(0, refreshed.organizationLevel)
        assertEquals(null, refreshed.organizationImage)
        assertEquals("—", refreshed.rank)
        assertEquals("—", refreshed.level)
        assertEquals("$100", refreshed.totalSpent)
    }

    @Test
    fun citizenDossierMapsOnlyPublicMainOrganizationFields() {
        val html = """
            <p class="entry citizen-record"><span class="label">UEE Citizen Record</span><strong>#4725716</strong></p>
            <div class="profile left-col">
              <div class="thumb"><img src="/media/avatar.jpg" /></div>
              <p class="entry"><span class="label">Handle name</span><strong>CurrentCitizen</strong></p>
            </div>
            <p class="entry"><span class="label">Enlisted</span><strong class="value">Nov 24, 2025</strong></p>
            <div class="main-org right-col visibility-V">
              <div class="thumb"><a href="/orgs/CURRENTORG"><img src="/media/current-org-logo.jpg" /></a></div>
              <p class="entry"><a href="/orgs/CURRENTORG">Current Test Organization</a></p>
              <p class="entry"><span class="label">Spectrum Identification (SID)</span><strong>CURRENTORG</strong></p>
              <p class="entry"><span class="label">Organization rank</span><strong>Experienced</strong></p>
              <div class="ranking"><span class="active"></span><span class="active"></span><span></span></div>
            </div>
        """.trimIndent()

        val result = parseRsiCitizenProfile(html)

        assertEquals(true, isRsiCitizenDossier(html))
        assertEquals("/media/avatar.jpg", result.avatarPath)
        assertEquals("Nov 24, 2025", result.enlisted)
        assertEquals("CURRENTORG", result.organizationId)
        assertEquals("Current Test Organization", result.organizationName)
        assertEquals("/media/current-org-logo.jpg", result.organizationImagePath)
        assertEquals("Experienced", result.organizationRank)
        assertEquals(2, result.organizationLevel)
    }

    @Test
    fun legacyRightColumnCitizenDossierMapsRealOrganizationStructure() {
        val html = """
            <section class="profile">
              <div class="left-col profile">
                <div class="thumb">
                  <img src="/media/legacy-avatar.jpg" />
                </div>
                <p class="entry">
                  <strong class="value data10">Legacy Citizen</strong>
                </p>
                <p class="entry">
                  <span class="label data6">Handle name</span>
                  <strong class="value data10">LegacyCitizen</strong>
                </p>
              </div>
              <div class="right-col visibility-V">
                <span class="title">Main organization</span>
                <div class="inner clearfix">
                  <div class="thumb">
                    <a href="/orgs/LEGACYORG"><img src="/media/legacy-org-logo.png" /></a>
                  </div>
                  <div class="info">
                    <p class="entry">
                      <a href="/orgs/LEGACYORG" class="value data10">Legacy Test Organization</a>
                    </p>
                    <p class="entry">
                      <span class="label data6">Spectrum Identification (SID)</span>
                      <strong class="value data2">LEGACYORG</strong>
                    </p>
                    <p class="entry">
                      <span class="label data6">Organization rank</span>
                      <strong class="value data10">Senior Officer</strong>
                    </p>
                    <div class="ranking data14">
                      <span class="rank-slot active"><span></span></span>
                      <span class="active"><span></span></span>
                      <span class="active"><span></span></span>
                      <span class="active"><span></span></span>
                      <span><span></span></span>
                    </div>
                  </div>
                </div>
              </div>
              <div class="left-col">
                <p class="entry"><span class="label">Enlisted</span><strong class="value">Feb 03, 2021</strong></p>
              </div>
              <div class="right-col">
                <p class="entry website"><span class="label">Website</span><a href="/orgs/NOT_THE_MAIN_ORG">Bio link</a></p>
              </div>
            </section>
            <p class="entry citizen-record"><span class="label">UEE Citizen Record</span><strong>#1000</strong></p>
        """.trimIndent()

        val result = parseRsiCitizenProfile(html)

        assertEquals(true, isRsiCitizenDossier(html))
        assertEquals("/media/legacy-avatar.jpg", result.avatarPath)
        assertEquals("Feb 03, 2021", result.enlisted)
        assertEquals("LEGACYORG", result.organizationId)
        assertEquals("Legacy Test Organization", result.organizationName)
        assertEquals("/media/legacy-org-logo.png", result.organizationImagePath)
        assertEquals("Senior Officer", result.organizationRank)
        assertEquals(4, result.organizationLevel)
    }

    @Test
    fun citizenWithoutPublicMainOrganizationDoesNotInventFleetData() {
        val result = parseRsiCitizenProfile(
            """
                <div class="profile left-col"><div class="thumb"><img src="/media/avatar.jpg" /></div></div>
                <p><span class="label">UEE Citizen Record</span><strong>#1</strong></p>
                <p><span class="label">Handle name</span><strong>PrivateCitizen</strong></p>
                <p class="entry"><span class="label">Enlisted</span><strong>Jan 01, 2024</strong></p>
            """.trimIndent(),
        )

        assertEquals(null, result.organizationId)
        assertEquals(true, isRsiCitizenDossier(
            "UEE Citizen Record Handle name",
        ))
        assertEquals(null, result.organizationName)
        assertEquals(null, result.organizationRank)
        assertEquals(0, result.organizationLevel)
    }

    @Test
    fun legacyBiographyRightColumnIsNotMistakenForMainOrganization() {
        val result = parseRsiCitizenProfile(
            """
                <div class="left-col profile">
                  <div class="thumb"><img src="/media/private-avatar.jpg" /></div>
                  <p class="entry"><span class="label">Handle name</span><strong>PrivateCitizen</strong></p>
                </div>
                <div class="left-col">
                  <p class="entry"><span class="label">Enlisted</span><strong>Jan 01, 2024</strong></p>
                </div>
                <div class="right-col">
                  <p class="entry website"><a href="/orgs/COMMUNITY_DIRECTORY">Community directory</a></p>
                  <div class="entry bio">No public main organization</div>
                </div>
                <p><span class="label">UEE Citizen Record</span><strong>#1</strong></p>
            """.trimIndent(),
        )

        assertEquals("/media/private-avatar.jpg", result.avatarPath)
        assertEquals(null, result.organizationId)
        assertEquals(null, result.organizationName)
        assertEquals(null, result.organizationRank)
        assertEquals(0, result.organizationLevel)
    }

    @Test
    fun oldGamePackageAndShipCountPlaceholdersAreRemovedFromProfileCache() {
        val migrated = sanitizeCachedProfile(
            ProfileData(
                rank = "已拥有游戏包",
                organizationName = "舰队 2 艘",
                organizationRank = "已拥有游戏包",
                organizationImage = "https://example.invalid/not-an-org.png",
                level = "99",
            ),
        )

        assertEquals("—", migrated.rank)
        assertEquals(null, migrated.organizationName)
        assertEquals(null, migrated.organizationRank)
        assertEquals(null, migrated.organizationImage)
        assertEquals("—", migrated.level)
    }

    @Test
    fun organizationRankAndLevelRemainTheOnlyLegacyProfileAliases() {
        val migrated = sanitizeCachedProfile(
            ProfileData(
                rank = "RSI 账户",
                organizationName = "星环城",
                organizationRank = "Experienced",
                organizationLevel = 2,
                level = "—",
            ),
        )

        assertEquals("Experienced", migrated.rank)
        assertEquals("2", migrated.level)
    }

    @Test
    fun unappliedUpgradeNeverBecomesAnOwnedHeroShip() {
        val upgrade = HangarItem(
            title = "Aurora to M80 CCU",
            price = "$5",
            date = "2026年08月24日",
            imageRes = 0,
            isUpgrade = true,
            upgradeFrom = "Aurora",
            upgradeTo = "M80",
            resolvedFinalShip = "M80",
        )

        assertEquals(false, isHeroShipCandidate(upgrade))
        assertEquals(null, heroShipName(upgrade))
    }

    @Test
    fun packageWithTypedShipIsEligibleForHero() {
        val pack = HangarItem(
            title = "Citizen Starter Pack",
            price = "$140",
            date = "2026年08月24日",
            imageRes = 0,
            containedShip = "M80",
            resolvedFinalShip = "M80",
        )

        assertEquals(true, isHeroShipCandidate(pack))
        assertEquals("M80", heroShipName(pack))
    }

    @Test
    fun unresolvedUpgradeDoesNotBecomeHero() {
        val upgrade = HangarItem(
            title = "Unknown CCU",
            price = "$5",
            date = "2026年08月24日",
            imageRes = 0,
            isUpgrade = true,
        )

        assertEquals(false, isHeroShipCandidate(upgrade))
    }

    @Test
    fun resolvedShipNameWithoutTypedShipChildDoesNotBecomeHero() {
        val inventoryItem = HangarItem(
            title = "M80 Paint Pack",
            price = "$7.50",
            date = "2026年08月24日",
            imageRes = 0,
            resolvedFinalShip = "M80",
        )

        assertEquals(false, isHeroShipCandidate(inventoryItem))
        assertEquals(null, heroShipName(inventoryItem))
    }

    @Test
    fun shipValueUsesActualPurchasePrices() {
        assertEquals(
            22_000,
            calculateShipValue(
                seedPurchasePrice = 2_000,
                ownedCcuPurchasePrices = listOf(2_000, 5_000),
                remainingPayment = 13_000,
            ),
        )
    }

    @Test
    fun ccuRoutePlanUsesOnlyItsSelectedOwnedEdges() {
        val seed = CcuShip("seed", "Seed", 2_000, 0)
        val mid = CcuShip("mid", "Mid", 7_000, 0)
        val target = CcuShip("target", "Target", 20_000, 0)
        val selected = OwnedCcu("selected", "Seed to Mid", 2_000, "Mid", "Seed", "Mid")
        val unrelated = OwnedCcu("other", "Other to Target", 1_000, "Target", "Other", "Target")
        val plan = planCcuRoute(seed, target, listOf(seed, mid, target), listOf(selected, unrelated))!!

        assertEquals(listOf("selected"), plan.selectedOwned.map { it.id })
        assertEquals(13_000, plan.remainingPayment)
        assertEquals(17_000, plan.shipValue)
    }

    @Test
    fun unrelatedOwnedCcuDoesNotReduceRemainingPayment() {
        val seed = CcuShip("seed", "Seed", 2_000, 0)
        val target = CcuShip("target", "Target", 20_000, 0)
        val owned = listOf(OwnedCcu("ccu", "Other to Target", 5_000, "Target", "Other", "Target"))

        assertEquals(18_000, calculateRemainingPayment(seed, target, listOf(seed, target), owned))
    }

    @Test
    fun connectedOwnedCcuChainMinimizesRemainingSpend() {
        val seed = CcuShip("seed", "Seed", 2_000, 0)
        val midA = CcuShip("mid-a", "Mid A", 7_000, 0)
        val midB = CcuShip("mid-b", "Mid B", 15_000, 0)
        val target = CcuShip("target", "Target", 20_000, 0)
        val owned = listOf(
            OwnedCcu("a", "Mid A to Mid B", 3_000, "Mid B", "Mid A", "Mid B"),
            OwnedCcu("b", "Mid B to Target", 2_000, "Target", "Mid B", "Target"),
            OwnedCcu("unused", "Seed to Mid A", 9_000, "Mid A", "Wrong Seed", "Mid A"),
        )

        val plan = planCcuRoute(seed, target, listOf(seed, midA, midB, target), owned)!!

        assertEquals(5_000, plan.remainingPayment)
        assertEquals(listOf("a", "b"), plan.selectedOwned.map { it.id })
        assertEquals(listOf("seed>mid-a", "mid-a>mid-b", "mid-b>target"), plan.steps.map { "${it.from.id}>${it.to.id}" })
    }

    @Test
    fun plannerRejectsOwnedEdgesThatDoNotIncreaseMsrp() {
        val seed = CcuShip("seed", "Seed", 2_000, 0)
        val target = CcuShip("target", "Target", 20_000, 0)
        val reverse = OwnedCcu("reverse", "Target to Seed", 1_000, "Seed", "Target", "Seed")

        val plan = planCcuRoute(seed, target, listOf(seed, target), listOf(reverse))!!

        assertEquals(18_000, plan.remainingPayment)
        assertEquals(emptyList<OwnedCcu>(), plan.selectedOwned)
    }

    @Test
    fun targetSelectorOnlyOffersShipsWithHigherPurchasePrice() {
        val seed = CcuShip("seed", "Seed", 20_000, 0)
        val ships = listOf(
            seed,
            CcuShip("lower", "Lower", 10_000, 0),
            CcuShip("higher", "Higher", 30_000, 0),
        )

        assertEquals(listOf("higher"), eligibleTargetShips(seed, ships).map { it.id })
    }

    @Test
    fun localCartAggregatesAndRemovesLinesWithoutCheckout() {
        val cart = InMemoryCartRepository()
        val product = StoreProduct(
            id = "sku",
            title = "Test ship",
            category = StoreCategory.SHIPS,
            metadata = "Test",
            priceCents = 1_500,
            imageUrl = "",
            description = "",
        )

        cart.add(product)
        cart.add(product)
        assertEquals(2, cart.lines().single().quantity)
        cart.remove(product.id)
        assertEquals(1, cart.lines().single().quantity)
        cart.clear()
        assertEquals(emptyList<CartLine>(), cart.lines())
    }

    @Test
    fun productionTerminalWithoutASourceDoesNotFabricateRows() = kotlinx.coroutines.runBlocking {
        assertEquals(emptyList<TerminalItem>(), ProductionTerminalRepository().items())
    }

    @Test
    fun terminalSummaryUsesLegacyHighestPurchasePrice() {
        assertEquals(300.0, selectTerminalPurchasePrice(listOf(100.0, 300.0, 200.0)))
        assertEquals(null, selectTerminalPurchasePrice(emptyList()))
    }

    @Test
    fun terminalLoadoutCalculatesOnlyMetricsPresentInTheSnapshot() {
        val ship = TerminalItem("ship", "Test ship", "RSI", TerminalCategory.VEHICLES, emptyList(), "—", "—", "", details = listOf("Mass" to "12,500 kg", "Cargo" to "64 SCU"))
        val power = TerminalItem("power", "Power plant", "A", TerminalCategory.POWER_PLANTS, emptyList(), "—", "—", "", details = listOf("Power" to "2,000"))
        val stats = calculateTerminalLoadoutStats(ship, listOf(power))
        assertEquals(12_500.0, stats.massKg!!, 0.01)
        assertEquals(2_000.0, stats.power!!, 0.01)
        assertEquals(64.0, stats.cargo!!, 0.01)
        assertEquals(null, stats.shield)
    }

    @Test
    fun ccuPlanReportsMaximumSavingsAgainstTheDirectUpgrade() {
        val seed = CcuShip("seed", "Seed", 2_000, 0)
        val middle = CcuShip("middle", "Middle", 7_000, 0)
        val target = CcuShip("target", "Target", 20_000, 0)
        val owned = OwnedCcu("owned", "Middle → Target", 3_000, "Target", "Middle", "Target")
        val plan = planCcuRoute(seed, target, listOf(seed, middle, target), listOf(owned))!!
        assertEquals(18_000, plan.standardPayment)
        assertEquals(5_000, plan.remainingPayment)
        assertEquals(13_000, plan.maximumSavings)
    }

    @Test
    fun utilityDetailsComeFromTheProductionRepositoryBoundary() = kotlinx.coroutines.runBlocking {
        val detail = ProductionUtilityRepository().detail("crowdfunding")
        assertEquals("等待在线数据", detail.rows.first { it.first == "状态" }.second)
        assertEquals(null, detail.externalUrl)
    }

    @Test
    fun externalUtilityEntriesRetainTheirSafeNavigationContract() = kotlinx.coroutines.runBlocking {
        val detail = ProductionUtilityRepository().detail("web-hangar")
        assertEquals("https://robertsspaceindustries.com/account/pledges", detail.externalUrl)
        assertEquals("不会执行", detail.rows.first { it.first == "账户变更" }.second)
    }

    @Test
    fun ownedCcuChainIsAvailableWithoutRemotePlanning() = kotlinx.coroutines.runBlocking {
        val owned = OwnedCcu("owned", "Aurora → M80", 5_000, "M80")
        val chain = ProductionCcuRepository().chain(owned)
        assertEquals("Aurora", chain.single().from)
        assertEquals("M80", chain.single().to)
    }

    @Test
    fun spectrumReadsTheAuthenticatedMembersSavedPreference() {
        assertEquals(null, ProfileData().isOnline)
        val data = org.json.JSONObject().put("member", org.json.JSONObject().put("id", "test"))
            .put("settings", org.json.JSONObject().put("presence_status", "invisible"))
        val response = org.json.JSONObject().put("success", 1).put("data", data)
        assertEquals(UserPresence.INVISIBLE, spectrumPreference(response))
        data.remove("member")
        assertEquals(null, spectrumPreference(response))
    }

    @Test
    fun userPresenceUsesSpectrumWireValues() {
        assertEquals("do_not_disturb", UserPresence.DO_NOT_DISTURB.remoteValue)
        assertEquals(UserPresence.PLAYING, UserPresence.fromRemote("in_game"))
        assertEquals(UserPresence.INVISIBLE, UserPresence.fromRemote("offline"))
    }

    @Test
    fun destructiveActionsAreAlwaysIntercepted() {
        val result = SafeNoOpDestructiveActionExecutor().execute(DestructiveAction.RSI_PURCHASE)
        assertEquals(false, result.executed)
        assertEquals(DestructiveAction.RSI_PURCHASE, result.action)
    }
}
