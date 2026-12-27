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
        val gallery=ShipGallery(index("ship_views"),index("vmxeo_gallery"),index("bis_art"),index("holoviews"))
        val v=vehicle("m","M80","ORIG_M80").copy(details=listOf("长度" to "11.5 m","宽度" to "11 m","高度" to "3.5 m"))
        for (variant in listOf("Medivac","Triage")) {
            val apollo = vehicle("a","Apollo $variant","RSI_Apollo_$variant")
            val view = gallery.forShip(apollo,listOf(54.0,73.0,14.0))
            assertEquals(listOf(64.75,55.01,14.25),view["dimensions"])
            assertEquals(true,view["measuredHull"])
        }
        for ((variant, modelId) in mapOf("A2" to 164, "C2" to 162, "M2" to 163)) {
            val hull = vehicle("h","$variant Hercules","CRUS_Starlifter_$variant")
            val view = gallery.forShip(hull,listOf(70.0,94.0,23.0))
            assertEquals(modelId, view["modelId"])
            assertEquals(listOf(94.0,70.0,23.0),view["dimensions"])
            assertEquals(view["dimensions"], hullMeasurements("Crusader $variant Hercules Starlifter"))
            assertEquals(false, view["measuredHull"])
        }
        for (variant in listOf("Nox","Nox Kue")) {
            val view = gallery.forShip(vehicle("n",variant,"XIAN_Nox"),listOf(1.45,1.32,5.15))
            assertEquals(listOf(5.15,1.45,1.32),view["dimensions"])
        }
        val dims=listOf(32.0,17.3,6.4)
        val info=gallery.forShip(v,dims)
        assertEquals(dims,info["dimensions"])
        assertNotNull(info["modelId"])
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
        val xyz=HoloMesh.decode(file.array())
        assertEquals(60,xyz.vertices.remaining())
        assertEquals(12,xyz.indices.remaining())
        assertEquals(-.5f,xyz.vertices.getFloat(0))
        file.putInt(48,99)
        assertThrows(IllegalArgumentException::class.java){HoloMesh.decode(file.array())}
    }
}
