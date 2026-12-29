package com.refuge.next.data

import org.junit.Assert.*
import org.junit.Test
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

class WikiDirectoryTest {
    @Test fun centaurusWithPaintIsSearchableAndHasAUniqueVehicleLink() {
        val cn = LegacyNameTranslator(emptyMap()).translate("Standalone Ships - Constellation Mk V Centaurus plus Magnitude Paint")
        assertTrue(cn.contains("半人马座"))
        val ship = vehicle("centaurus","Constellation Mk V Centaurus","RSI_Constellation_Mk5_Centaurus")
        val link = storeVehicleIndex(listOf(ship,ship.copy(id="show",className=ship.className+"_Display")))
        assertEquals("centaurus",link[shipAlias(ship.name)])
    }

    private fun vehicle(id:String, name:String, cls:String) =
        TerminalItem(id,name,"Aegis",TerminalCategory.VEHICLES,emptyList(),"—","—","",className=cls)

    @Test fun displayAliasesAreSuppressedBeforePagingWithoutCollapsingVariants() {
        val ship = vehicle("a","Avenger Stalker","AEGS_Avenger_Stalker").copy(value="1,508,220 aUEC")
        val other = vehicle("b","Avenger Titan","AEGS_Avenger_Titan")
        val display = ship.copy(id="c",className="AEGS_Avenger_Stalker_Display",value="—")
        val rows = canonicalDirectory(listOf(display, other, ship))
        assertEquals(listOf(ship,other),rows)
        val base = vehicle("g","Galaxy","RSI_Galaxy")
        val module = vehicle("g1","Galaxy","RSI_Galaxy_TEMP_Cargo")
        assertEquals(listOf(base), canonicalDirectory(listOf(module,base)))
        assertEquals("货运模块", module.variantLabel(true))
        val paint = StoreProduct("p","Avenger - Solar Winds Paint", StoreCategory.PAINTS,"",100,"","")
        assertTrue(paint.relatedTo(ship))
        assertTrue(paint.relatedTo(other))
        assertFalse(paint.relatedTo(vehicle("d","M80","ORIG_M80")))
        assertFalse(paint.copy(category=StoreCategory.SHIPS,title="Avenger Titan").relatedTo(ship))
    }

    @Test fun wikeloIsHiddenBeforeGroupingWithoutRemovingOrdinaryShipsAndItems() {
        val rows = listOf(
            vehicle("a","Polaris","RSI_Polaris_Collector_Military"),
            vehicle("b","Polaris","RSI_Polaris"),
            vehicle("c","C1 Spirit Wikelo Special","CRUS_Spirit_C1_Civilian"),
            vehicle("d","维克洛特别版","Other"),
            vehicle("e","Meteor PYAM Exec","RSI_Meteor_Collector_Military"),
            vehicle("f","ATLS Cool Metal Color","ARGO_ATLS_GEO_Collector_Grad03"),
            vehicle("g","Wikelo","Other").copy(category=TerminalCategory.PERSONAL),
        )
        assertEquals(listOf("b","e","f","g"),canonicalDirectory(rows).map { it.id })
    }

    @Test fun overviewUsesVerifiedDimensionsAndAssociatedModels() {
        fun index(name:String)=JSONObject(File("src/main/assets/data/$name.json").readText())
        val scenes = FlightScenes.parse(index("flight_scenes"))
        val frames = ShipFrames(index("ship_frames"))
        val gallery = ShipGallery(index("ship_views"), index("vmxeo_gallery"), index("bis_art"),
            index("holoviews"), scenes, frames)
        val vehicles = index("wiki_directory").objects("vehicles")
        fun actual(id: Int) = requireNotNull(terminalItem(
            vehicles.single { it.optInt("id") == id && !it.getString("class_name").contains("collector",true) },
            TerminalCategory.VEHICLES))
        fun measured(id: Int) = requireNotNull(frames.frame(id, scenes.forMatrix(id))?.dimensions())
        val v=vehicle("m","M80","ORIG_M80").copy(details=listOf("长度" to "11.5 m","宽度" to "11 m","高度" to "3.5 m"))
        for (id in listOf(166, 167, 164, 162, 163, 131, 132, 143, 145, 147)) {
            val view = gallery.forShip(actual(id), listOf(54.0,73.0,14.0))
            assertEquals(id, view["modelId"])
            assertEquals(measured(id), view["dimensions"])
            val (length, beam, height) = measured(id)
            assertTrue(length > beam && length > height)
            if (id in 162..164) assertEquals(94.0, length, 0.01)
        }
        val info = gallery.forShip(v, listOf(32.0,17.3,6.4))
        assertEquals(315, info["modelId"])
        assertEquals(frames.frame(315, null)?.dimensions(), info["dimensions"])
        val missing = v.copy(name="Unknown airframe",className="TEST_UNKNOWN")
        assertEquals(listOf(11.5,11.0,3.5),gallery.forShip(missing, listOf(5.0))["dimensions"])
        val live = listOf(12.0, 11.0, 3.0)
        assertEquals(live, gallery.forShip(missing, live)["dimensions"])
        assertEquals(223,gallery.forShip(vehicle("4","400i","ORIG_400i"))["modelId"])
        assertEquals(listOf(2.03,1.76,2.86),gallery.forShip(vehicle("a","ATLS","ARGO_ATLS"))["dimensions"])
    }

    @Test fun rawMeshRejectsInvalidIndicesAndReturnsNormalizedCoordinates() {
        val file=ByteBuffer.allocate(92).order(ByteOrder.LITTLE_ENDIAN)
        file.put("OCTM".toByteArray()).putInt(5).putInt(0x574152).putInt(3).putInt(1)
        file.position(36)
        file.put("INDX".toByteArray()).putInt(0).putInt(1).putInt(2)
        file.put("VERT".toByteArray())
        for(v in listOf(0f,0f,0f,2f,0f,0f,0f,1f,0f))file.putFloat(v)
        val xyz=OpenCtm.decode(file.array())
        assertEquals(60,xyz.vertices.remaining())
        assertEquals(12,xyz.indices.remaining())
        assertEquals(-.5f,xyz.vertices.getFloat(0))
        file.putInt(48,99)
        assertThrows(IllegalArgumentException::class.java){OpenCtm.decode(file.array())}
    }
}
