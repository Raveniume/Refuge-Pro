package com.refuge.next.data

import java.io.File
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class WikiLoadoutSampleTest {
    @Test fun newInstallCanChooseShipsFitAnotherShieldAndCalculateItsValueWithoutNetwork() {
        val asset = File("src/main/assets/data/wiki_loadouts.json")
        val rows = parseWikiLoadoutSample(JSONObject(asset.readText()))
        val ships = rows.filter { it.category == TerminalCategory.VEHICLES }
        assertTrue(ships.size >= 2)
        val byId = rows.associateBy { it.id }
        for (ship in ships) {
            assertNotNull(ship.sourceVersion)
            assertTrue(ship.ports.isNotEmpty())
            assertNotNull(ship.performance?.scmSpeed)
            assertNotNull(ship.performance?.pilotDps)
            val mount = ship.ports.first { terminalPortCategory(it) == TerminalCategory.SHIELDS }
            val stock = byId.getValue(mount.equippedItemId!!)
            val replacement = rows.first { it != stock && terminalPortAccepts(mount, it, ship.sourceVersion) }
            val actual = calculateTerminalPortPerformance(ship, mapOf(mount.id to replacement.id), byId)
            val expected = ship.performance!!.shieldHp!! - stock.performance!!.shieldHp!! + replacement.performance!!.shieldHp!!
            assertEquals(expected, actual.shieldHp!!, 0.001)
            assertNull(actual.sustainedDps)
            assertFalse(terminalPortAccepts(mount, replacement.copy(sourceVersion = "other"), ship.sourceVersion))
        }
    }
}
