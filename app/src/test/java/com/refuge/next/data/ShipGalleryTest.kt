package com.refuge.next.data

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File

class ShipGalleryTest {
    private val catalog = ShipGallery(
        JSONObject(File("src/main/assets/data/ship_views.json").readText()),
        JSONObject(File("src/main/assets/data/vmxeo_gallery.json").readText()),
        JSONObject(File("src/main/assets/data/bis_art.json").readText()),
    )
    private fun ship(name: String) = TerminalItem("id",name,"RSI",TerminalCategory.VEHICLES,emptyList(),"—","—","")

    @Test fun realPerseusHasMultipleViewsAndTwoFullSizeArtistImages() {
        val model = catalog.forShip(ship("RSI Perseus"))
        val angles = (model["views"] as List<*>).map { (it as Map<*,*>)["angle"] }
        assertTrue(angles.containsAll(listOf("top","front","side","oblique")))
        val related = (model["related"] as List<*>).map { it as Map<*,*> }
        val set = related.filter { "IA0A11RIG9C" in it["source"].toString() }
        assertEquals(2,set.size)
        assertEquals(2,set.map { it["url"] }.distinct().size)
        assertTrue(set.all { it["preview"] != it["url"] })
        assertEquals(2,related.size)
        assertTrue((catalog.gallery { it }["items"] as List<*>).size>=74)
    }
    @Test fun dimensionsAreAtomicAndNeverLeakToAnotherVariant() {
        assertEquals(listOf(112.0,40.0,13.0), catalog.forShip(ship("Caterpillar"))["dimensions"])
        assertEquals(listOf(15.0,29.0,4.5), catalog.forShip(ship("Reliant Kore"))["dimensions"])
        val model=ship("Origin 890 Jump")
        assertEquals(listOf(210.0,80.0,45.0),catalog.forShip(model)["dimensions"])
        val measured=model.copy(details=listOf("长度" to "211 m","宽度" to "81 m","高度" to "46 m"))
        assertEquals(listOf(211.0,81.0,46.0),catalog.forShip(measured)["dimensions"])
        assertTrue((catalog.forShip(ship("Perseus Replica"))["views"] as List<*>).isEmpty())
        assertTrue(catalog.forShip(model.copy(category=TerminalCategory.SHIELDS)).isEmpty())
    }

    @Test fun explorerVariantsShareFullGalleryButOnlySpecialEditionGetsItsPaint() {
        val explorer = catalog.forShip(ship("600i Explorer"))
        val special = ship("600i 2951 BIS").copy(className = "ORIG_600i_BIS2951")
        assertEquals(explorer["views"], catalog.forShip(special)["views"])
        assertEquals(explorer["views"], catalog.forShip(ship("600i"))["views"])
        assertNotEquals(explorer["views"], catalog.forShip(ship("600i Touring"))["views"])
        assertTrue("BIS2951" in catalog.hero(special).orEmpty())
        assertNull(catalog.hero(ship("600i")))
        for ((model, slug) in mapOf("600i Executive Edition" to "600i-executive", "600i Touring" to "600i-touring", "600i" to "600i-explorer")) {
            val views = catalog.forShip(ship(model))["views"] as List<*>
            val render = views.map { it as Map<*, *> }.single { it["angle"] == "oblique" }
            assertEquals(.8, render["isoToTop"])
            assertTrue("/${slug}__iso_" in render["url"].toString())
            assertTrue("/${slug}__iso_" in render["preview"].toString())
        }
        for (name in listOf("600i","600i Explorer","600i Touring","600i Executive Edition","600i 2951 BIS")) {
            val rows = catalog.forShip(ship(name))["related"] as List<*>
            val photos = rows.map { it as Map<*, *> }.filter { "IA0A817HQ0K" in it["source"].toString() }
            assertEquals(2, photos.size)
            assertTrue("f4pu8dj2y17e1" in photos.first()["url"].toString())
            assertTrue("i4ppjwl3y17e1" in photos.last()["url"].toString())
            assertEquals(2, photos.map { it["preview"] }.distinct().size)
        }
        for (name in listOf("Galaxy","Constellation Mk5 Centaurus"))
            assertTrue((catalog.forShip(ship(name))["related"] as List<*>).isNotEmpty())
    }
}
