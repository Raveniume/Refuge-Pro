package com.refuge.next.data

import com.refuge.next.flutter.groupedPowerColumns
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.util.zip.ZipFile

class ShipReviewTest {
    private val catalog = JSONObject(File("src/main/assets/data/ship_charts.json").readText())

    @Test fun classAndGradeStayBoundAndMatchEnglishOrChinese() {
        ZipFile("src/main/assets/data/stock_fittings.zip").use {
            val stock=StockFittings(it).catalog
            val milA=EquipmentRating.read(stock.components.getValue("powr_aegs_s01_quadracell_scitem"))
            assertEquals("军 A",milA?.label(false))
            assertEquals("Mil A",milA?.label(true))
            assertEquals(milA,RatingQuery("军a").rating)
            assertEquals(milA,RatingQuery("S1 MIL A").rating)
            assertEquals(milA,RatingQuery("Military A").rating)
            assertNotEquals(milA,RatingQuery("军用 B").rating)
            assertNull(RatingQuery("A2 Hercules").rating)
            assertEquals("Civil A", RatingQuery("民a").rating?.label(true))
            assertEquals("竞 A",EquipmentRating.read(stock.components.getValue("powr_acom_s01_lumacore_scitem"))?.label(false))
            assertNull(EquipmentRating.read(JSONObject().put("grade","A")))
            val fitted=StockFittings(it).vessel("orig_600i")
            val power=resolveErkulSlots(fitted,null,JSONObject()).first { slot -> slot.item?.optString("type")=="PowerPlant" }
            assertEquals("工 A",EquipmentRating.read(power.item)?.label(false))
        }
    }

    @Test fun packedGridsDoNotOverlapAndMatchD50Reference() {
        val mixes = mutableMapOf<String, Map<Int,Int>>()
        for (ship in catalog.keys()) {
            val row = catalog.getJSONObject(ship)
            val boxes = row.optJSONArray("boxes") ?: continue
            val cells = hashSetOf<Triple<Int,Int,Int>>()
            val counts = mutableListOf<Int>()
            for (i in 0 until boxes.length()) {
                val box = boxes.getJSONArray(i)
                val (x,z,y) = (0..2).map { box.getInt(it) }
                val (w,l,h) = (3..5).map { box.getInt(it) }
                assertTrue(ship,w>0 && l>0 && h>0 && w*l*h in setOf(1,2,4,8,16,24,32))
                for (u in x until x+w) for (v in z until z+l) for (k in y until y+h)
                    assertTrue(ship,cells.add(Triple(u,v,k)))
                counts += w*l*h
            }
            assertEquals(ship,row.getInt("capacity"),cells.size)
            mixes[ship] = counts.groupingBy { it }.eachCount()
        }
        assertTrue(mixes.size>=143)
        assertEquals(mapOf(16 to 24,8 to 6,2 to 12),mixes["anvl_carrack"])
        assertEquals(mapOf(32 to 20,2 to 28),mixes["crus_starlifter_c2"])
        assertEquals(mapOf(32 to 20),mixes["gama_railen"])
        assertEquals(mapOf(2 to 20,1 to 4),mixes["orig_600i"])
        assertEquals(mapOf(2 to 8,1 to 4),mixes["orig_600i_touring"])
        assertEquals(mixes["orig_600i"],mixes["orig_600i_bis2951"])
    }

    @Test fun transportMasksRestoreAllOriginalVerticesFacesAndGlass() {
        val expected = mapOf(
            162 to "7b6349860bc04dcba902caed0fdb9bee6bfd97c2d6383e295bf3b8e663890095",
            163 to "4a6f5aeb7e791aa80eb279d79daf9b78f3fe81b3cf02f1b661cfba1876e6982f",
            164 to "325c5d5548ff1cc12e006d5ec5f82da2473111e45b6d4c44d66af3e960af8f4a",
        )
        for ((code, hash) in expected) {
            val mesh = StarlifterMesh.read(code) {
                java.util.zip.GZIPInputStream(File("src/main/assets/ships/$it.uvmesh.gz").inputStream())
            }
            val digest = java.security.MessageDigest.getInstance("SHA-256")
            digest.update(java.nio.ByteBuffer.allocate(16).order(java.nio.ByteOrder.LITTLE_ENDIAN)
                .putInt(0x31565552).putInt(mesh.vertices.limit()/28).putInt(mesh.indices.limit()/4)
                .putInt(mesh.glassIndices).array())
            digest.update(mesh.vertices)
            digest.update(mesh.indices)
            assertEquals(code.toString(),hash,digest.digest().joinToString("") { "%02x".format(it) })
        }
    }

