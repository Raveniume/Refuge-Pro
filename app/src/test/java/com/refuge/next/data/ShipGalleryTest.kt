package com.refuge.next.data

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File

class ShipGalleryTest {
    private val catalog = ShipGallery(
        JSONObject(File("src/main/assets/data/ship_views.json").readText()),
        JSONObject(File("src/main/assets/data/vmxeo_gallery.json").readText()),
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
        val model=ship("Origin 890 Jump")
        assertEquals(listOf(210.0,80.0,45.0),catalog.forShip(model)["dimensions"])
        val measured=model.copy(details=listOf("长度" to "211 m","宽度" to "81 m","高度" to "46 m"))
        assertEquals(listOf(211.0,81.0,46.0),catalog.forShip(measured)["dimensions"])
        assertTrue((catalog.forShip(ship("Perseus Replica"))["views"] as List<*>).isEmpty())
        assertTrue(catalog.forShip(model.copy(category=TerminalCategory.SHIELDS)).isEmpty())
    }
}
