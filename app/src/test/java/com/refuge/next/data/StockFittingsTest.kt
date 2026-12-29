package com.refuge.next.data

import com.refuge.next.flutter.factoryShipRows
import java.util.zip.ZipFile
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class StockFittingsTest {
    private inline fun checkCatalog(block: (StockFittings) -> Unit) {
        ZipFile("src/main/assets/data/stock_fittings.zip").use { block(StockFittings(it)) }
    }

    private fun JSONObject.vehicle() = TerminalItem(
        getString("ref"), itemName(), getString("manufacturerName"), TerminalCategory.VEHICLES,
        emptyList(), "—", "—", "", className = getString("className"),
    )

    @Test fun fixedDefensesUsePerProjectileDamageInOneExactBuild() = checkCatalog { stock ->
        val src = JSONObject(java.io.File("src/main/assets/data/defense_turrets.json").readText())
        val rows = defenseEmplacements(src,stock.version,true)
        assertEquals(10,rows.size)
        assertEquals(4, rows.count { it["site"] == "nyx1" })
        assertTrue(rows.filter { it["model"].toString().startsWith("FOS-") }.all { it["site"] == "nyx1" })
        assertEquals(setOf("station","outpost"),rows.filter { it["model"]=="PTS-4R" }.map { it["site"] }.toSet())
        assertEquals(6,rows.count { it["ground"] == true })
        assertTrue(defenseEmplacements(src,"5.0.0-PTU.13486822",false).isEmpty())
        assertTrue(defenseEmplacements(src,stock.version + "1",false).isEmpty())
        val pair = rows.filter { it["model"] == "PTS-4R" }
        assertEquals(2,pair.size)
        assertEquals(367.5,pair.single { it["channel"] == "energy" }["hit"])
        assertEquals(95.7,pair.single { it["channel"] == "physical" }["hit"])
        assertTrue(pair.all { it["barrels"] == 2 })
        assertEquals(setOf(61250.0,4178.48),rows.filter { it["model"] == "AOD-LX" }.map { it["hit"] }.toSet())
        assertTrue(rows.none { it["id"].toString() in stock.catalog.components.keys })
    }

    @Test fun meteorMainCannonsOnlyAcceptTheirOwnPairIncludingBatchAndRestoredDrafts() = checkCatalog { stock ->
        val catalog = stock.catalog
        val ship = stock.vessel("rsi_meteor")
        val slots = resolveErkulSlots(ship, catalog, JSONObject())
        val cannons = slots.filter { "main_cannon_" in it.path && it.item?.optString("type") == "WeaponGun" }
        val alternatives = setOf("rsi_ballisticcannon_s5_meteor_bespoke", "rsi_meteor_laserrepeater_s5")
        val laser = catalog.components.getValue("rsi_meteor_laserrepeater_s5")
        val generic = catalog.components.getValue("behr_lasercannon_s5")
        assertEquals(2, cannons.size)
        for (slot in cannons) {
            assertTrue(erkulSlotHasChoice(slot, catalog))
            assertFalse(erkulSlotCanRemove(slot))
            assertEquals(alternatives, catalog.components.filterValues { erkulSlotAccepts(slot, it) }.keys)
        }
        assertEquals(cannons, matchingSockets(slots, cannons.first(), laser))
        assertThrows(IllegalArgumentException::class.java) { changeLoadoutAssembly(JSONObject(), cannons, "remove", null) }
        assertThrows(IllegalArgumentException::class.java) { changeLoadoutAssembly(JSONObject(), cannons, "equip", generic) }
        val draft = changeLoadoutAssembly(JSONObject(), cannons, "equip", laser)
        val updated = resolveErkulSlots(ship, catalog, draft.obj("overrides"))
        assertEquals(2, updated.count { it.item == laser })
        assertTrue(updated.filter { it.item == laser }.all { erkulSlotAccepts(it, it.original!!) })
        val broken = JSONObject().put(cannons[0].path, generic.getString("className")).put(cannons[1].path, "")
        val recovered = resolveErkulSlots(ship, catalog, broken)
        assertEquals(2, recovered.count { it.item?.itemName() == "Leonids Cannon" })
        assertTrue(recovered.all { it.item === it.original })
        val s3 = recovered.filter { it.item?.optString("type") == "WeaponGun" && it.item.optInt("size") == 3 }
        assertEquals(4, s3.size)
        assertTrue(s3.all { erkulSlotAccepts(it, catalog.components.getValue("klwe_laserrepeater_s3")) })
    }

    @Test fun dedicatedGunsNeverCrossFamiliesInEitherDirection() = checkCatalog { stock ->
        val catalog = stock.catalog
        val guns = stock.weapons
        var checked = 0
        val families = mutableSetOf<String>()
        for (summary in stock.summaries) {
            val ship = stock.vessel(summary.getString("className"))
            for (slot in resolveErkulSlots(ship, catalog, JSONObject())) {
                val gun = slot.original?.takeIf { it.optString("type") == "WeaponGun" } ?: continue
                val family = gun.strings("requiredTags").toSet()
                if (slot.fixed || slot.port.obj("flags").optBoolean("uneditable")) {
                    assertFalse(erkulSlotCanEdit(slot))
                    assertFalse(erkulSlotCanRemove(slot))
                    assertFalse(erkulSlotAccepts(slot, gun))
                    continue
                }
                if (!erkulSlotCanEdit(slot)) continue
                if (family.isNotEmpty()) {
                    families += family
                    assertTrue("${summary.optString("className")} ${slot.path}", erkulSlotAccepts(slot, gun))
                }
                for (part in guns) {
                    if (part.optInt("size") != gun.optInt("size")) continue
                    if (part.strings("requiredTags").toSet() == family) continue
                    assertFalse("${slot.path} ${part.itemName()}", erkulSlotAccepts(slot, part))
                    checked++
                }
            }
        }
        assertTrue(checked > 200)
        assertTrue(families.containsAll(listOf("RSI_Meteor", "Wolf_Gun", "Merlin_Nose", "VanguardNose")))
    }

    @Test fun allBundledShipsResolveByIdAndHaveUniqueSlotPaths() = checkCatalog { stock ->
        val catalog = stock.catalog
        assertTrue(catalog.offline && catalog.bundled && catalog.ships.size >= 230)
        assertEquals(catalog.ships.size, catalog.ships.distinctBy { it.getString("className") }.size)
        for (s in catalog.ships) {
            val id = s.getString("className")
            val ship = stock.vessel(id)
            assertEquals(s.getString("ref"), ship.getString("ref"))
            val slots = resolveErkulSlots(ship, catalog, JSONObject())
            assertTrue(id, slots.isNotEmpty())
            assertEquals(id, slots.size, slots.distinctBy { it.path }.size)
            val metrics = calculateErkulMetrics(ship, slots, JSONObject())
            s.obj("dps").number("burst")?.let { assertEquals(id, it, metrics.burst, .51) }
            s.obj("dps").number("pilotBurst")?.let { assertEquals(id, it, metrics.pilotBurst, .51) }
            s.number("shieldHp")?.let { assertEquals(id, it, metrics.shield, .51) }
            val paths = slots.map { it.path }.toSet()
            assertTrue(id, slots.all { it.depth == 0 || it.path.substringBeforeLast('/') in paths })
        }
    }

    @Test fun m80UsesActualHullAndLockedParentsWithSwappableGuns() = checkCatalog { stock ->
        val catalog = stock.catalog
        val ship = stock.vessel("orig_m80")
        val entry = catalog.ships.single { it.optString("className") == "orig_m80" }.vehicle()
        assertEquals(listOf(32.0, 17.3, 6.4), stock.dimensions(entry))
        assertNull(stock.dimensions(entry.copy(className = "orig_600i")))
        val slots = resolveErkulSlots(ship, catalog, JSONObject())
        val guns = slots.filter { it.item?.optString("type") == "WeaponGun" }
        assertEquals(listOf(4,4,5,5), guns.map { it.item!!.getInt("size") }.sorted())
        assertEquals(20, slots.count { it.item?.optString("type") == "Missile" })
        val front = slots.single { it.path == "hardpoint_weapon_frontleft" }
        assertFalse(erkulSlotCanEdit(front))
        assertFalse(erkulSlotCanRemove(front))
        val gun = guns.single { it.path.startsWith(front.path + "/") }
        val m7a = catalog.components.getValue("behr_lasercannon_s5")
        assertTrue(erkulSlotAccepts(gun, m7a))
        assertFalse(erkulSlotAccepts(gun, catalog.components.getValue("behr_lasercannon_s4")))
        val overrides = JSONObject().put(front.path, "").put(gun.path, "behr_lasercannon_s5")
        val changed = resolveErkulSlots(ship, catalog, overrides)
        assertEquals(m7a, changed.single { it.path == gun.path }.item)
        val metrics = calculateErkulMetrics(ship, changed, JSONObject().put("overrides", overrides))
        assertEquals(weaponsBurst(changed), metrics.burst, .01)
        assertNotEquals(11024.0, metrics.burst, .1)
        assertNotNull(changed.single { it.path == front.path }.item)
        val shopping = fittingNeeds(slots,changed)
        assertEquals(1,shopping.size)
        assertEquals(m7a.getString("ref").lowercase(),shopping.single().id)
        assertEquals(1,shopping.single().quantity)
        assertEquals(3, changed.count { it.item?.optString("type") == "WeaponGun" && it.item !== m7a })
        val retired = resolveErkulSlots(ship, catalog, JSONObject().put(gun.path, "removed-component"))
        assertEquals(gun.item, retired.single { it.path == gun.path }.item)
    }

    @Test fun m7aIsLinkedToActualFactoryShipsNotEveryShipWithAnS5Mount() = checkCatalog { stock ->
        val catalog = stock.catalog
        val part = catalog.components.getValue("behr_lasercannon_s5")
        val item = TerminalItem(part.getString("ref"), "M7A", "Behring", TerminalCategory.SHIP_COMPONENTS,
            emptyList(), "—", "—", "", className = part.getString("className"))
        val rows = catalog.ships.map { it.vehicle() }
        val ships = factoryShipRows(item, rows + rows, catalog.reverseIndex)
        assertTrue(ships.size >= 10)
        assertTrue(ships.any { it.className == "orig_600i" })
        assertFalse(ships.any { it.className == "orig_m80" })
        assertEquals(ships.size, ships.map { it.id }.distinct().size)
        for (ship in ships) {
            val slots = resolveErkulSlots(stock.vessel(ship.className!!), catalog, JSONObject())
            assertTrue(ship.name, slots.any { it.item?.optString("ref") == item.id })
        }
    }

    private fun weaponsBurst(slots: List<ErkulSlot>) =
        slots.mapNotNull { it.item }.filter { it.optString("type") == "WeaponGun" }.sumOf(::weaponBurst)

    @Test fun liveBeamDamageIncludesEveryDamageChannel() {
        val item = JSONObject("""{"weapon":{"fireActions":[{"kind":"beam","damagePerSecond":{"energy":320,"physical":180}}]}}""")
        assertEquals(500.0, weaponBurst(item), .001)
        assertEquals(500.0, weaponSustained(item, 1.0), .001)
    }

    @Test fun removingRackDropsMissilesAndRestoringItRestoresItsChildren() = checkCatalog { stock ->
        val catalog = stock.catalog
        val ship = stock.vessel("aegs_avenger_stalker")
        val initial = resolveErkulSlots(ship, catalog, JSONObject())
        val rack = initial.first { it.item?.optString("type") == "MissileLauncher" }
        assertTrue(erkulSlotCanRemove(rack))
        val override = JSONObject().put(rack.path, "")
        val without = resolveErkulSlots(ship, catalog, override)
        assertTrue(without.none { it.path.startsWith(rack.path + "/") })
        override.remove(rack.path)
        assertEquals(initial.map { it.item }, resolveErkulSlots(ship, catalog, override).map { it.item })
    }
}
