package com.refuge.next.data

import java.util.zip.ZipFile
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class LoadoutRackTest {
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
