package com.refuge.next.data

import com.refuge.next.flutter.groupedPowerColumns
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.util.zip.ZipFile

class ShipReviewTest {
    private val catalog = JSONObject(File("src/main/assets/data/ship_charts.json").readText())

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

    @Test fun stockThrustAndBoostKeepTheirAxesAndUnits() {
        ZipFile("src/main/assets/data/stock_fittings.zip").use {
            val stock = StockFittings(it)
            val key = "orig_m80"
            val chart = shipChartData(stock.vessel(key),catalog.getJSONObject(key))
            val rotation = chart.getValue("turn") as List<*>
            assertEquals(listOf(38.0,45.6),rotation.first())
            val thrust = chart.getValue("acceleration") as List<*>
            val forward = thrust.first() as List<*>
            assertEquals(14.19,forward[0] as Double,.02)
            assertEquals(23.42,forward[1] as Double,.02)
            assertEquals(6,thrust.filterNotNull().size)
        }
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
        val geo = HoloMesh.surface(points,intArrayOf(0,1,2,1,3,4,0,5,1,0,0,5))
        assertEquals(7*20,geo.vertices.remaining())
        assertEquals(9*4,geo.indices.remaining())
        assertEquals(geo.indices.getInt(8),geo.indices.getInt(20))
        assertNotEquals(geo.indices.getInt(0),geo.indices.getInt(24))
        assertEquals(127,geo.vertices.get(14).toInt())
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
