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

    @Test fun gallerySelectsAnOrbitForEveryAvailableModel() {
        fun table(name: String) = JSONObject(File("src/main/assets/data/$name.json").readText())
        val holo = table("holoviews")
        val inventory = holo.objects("models")
        val scenes = FlightScenes.parse(table("flight_scenes"))
        val frames = ShipFrames(table("ship_frames"))
        val viewer = ShipGallery(table("ship_views"), JSONObject(), table("bis_art"), holo, scenes, frames)
        val missing = inventory.mapNotNull { row ->
            val code = row.getInt("id")
            val model = viewer.forShip(ship(row.getString("name")))["modelId"]
            if (model != code) "$code ($model)" else null
        }
        val vehicles = table("wiki_directory").objects("vehicles").mapNotNull {
            terminalItem(it, TerminalCategory.VEHICLES)
        }
        val previews = vehicles.associateWith { viewer.forShip(it) }
        val orbits = previews.filterValues { it["modelId"] != null }
        val high = orbits.filterValues { it["flightClass"] != null }
        for ((record, view) in high) {
            assertTrue(record.className.equals(view["flightClass"] as String,true))
            assertEquals(record.sourceVersion,view["flightBuild"])
        }
        val expected = table("flight_scenes").getJSONObject("scenes").keys().asSequence().map { it.toInt() }.toSet()
        val report = File("build/reports/flight-links.tsv")
        report.parentFile.mkdirs()
        report.writeText(previews.entries.joinToString("\n") { (v,view) ->
            listOf(v.id,v.name,v.className,view["modelId"],view["flightClass"]).joinToString("\t") { it?.toString().orEmpty() }
        })
        assertTrue("Mismatched model identifiers $missing", missing.isEmpty())
        assertEquals(expected,high.values.map { it["modelId"] as Int }.toSet())
        assertEquals("Missing flight views", vehicles.map { it.id }.toSet(),
            orbits.keys.map { it.id }.toSet())
        // Three Starlifters are built from their own bundled airframes.
        assertEquals(setOf(162, 163, 164), (orbits.keys - high.keys).map { orbits[it]?.get("modelId") }.toSet())
        for ((vehicle, view) in orbits) {
            val id = view["modelId"] as Int
            val scene = scenes.approved(id, vehicle.className, vehicle.sourceVersion)
            val frame = checkNotNull(frames.frame(id, scene)) { "Missing frame for ${vehicle.name}" }
            val dimensions = checkNotNull(frame.dimensions()) { "Invalid scale for ${vehicle.name}" }
            assertEquals(vehicle.name, dimensions, view["dimensions"])
            assertTrue(vehicle.name, dimensions.all { it > 0.0 && it.isFinite() })
        }
        assertEquals(241, viewer.forShip(ship("C8R Pisces Rescue"))["modelId"])
        assertEquals(177, viewer.forShip(ship("F7C-M Hornet Heartseeker Mk I"))["modelId"])
        assertNotEquals(177, viewer.forShip(ship("F7C-M Hornet Heartseeker Mk II"))["modelId"])
    }

    @Test fun flightModelDimensionsOverrideRoundedOrSwappedCatalogAxes() {
        fun table(name: String) = JSONObject(File("src/main/assets/data/$name.json").readText())
        val gallery = ShipGallery(table("ship_views"), JSONObject(), table("bis_art"), table("holoviews"),
            FlightScenes.parse(table("flight_scenes")),ShipFrames(table("ship_frames")))
        val vehicles = table("wiki_directory").objects("vehicles")
        fun dimensions(name: String): List<*> {
            val item = checkNotNull(terminalItem(vehicles.single { it.getString("class_name").equals(name,true) },
                TerminalCategory.VEHICLES))
            return gallery.forShip(item, listOf(26.5,18.0,21.0))["dimensions"] as List<*>
        }
        val beam = dimensions("DRAK_Clipper")
        assertEquals(25.33, beam[0] as Double,.02)
        assertEquals(49.49, beam[1] as Double,.02)
        assertEquals(13.02, beam[2] as Double,.02)
        val wings = dimensions("RSI_Aurora_Mk2")
        assertEquals(23.58,wings[0] as Double,.02)
        assertEquals(27.59,wings[1] as Double,.02)
        assertEquals(7.26,wings[2] as Double,.02)
        assertTrue((wings[1] as Double) > (wings[0] as Double))
        val nacelles = dimensions("RSI_Constellation_Mk5_Centaurus")
        assertEquals(82.15,nacelles[0] as Double,.02)
        assertEquals(46.68,nacelles[1] as Double,.02)
        assertEquals(18.02,nacelles[2] as Double,.02)
    }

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
