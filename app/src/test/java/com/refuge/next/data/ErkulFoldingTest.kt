package com.refuge.next.data

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.util.zip.ZipFile

class ErkulFoldingTest {
    private fun checkStock(block: (StockFittings) -> Unit) {
        ZipFile("src/main/assets/data/stock_fittings.zip").use { block(StockFittings(it)) }
    }

    @Test fun perseusPreservesTopBottomAndGroupsTheHandedSecondaryMounts() = checkStock { stock ->
        val ship = stock.vessel("rsi_perseus")
        val draft = JSONObject()
        val slots = resolveErkulSlots(ship, stock.catalog, draft)
        val rows = fittingRows(slots, draft)
        val cannons = rows.filter { it.members.first().item?.optString("className") == "rsi_perseus_ballisticcannon_b_s8" }
        assertEquals(listOf(2, 2), cannons.map { it.members.size })
        assertTrue(cannons.flatMap { it.members }.none { erkulSlotCanEdit(it) })
        assertTrue(rows.any { it.members.size == 2 && it.members.first().item?.itemName() == "VariPuck S6 Gimbal Mount" &&
            it.members.first().item?.optInt("size") == 8 })
        val gatlings = rows.filter { it.members.first().item?.optString("className") == "gats_ballisticgatling_s3" }
        assertEquals(listOf(2, 2, 2, 2), gatlings.map { it.members.size })
        val pdc = rows.filter { erkulWeaponLocation(it.members.first()) == "pdc" }
        assertEquals(listOf(6,6), pdc.map { it.members.size })
        val top = gatlings.single { "manned_top" in it.members.first().path }
        val gun = top.members.first()
        val peers = top.members.map { it.path }
        assertEquals(top.members,selectedSockets(slots,gun,draft,peers))
        val expanded = mapOf(requireNotNull(top.foldKey) to true)
        assertEquals(2, fittingRows(slots,draft,expanded).count { it.members.size == 1 && it.members.first().path in peers })
        assertThrows(IllegalStateException::class.java) { selectedSockets(slots,gun,draft,peers,expanded) }
        val offline = togglePowerSlot(draft, gun.path, true)
        assertThrows(IllegalStateException::class.java) { selectedSockets(slots,gun,offline,peers) }
        val part = stock.weapons.first { it.optString("className") != gun.item?.optString("className") && top.members.all { s -> erkulSlotAccepts(s,it) } }
        val equipped = changeLoadoutAssembly(draft,top.members,"equip",part)
        assertEquals(peers.toSet(),equipped.obj("overrides").keys().asSequence().toSet())
        val res = resolveErkulSlots(ship, stock.catalog, equipped.obj("overrides"))
        assertEquals(2, res.count { it.item === part })
        val single = changeLoadoutAssembly(draft,listOf(gun),"equip",part)
        val different = resolveErkulSlots(ship,stock.catalog,single.obj("overrides"))
        assertEquals(2, fittingRows(different,single).count { it.members.size == 1 && it.members.first().path in peers })
        // Public calculator, same top turret with two CF-337s. The PDCs
        // keep their automatic rate when pilot and manned mounts switch modes.
        val swapped = changeFitting(ship,slots,draft, top.members, "equip", stock.catalog.components.getValue("klwe_laserrepeater_s3"))
        val fitted = resolveErkulSlots(ship,stock.catalog,swapped.obj("overrides"))
        val locked = calculateErkulMetrics(ship,fitted,swapped)
        val preview = GunComparison(ship,slots,draft)
        val laser = stock.catalog.components.getValue("klwe_laserrepeater_s3")
        assertEquals(locked.sustained,preview.sustained(laser,top.members),.0001)
        val compatible = matchingSockets(slots,top.members.first(),laser)
        assertEquals(4,compatible.size)
        val all = changeFitting(ship,slots,draft,compatible,"equip",laser)
        assertEquals(calculateErkulMetrics(ship,resolveErkulSlots(ship, stock.catalog,all.obj("overrides")),all).sustained,
            preview.sustained(laser,compatible),.0001)
        assertEquals(4,allocateErkulPower(ship, fitted, swapped).supplied("weapons"))
        assertEquals(35888.0,locked.sustained,.501)
        assertEquals(50837.0,locked.burst,.501)
        val gimbal = calculateErkulMetrics(ship, fitted, swapped.put("gimbalMode","GIMBAL"))
        assertEquals(30653.0,gimbal.sustained,.501)
        assertEquals(43579.0,gimbal.burst,.501)
        val stats = calculateErkulMetrics(ship,slots,draft)
        println("Perseus " + stats)
        assertEquals(47131.0,slots.filter { it.item?.optString("type") == "WeaponGun" }.sumOf { weaponAlphaMax(it.item!!) ?: 0.0 },.501)
        assertEquals(36270.0,stats.sustained,.501)
        assertEquals(50085.0,stats.burst,.501)
        assertEquals(253440.0,stats.shield,.501)
        assertEquals(13042.0,stats.shieldRegen,.501)
    }

