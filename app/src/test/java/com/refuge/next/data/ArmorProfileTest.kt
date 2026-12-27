package com.refuge.next.data

import java.util.zip.ZipFile
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class ArmorProfileTest {
    @Test fun factoryArmorHasTwoChannelsAndSingleProjectileDamage() {
        ZipFile("src/main/assets/data/stock_fittings.zip").use {
            val stock = StockFittings(it)
            val testGun = stock.weapons.single { it.optString("className") == "gats_ballisticgatling_s3" }
            for (s in stock.summaries) {
                val row = requireNotNull(armorProfile(s, stock.version, listOf(testGun), false, null))
                assertEquals(s.optDouble("shieldHp", 0.0) > 0, row["shielded"])
                assertEquals(setOf("physical","energy"), (row["defense"] as Map<*,*>).keys)
                assertEquals(41.04, ((row["guns"] as List<*>).single() as Map<*,*>)["hit"])
            }
            val ship = stock.summaries.first { it.has("shieldHp") }
            val profile = requireNotNull(armorProfile(ship, stock.version, stock.weapons, false, null))
            val list = (profile["guns"] as List<*>).filterIsInstance<Map<*,*>>()
            assertEquals(list.size, list.distinctBy { it["id"] }.size)
            assertEquals("energy", list.single { it["id"] == "klwe_laserrepeater_s3" }["channel"])
            assertFalse(list.any { it["id"] == "asad_distortionrepeater_s3" })
            val pellet = stock.weapons.single { it.optString("className") == "amrs_scattergun_s3" }
            assertEquals(pellet.obj("weapon").obj("ammo").obj("damage").getDouble("energy"),
                list.single { it["id"] == "amrs_scattergun_s3" }["hit"])
            val partial = JSONObject(ship.toString()).apply { remove("shieldAbsorption") }
            assertNull(armorProfile(partial, stock.version, stock.weapons, false, null))
        }
    }
}
