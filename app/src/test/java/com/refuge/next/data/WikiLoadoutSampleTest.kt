package com.refuge.next.data

import java.io.File
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class WikiLoadoutSampleTest {
    @Test fun parentTurretsAndTheirNestedLeftRightMountsKeepDistinctLabels() {
        assertEquals("左炮塔", wikiMountPosition("6:hardpoint_remote_turret_left", true))
        assertEquals("右翼", wikiMountPosition("58:hardpoint_weapon_gun_class1_right_wing", true))
        assertEquals("Front turret", wikiMountPosition("42:hardpoint_remote_turret_front", false))
        assertEquals("Right", wikiMountPosition("1:hardpoint_gimbal_right", false))
        assertNull(wikiMountPosition("0:hardpoint_class_2", true))
    }

    @Test fun newInstallCanChooseShipsFitAnotherShieldAndCalculateItsValueWithoutNetwork() {
        val asset = File("src/main/assets/data/wiki_loadouts.json")
        val rows = parseWikiLoadoutSample(JSONObject(asset.readText()))
        val ships = rows.filter { it.category == TerminalCategory.VEHICLES }
        assertTrue(ships.any { it.name == "Galaxy" })
        assertEquals(rows.size, wikiFittingDirectory(listOf(rows.first()), rows, ships.first().sourceVersion).size)
        assertTrue(wikiFittingDirectory(rows, rows, "PTU").isEmpty())
        val byId = rows.associateBy { it.id }
        for (ship in ships) {
            assertNotNull(ship.sourceVersion)
            assertTrue(ship.imageUrl?.startsWith("https://") == true)
            for (port in ship.ports.filter(::terminalPortCanEdit)) {
                assertTrue("${ship.name} ${port.id} has no replacement", rows.any {
                    it.id != port.equippedItemId && terminalPortAccepts(port, it, ship.sourceVersion)
                })
            }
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