    private fun report(id: String, ship: JSONObject, slots: List<ErkulSlot>, rows: List<FittingRow>) {
        val output = System.getenv("REFUGE_FLIGHT_AUDIT")?.let { java.io.File(it) } ?: return
        val stock = JSONObject()
        val supply = allocateErkulPower(ship,slots,stock)
        val m = calculateErkulMetrics(ship,slots,stock)
        val allocation = supply.consumers.groupBy { it.group }.mapValues { (_, c) ->
            c.map { supply.supplied(it.path) }
        }
        val weapons = slots.filter { it.item?.optString("type") == "WeaponGun" }
        val signature = erkulSignatures(ship, activeErkulSlots(slots, stock), supply, m.cooling, m.coolingUsed)
        val aim = supply.consumers.mapNotNull { c ->
            val range = c.item?.obj("radar")?.optJSONObject("aimAssist") ?: return@mapNotNull null
            val hi = range.number("distanceMaxAssignment") ?: return@mapNotNull null
            val lo = range.number("distanceMinAssignment") ?: 0.0
            val current = supply.supplied(c.path)
            if (current == 0) 0.0 else lo + (hi-lo).coerceAtLeast(0.0) * powerOutputRatio(c.item,current)
        }.maxOrNull()
        val gunGroups = rows.filter { it.members.first().item?.optString("type") == "WeaponGun" }
        val record = JSONObject().put("ship",id)
            .put("visibleGuns", gunGroups.map { row ->
                val first = row.members.first()
                val item = requireNotNull(first.item)
                JSONObject().put("name", item.itemName())
                    .put("item", item.optString("className"))
                    .put("role", erkulWeaponLocation(first))
                    .put("size",item.optInt("size"))
                    .put("count",row.members.size)
            })
            .put("aim",aim).put("ir",signature.infrared).put("em",signature.electromagnetic).put("cs",signature.crossSectionZ)
            .put("shield",m.shield).put("regen",m.shieldRegen)
            .put("alpha",weapons.sumOf { weaponAlphaMax(it.item!!) ?: 0.0 })
            .put("pilot",m.pilotBurst)
            .put("simulated",m.guns.values.sumOf { it.burst })
            .put("sustained",m.sustained).put("burst",m.burst).put("cooling",m.cooling).put("demand",m.coolingUsed)
            .put("pips",m.power).put("spare",m.power-m.powerUsed)
            .put("pool",m.weaponDemand)
            .put("alloc",JSONObject(allocation)).put("guns",weapons.map { it.item!!.optString("className") })
            .put("groups", gunGroups.map { it.members.size })
        output.appendText(record.toString()+"\n")
    }

    @Test fun everyPhysicalSocketSurvivesExpansionAndFoldingExactlyOnce() = checkStock { stock ->
        var collapsed = 0
        var affected = 0
        for (vessel in stock.summaries) {
            val id = vessel.getString("className")
            val ship = stock.vessel(id)
            val slots = resolveErkulSlots(ship,stock.catalog,JSONObject())
            val visible = slots.filter { it.item != null || erkulSlotCanEdit(it) && it.port.objects("accepts").isNotEmpty() }
            val flat = visible.map { it.path }.sorted()
            val rows = fittingRows(slots,JSONObject())
            report(id, ship, slots, rows)
            val folded = fittingRows(slots,JSONObject(),slots.associate { it.path to false })
            val open = fittingRows(slots,JSONObject(),slots.associate { it.path to true })
            for (projection in listOf(rows, folded, open)) {
                assertEquals(id, flat, projection.flatMap { it.members }.map { it.path }.sorted())
                assertTrue(id, projection.all { group -> group.members.map { erkulWeaponLocation(it) }.distinct().size == 1 })
            }
            collapsed += open.size - folded.size
            if (open.size != folded.size) affected++
        }
        println("Folding ${stock.summaries.size} ships, $affected affected, $collapsed extra rows")
        assertTrue(affected > 100)
    }
}