package com.refuge.next.data

import com.refuge.next.data.CcuShip
import org.junit.Assert.*
import org.junit.Test

class ShipIdentityTest {
    private fun ship(id: String, name: String) = CcuShip(id, name, 100, 0)

    @Test fun matrixSubtitleUsesTheMostSpecificWholeModelNameAndKeepsProductType() {
        fun entry(name: String, maker: String) = ShipReference(name, maker, "", emptyList(), emptyList())
        val matrix = ShipReferenceIndex(listOf(
            entry("Arrow", "Anvil Aerospace"), entry("Hornet", "Base maker"),
            entry("F7C-M Super Hornet", "Anvil Aerospace"), entry("Pulse", ""),
        ))
        val pledge = StoreProduct("1", "Standalone Ship - F7C-M Super Hornet - Warbond",
            StoreCategory.SHIPS, "Standalone Ships", 17_500, "", "")
        assertEquals("Anvil Aerospace", matrix.manufacturer(pledge))
        assertEquals("Standalone Ships", pledge.metadata)
        assertNull(matrix.manufacturer(pledge.copy(title = "Narrow")))
        assertNull(matrix.manufacturer(pledge.copy(title = "Pulse", category = StoreCategory.VEHICLES)))
        assertNull(matrix.manufacturer(pledge.copy(title = "Arrow paint", category = StoreCategory.PAINTS)))
        assertNull(ShipReferenceIndex(emptyList()).manufacturer(pledge))
    }

    @Test fun packageRetainsEachShipsMarketValueAndOneSharedPledgeValue() {
        val pack = HangarItem("Exploration Pack", "$700", "", 0, id = 17, containedShip = "A",
            shipId = 11, currentValue = "$700", insurance = "LTI", includedEntries = listOf(
                HangarIncludedItem("A", "a.png", "Ship", value = "$200"),
                HangarIncludedItem("A Paint", kind = "Paint"),
                HangarIncludedItem("B", "b.png", "Ship", shipId = 12)))
        val ships = pack.ownedShips(0, 0)
        assertEquals(listOf("A", "B"), ships.map { it.name })
        assertEquals(listOf("$200", "—"), ships.map { it.currentValue })
        assertEquals(listOf(11, 12), ships.map { it.shipId })
        assertEquals(listOf("a.png", "b.png"), ships.map { it.imageUrl })
        assertEquals(listOf(0, 1), ships.map { it.entryIndex })
        assertTrue(ships.all { it.sourceItemId == 17L && it.pledgeValue == "$700" && !it.standalone && it.insurance == "LTI" })
        assertTrue(pack.copy(isUpgrade = true).ownedShips(0, 0).isEmpty())
    }

    @Test fun namedPledgeWithOneVerifiedShipCanUseItsMeltPrice() {
        val pledge = HangarItem("M80 Fleet Week Edition", "$140", "", 0, containedShip = "M80",
            includedEntries = listOf(HangarIncludedItem("M80", kind = "Ship", value = "$300"),
                HangarIncludedItem("Fleet Week", kind = "Paint")))
        val ship = pledge.ownedShips().single()
        assertTrue(ship.singleShipPledge)
        assertEquals("$140", ship.pledgeValue)
        assertFalse(pledge.copy(includedEntries = emptyList()).ownedShips().single().singleShipPledge)
        assertTrue(pledge.copy(includedEntries = pledge.includedEntries + HangarIncludedItem("A", kind = "Ship"))
            .ownedShips().none { it.singleShipPledge })
    }

    @Test fun standaloneAndLegacySnapshotsNeverInferMsrpFromPledgeValue() {
        val item = HangarItem("Standalone Ship - A", "$0", "", 0, containedShip = "A")
        val freePledge = item.ownedShips(0, 0).single()
        assertTrue(freePledge.standalone)
        assertEquals("$0", freePledge.pledgeValue)
        assertEquals("—", freePledge.currentValue)
        val legacyPack = item.copy(title = "Starter Pack", price = "—", currentValue = "$80").ownedShips(0, 0).single()
        assertEquals("A", legacyPack.name)
        assertFalse(legacyPack.standalone)
        assertEquals("—", legacyPack.currentValue)
        assertEquals("—", legacyPack.pledgeValue)
    }

    @Test fun chineseNamesMustNotCollapseToTheSameIdentity() {
        assertFalse(ship("1", "英仙座").sameIdentityAs(ship("2", "北极星")))
        assertFalse(ship("", "---").sameIdentityAs(ship("", "")))
    }
    @Test fun stableIdSurvivesLocalizationAndAliasSurvivesBrandPrefix() {
        assertTrue(ship("1", "Perseus").sameIdentityAs(ship("1", "英仙座")))
        assertTrue(ship("hangar:123", "RSI Perseus").sameIdentityAs(ship("2", "Perseus")))
        assertFalse(ship("hangar:123", "Aurora MR").sameIdentityAs(ship("3", "Aurora LN")))
        assertFalse(ship("1", "Perseus").sameIdentityAs(ship("2", "Perseus")))
    }
    @Test fun purchaseTargetsMatchCatalogIdentityBeforeAliases() {
        val owned = com.refuge.next.data.OwnedShip("RSI Perseus", "", "", "", "", 0)
        assertTrue(owned.matchesCatalogShip(22, "Perseus", "英仙座"))
        assertTrue(owned.copy(name = "Localized elsewhere", shipId = 22).matchesCatalogShip(22, "Perseus", "英仙座"))
        assertFalse(owned.copy(shipId = 23).matchesCatalogShip(22, "Perseus", "英仙座"))
        assertFalse(owned.copy(name = "北极星").matchesCatalogShip(22, "Perseus", "英仙座"))
    }

    @Test fun seedSelectorKeepsOwnedAliasesAndOnlyOffersLowerPricedShips() {
        val owned = CcuShip("hangar:123", "RSI Perseus", 80_000, 0, owned = true)
        val catalogAlias = CcuShip("22", "Perseus", 80_000, 0)
        val lower = CcuShip("lower", "Aurora MR", 25_000, 0)
        val higher = CcuShip("higher", "Polaris", 100_000, 0)

        assertEquals(listOf("lower", "hangar:123"), plannerStartOptions(higher, listOf(owned, catalogAlias, lower, higher)).map { it.id })
        assertEquals(listOf("lower", "hangar:123", "higher"), distinctPlannerShips(listOf(owned, catalogAlias, lower, higher)).map { it.id })
    }

    @Test fun ownedSeedKeepsItsPaidValueWhenCatalogHasSameShipAtAnotherPrice() {
        val owned = CcuShip("hangar:123", "RSI Perseus", 80_000, 0, owned = true, paidPrice = 45_000)
        val catalog = CcuShip("22", "Perseus", 100_000, 0)

        val options = distinctPlannerShips(listOf(owned, catalog))

        assertEquals(1, options.size)
        assertEquals("hangar:123", options.single().id)
        assertEquals(45_000, options.single().paidPrice)
    }
}
