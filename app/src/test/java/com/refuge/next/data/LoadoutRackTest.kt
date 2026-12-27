package com.refuge.next.data

import java.util.zip.ZipFile
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class LoadoutRackTest {
    @Test fun swappableDrivesWithMissingSubtypeRespectSizeAndRecomputeSpeed() {
        ZipFile("src/main/assets/data/stock_fittings.zip").use { zip ->
            fun raw(path:String) = zip.getInputStream(zip.getEntry(path)).bufferedReader().use { it.readText() }
            val ship = JSONObject(raw("v/aegs_avenger_stalker.json"))
            val drives = org.json.JSONArray(raw("quantumdrives.json"))
            val atlas = (0 until drives.length()).map(drives::getJSONObject).single { it.itemName() == "Atlas" }
            val catalog = ErkulCatalog("LIVE", "test", JSONObject(), listOf(ship),
                mapOf(atlas.getString("className").lowercase() to atlas), emptyMap())
            val original = resolveErkulSlots(ship, catalog, JSONObject())
            val slot = original.single { it.item?.optString("type") == "QuantumDrive" }
            assertTrue(erkulSlotAccepts(slot, atlas))
            assertFalse(erkulSlotAccepts(slot.copy(fixed=true), atlas))
            assertFalse(erkulSlotAccepts(slot, JSONObject(atlas.toString()).put("size",3)))
            assertFalse(erkulSlotAccepts(slot, JSONObject(atlas.toString()).put("subType","Other")))
            val draft = changeLoadoutAssembly(JSONObject(),listOf(slot),"equip",atlas)
            val replacement = resolveErkulSlots(ship, catalog, draft.getJSONObject("overrides"))
            assertEquals("Atlas",replacement.single { it.path == slot.path }.item!!.itemName())
            val module = replacement.single { it.item?.optString("type") == "JumpDrive" }
            assertEquals("Explorer", module.item!!.itemName())
            assertTrue(erkulSlotCanEdit(module))
            assertTrue(erkulSlotAccepts(module, module.item))
            assertEquals("探索者", displayName("Explorer", true, LegacyNameTranslator(mapOf("Explorer" to "600i 探索版")), true,
                module.item.getString("className")))
            assertFalse(erkulSlotAccepts(module, JSONObject(module.item.toString()).put("size",4)))
            assertFalse(erkulSlotCanEdit(module.copy(fixed=true)))
            val explicit = JSONObject(module.port.toString()).put("flags",JSONObject().put("editable",false))
            assertFalse(erkulSlotCanEdit(module.copy(port=explicit)))
            val expected = atlas.getJSONObject("qdrive").getJSONObject("params").getDouble("driveSpeed")
            assertEquals(expected,calculateErkulMetrics(ship,replacement,draft).quantumSpeed!!,.01)
            assertNotEquals(calculateErkulMetrics(ship,original,JSONObject()).quantumSpeed,expected)
            assertEquals(.005,quantumFuelPerGm(atlas)!!,1e-8)
        }
    }

    @Test fun batchTargetsRespectPortSizeControlAndLocks() {
        val old = JSONObject("""{"className":"old","type":"WeaponGun","size":2}""")
        val gun = JSONObject("""{"className":"new","type":"WeaponGun","size":2}""")
        val port = JSONObject("""{"flags":{"editable":true},"minSize":2,"maxSize":2}""")
        val left = ErkulSlot("left",port,old,old,true,0)
        val right = left.copy(path="right")
        val fixed = left.copy(path="fixed",fixed=true)
        val large = left.copy(path="large",port=JSONObject(port.toString()).put("maxSize",3))
        val restricted = left.copy(path="restricted",port=JSONObject(port.toString()).put("requiredTags",org.json.JSONArray().put("alien")))
        val turret = left.copy(path="turret/gun",pilot=false,rootItem=JSONObject("""{"type":"Turret","subType":"MannedTurret"}"""))
        val slots=listOf(left,right,fixed,large,restricted,turret)
        assertEquals(listOf(left),loadoutTargets(slots,left))
        val peers=matchingSockets(slots,left,gun)
        assertEquals(listOf("left","right"), peers.map { it.path })
        val changed=changeLoadoutAssembly(JSONObject(),peers,"equip",gun).getJSONObject("overrides")
        assertEquals(2,changed.length())
        assertEquals("new",changed.getString("right"))
    }

    @Test fun sameSizedRacksStayIndependentAndTheDraftIsAtomic() {
        val ship = ZipFile("src/main/assets/data/stock_fittings.zip").use {
            JSONObject(it.getInputStream(it.getEntry("v/orig_400i.json")).bufferedReader().readText())
        }
        val slots = resolveErkulSlots(ship, null, JSONObject())
        val racks = slots.filter { missileRackKey(it) != null }.groupBy(::missileRackKey)
        assertEquals(4, racks.size)
        assertTrue(racks.values.all { it.size == 8 })
        val first = slots.first { it.path.startsWith("hardpoint_missile_right/") }
        val targets = loadoutTargets(slots, first)
        assertEquals(8,targets.size)
        assertTrue(targets.all { it.path.substringBeforeLast('/') == "hardpoint_missile_right" })
        assertEquals(1,loadoutTargets(slots,slots.first { it.path == "hardpoint_missile_right" }).size)
        val original = JSONObject().put("overrides", JSONObject().put("unrelated","keep"))
        val missile = JSONObject(first.item.toString()).put("className","fixture")
        val changed = changeLoadoutAssembly(original, targets, "equip", missile)
        assertEquals(1,original.getJSONObject("overrides").length())
        assertEquals(9,changed.getJSONObject("overrides").length())
        assertTrue(targets.all { changed.getJSONObject("overrides").getString(it.path) == "fixture" })
        val cleared = changeLoadoutAssembly(changed, targets, "remove", null)
        assertTrue(targets.all { cleared.getJSONObject("overrides").getString(it.path).isEmpty() })
        val restored = changeLoadoutAssembly(cleared, targets, "restoreSlot", null)
        assertEquals(1, restored.getJSONObject("overrides").length())
        assertEquals("keep", restored.getJSONObject("overrides").getString("unrelated"))
        val bad = targets.dropLast(1) + targets.last().copy(fixed = true)
        assertTrue(runCatching { changeLoadoutAssembly(original, bad, "equip", missile) }.isFailure)
        assertEquals(1,original.getJSONObject("overrides").length())
    }
}