    @Test fun layeredFlightMaterialsRequireAllRangesAndLocalTextureCoordinates() {
        val ships=File("src/main/assets/ships")
        for (id in HoloMesh.layeredHulls) {
            val payload=ships.resolve("flight/$id.hull").readBytes()
            val geo=HoloMesh.packed(payload, painted=true, layered=true)
            val passes=requireNotNull(geo.materialCounts)
            assertEquals(5,passes.size)
            assertTrue(passes.all { it > 0 && it % 3 == 0 })
            assertEquals(geo.indices.remaining(),passes.sum()*4)
            assertEquals(passes.last(),geo.glassIndices)
            val v=geo.vertices
            val indices=geo.indices.asIntBuffer()
            val start=passes.first()
            var textured=0
            for (i in start until indices.limit()-geo.glassIndices) {
                val offset=indices[i]*16
                assertTrue(offset>=0 && offset+16 <= v.limit())
                if (v.getInt(offset+12) != 0) textured++
            }
            assertTrue(textured > (indices.limit()-geo.glassIndices-start)*.90)
            for (layer in listOf("seams","marks","logo")) {
                assertTrue(ships.resolve("flight/$id-$layer.webp").length() > 512)
            }
            assertFalse(ships.resolve("underside/$id.webp").exists())
            assertFalse(ships.resolve("paint/$id-top.webp").exists())
            assertThrows(IllegalArgumentException::class.java) { HoloMesh.packed(payload, painted=true) }
        }
    }

    @Test fun mountedDirectionsMatchTheSameBuildAndNeverInventMissingAxes() {
        ZipFile("src/main/assets/data/stock_fittings.zip").use {
            val stock = StockFittings(it)
            val data = JSONObject(File("src/main/assets/data/thrust_axes.json").readText())
            val axes = requireNotNull(stockThrustAxes(data, stock.version))
            assertNull(stockThrustAxes(data, stock.version + "1"))
            fun acceleration(name: String): List<*> =
                shipChartData(stock.vessel(name), null, axes.optJSONObject(name)).getValue("acceleration") as List<*>
            val target = acceleration("orig_315p")
            assertEquals(listOf("18.6/30.6", "4.4/5.7", "6.4/8.6", "6.5/8.7", "6.5/8.7", "4.7/6.4"),
                target.map { pair -> (pair as List<*>).joinToString("/") { g -> "%.1f".format(java.util.Locale.US, g) } })
            for (ship in listOf("orig_100i","orig_300i","rsi_galaxy","krig_l21_wolf","krig_l22_alphawolf")) {
                assertEquals(ship, 6, acceleration(ship).filterNotNull().size)
            }
            val meteor = acceleration("rsi_meteor")
            assertEquals(4, meteor.filterNotNull().size)
            assertNull(meteor[2])
            assertNull(meteor[3])
            var full = 0
            var ships = 0
            for (summary in stock.summaries) {
                val name = summary.getString("className")
                val ship = stock.vessel(name)
                if (ship.obj("vehicle").optString("movementClass") != "Spaceship") continue
                ships++
                val ports = axes.optJSONObject(name)
                if (ports != null) {
                    val slots = ship.objects("slots").associateBy { slot -> slot.optString("portName").lowercase() }
                    for (port in ports.keys()) {
                        assertTrue(ports.getInt(port) in 2..5)
                        val thruster = slots.getValue(port).obj("item").obj("thruster")
                        assertEquals("Maneuver", thruster.optString("thrusterType"))
                        assertFalse(thruster.optBoolean("onlyActiveInVTOL"))
                    }
                }
                val values = shipChartData(ship, null, ports)["acceleration"] as? List<*> ?: continue
                if (values.filterNotNull().size == 6) full++
            }
            assertTrue(full >= 100)
            println("Full nominal thrust maps $full of $ships")
        }
    }

    @Test fun stockThrustAndBoostKeepTheirAxesAndUnits() {
        ZipFile("src/main/assets/data/stock_fittings.zip").use {
            val stock = StockFittings(it)
            val key = "orig_m80"
            val chart = shipChartData(stock.vessel(key),catalog.getJSONObject(key))
            val rotation = chart.getValue("turn") as List<*>
            assertEquals(listOf(38.0,45.6),rotation.first())
            val thrust = chart.getValue("acceleration") as List<*>
            val forward = thrust.first() as List<*>
            assertEquals(15.76,forward[0] as Double,.02)
            assertEquals(26.01,forward[1] as Double,.02)
            assertEquals(6,thrust.filterNotNull().size)
        }
    }

    @Test fun missingThrustDoesNotHideSpeedsOrShufflePartialTurnAxes() {
        val ship = JSONObject("""{
            "vehicle":{"movementClass":"Spaceship"},
            "precomputed":{"flight":{"scmSpeed":258,"boostSpeedForward":550,"maxSpeed":1460,
              "pitch":50,"roll":175,"boostedRoll":210}}
        }""")
        val chart = shipChartData(ship, null)
        assertEquals(listOf(258.0, 550.0, 1460.0), chart["speed"])
        assertEquals(listOf(listOf(50.0, null), null, listOf(175.0, 210.0)), chart["turn"])
        assertFalse(chart.containsKey("acceleration"))
    }

    @Test fun shieldColumnAggregatesButAllocatesToTheActualSlots() {
        val members = listOf("left","right").map { PowerConsumer(it,"护盾",5,4,null) }
        val state = PowerAllocation(10,members,mapOf("left" to 4,"right" to 5))
        val row = groupedPowerColumns(state).single()
        assertEquals(9,row["value"])
        assertEquals(10,row["max"])
        val changed = setPowerGroup(state,JSONObject(),"护盾",8).getJSONObject("powerSegments")
        assertEquals(4,changed.getInt("left"))
        assertEquals(4,changed.getInt("right"))
    }

    @Test fun seamsShareNormalsButPerpendicularFacesDoNot() {
        val points = floatArrayOf(0f,0f,0f, 1f,0f,0f, 0f,1f,0f, 1f,1f,0f, 0f,1f,0f, 0f,0f,1f)
        val geo = OpenCtm.surface(points,intArrayOf(0,1,2,1,3,4,0,5,1,0,0,5))
        assertEquals(7*20,geo.vertices.remaining())
        assertEquals(9*4,geo.indices.remaining())
        assertEquals(geo.indices.getInt(8),geo.indices.getInt(20))
        assertNotEquals(geo.indices.getInt(0),geo.indices.getInt(24))
        assertEquals(127,geo.vertices.get(14).toInt())
    }

    @Test fun hardEdgeBudgetCannotCancelNormalsOnDoubleSidedPanels() {
        // Each corner of a tetrahedron has three sharp faces. Repeating them
        // on separate islands exhausts the split budget before the last plane.
        val count = 530
        val tetra = floatArrayOf(0f,0f,0f, 1f,0f,0f, 0f,1f,0f, 0f,0f,1f)
        val faces = intArrayOf(0,2,1,0,1,3,1,2,3,0,3,2)
        val points = FloatArray(12*count) { i -> tetra[i%12]+if (i%3==0) 2f*(i/12) else 0f }
        val last = 4*count
        val mesh = OpenCtm.surface(points + floatArrayOf(-1f,0f,0f, -2f,0f,0f, -1f,1f,0f),
            IntArray(12*count) { i -> faces[i%12]+4*(i/12) } +
                intArrayOf(last,last+1,last+2,last,last+2,last+1))
        for (i in 0 until mesh.vertices.limit() step 20) {
            val squared = (12..14).sumOf { k -> mesh.vertices.get(i+k).toInt().let { it*it } }
            assertTrue(squared in 125*125..129*129)
        }
    }

    @Test fun routeVariantsKeepUniqueEndpointsAndRespectPinsAndExclusions() {
        val ships=listOf("600i Explorer","M2 Hercules","Hull D","Carrack").zip(listOf(475,520,550,600))
            .mapIndexed { i,(n,price)-> CcuShip(i.toString(),n,price*100,0) }
        val owned=listOf(OwnedCcu("1","",1000,"","Origin 600i Exploration Module","Hercules Starlifter M2"),
            OwnedCcu("2","",1000,"","Hull D","Carrack"))
        fun plan(pins:Set<String> = emptySet(),exclude:Set<String> = emptySet()) =
            planCcuRoutes(ships.first(),ships.last(),ships,owned+owned.first().copy(id="3"),pinned=pins,excluded=exclude,stockFirst=false)
        val plans=plan()
        assertEquals(3,plans.map { it.steps.map { step -> step.to.id } }.distinct().size)
        assertEquals(3000,plans.first().remainingPayment)
        assertEquals(2000,plans.first().ownedPurchasePrice)
        assertTrue(plan(setOf("0>1")).all { it.steps.first().to.id=="1" })
        assertTrue(plan(exclude=setOf("0>1")).none { it.steps.first().to.id=="1" })
        assertTrue(plan(setOf("0>2","1>3")).isEmpty())
    }
}
