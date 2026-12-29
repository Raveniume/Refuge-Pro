package com.refuge.next.data

import org.json.JSONObject
import kotlin.math.*

internal data class PowerConsumer(val path: String, val group: String, val maximum: Int, val minimum: Int, val item: JSONObject?)
internal data class PowerAllocation(val capacity: Int, val consumers: List<PowerConsumer>, val segments: Map<String, Int>) {
    val used get() = segments.values.sum()
    fun supplied(path: String) = segments[path] ?: 0
}

/** Legacy drafts have one allocation for the active flight mode. Save it on first switch. */
internal fun switchErkulFlightMode(draft: JSONObject, mode: String) {
    require(mode in setOf("SCM", "NAV"))
    val previous = draft.optString("flightMode", "SCM")
    if (previous == mode) return
    val saved = draft.optJSONObject("allocationsByMode") ?: JSONObject()
    val allocation = draft.optJSONObject("powerSegments")
    if (allocation == null) saved.remove(previous) else saved.put(previous, allocation)
    draft.put("allocationsByMode", saved).put("flightMode", mode)
    val restored = saved.optJSONObject(mode)
    if (restored == null) draft.remove("powerSegments") else draft.put("powerSegments", JSONObject(restored.toString()))
}

internal fun powerGroup(type: String): String = when (type) {
    "WeaponGun" -> "武器"
    "FlightController", "WheeledController" -> "引擎"
    "WeaponMining", "MiningLaser" -> "采矿"
    "SalvageHead" -> "打捞"
    "EMP" -> "EMP"
    "Shield" -> "护盾"
    "QuantumDrive" -> "量子"
    "Radar" -> "雷达"
    "LifeSupportGenerator" -> "维生"
    "Cooler" -> "散热"
    else -> "其他"
}

internal fun activeErkulSlots(slots: List<ErkulSlot>, draft: JSONObject): List<ErkulSlot> {
    val disabled = draft.strings("disabled")
    return slots.filter { slot -> slot.item != null &&
        !("weapons" in disabled && slot.item.optString("type") == "WeaponGun") &&
        disabled.none { slot.path == it || slot.path.startsWith("$it/") } }
}

internal fun onlineResource(item: JSONObject): JSONObject {
    val states = item.obj("resource").objects("states")
    return states.firstOrNull { it.optString("name") == "Online" }
        ?: states.firstOrNull { item.optString("type") == "EMP" && it.optString("name") == "Idle" }
        ?: JSONObject()
}

/**
 * Erkul's power bar does not simply add generator output. When more than one
 * power plant is online it shares each plant's output across the active
 * plants, then adds the plant-size reserve used by the in-game distribution
 * model. For example, two S3 plants producing 24 segments each render as
 * round(24 / 2) + round(24 / 2) + (2 - 1) * (3 + 3) = 30 segments.
 */
internal fun erkulPowerCapacitySegments(slots: List<ErkulSlot>, draft: JSONObject = JSONObject()): Int {
    val generators = activeErkulSlots(slots, draft).filter { slot ->
        val item = slot.item ?: return@filter false
        // Older cached manifests (and a few test fixtures) only expose the
        // equipment type.  Live Erkul data has both fields, so accept either
        // spelling without treating another producer as a power plant.
        // The Mule also installs a power-plant record in a battery slot.
        !slot.path.substringAfterLast('/').contains("batter", true) &&
            (item.optString("category") == "PowerPlant" || item.optString("type") == "PowerPlant") &&
            resourceUnits(item, output = true, resource = "Power", unit = "powerSegment") > 0.0
    }
    if (generators.isEmpty()) return 0
    val count = generators.size
    val sharedOutput = generators.sumOf { slot ->
        kotlin.math.floor(resourceUnits(slot.item!!, true, "Power", "powerSegment") / count + .5).toInt()
    }
    val sizeReserve = generators.sumOf { it.item!!.optInt("size", 0) }
    return (sharedOutput + (count - 1) * sizeReserve).coerceAtLeast(0)
}

// Erkul rounds units * minimumFraction; a missing/zero fraction means one segment.
internal fun minimumPower(units: Int, fraction: Double): Int =
    if (units <= 0) 0 else floor(units * (fraction.takeIf { it > 0 } ?: (1.0 / units)) + .5).toInt().coerceIn(1, units)

internal fun allocateErkulPower(ship: JSONObject, slots: List<ErkulSlot>, draft: JSONObject): PowerAllocation {
    val active = activeErkulSlots(slots, draft)
    val capacity = erkulPowerCapacitySegments(slots, draft)
    val nav = draft.optString("flightMode") == "NAV"
    val weaponDemand = active.filter { it.item!!.optString("type") == "WeaponGun" }.sumOf { resourceUnits(it.item!!, false, "Power") }
    val pools = ship.obj("vehicle").obj("powerPools").objects("pools")
    val shieldLimit = pools.firstOrNull { it.optString("itemType") == "Shield" }
        ?.optInt("maxItemCount", -1)?.let { if (it < 0) 2 else it } ?: Int.MAX_VALUE
    var shieldCount = 0
    val consumers = buildList {
        val pool = ship.obj("vehicle").obj("powerPools").objects("pools").firstOrNull { it.optString("itemType") == "WeaponGun" }?.optInt("poolSize") ?: 0
        val strictWindow = ship.optBoolean("strictPoolWindow", ship.optString("className") == "aegs_tiburon")
        val blocks = if (strictWindow) floor(round(weaponDemand * 1000) / 1000) + 1 else ceil(weaponDemand)
        val usablePool = min(pool, blocks.toInt())
        if (usablePool > 0 && !nav) add(PowerConsumer("weapons", "武器", usablePool, 1, null))
        active.forEach { slot ->
            val item = slot.item!!
            val type = item.optString("type")
            if (type == "WeaponGun" || (nav && type == "Shield") || (!nav && type == "QuantumDrive")) return@forEach
            if (type == "Shield" && ++shieldCount > shieldLimit) return@forEach
            val flow = onlineResource(item).objects("flows").firstOrNull { row -> row.objects("consumes").any { it.optString("resource") == "Power" } } ?: return@forEach
            val demand = flow.objects("consumes").first { it.optString("resource") == "Power" }.optDouble("units", 0.0).roundToInt()
            if (demand > 0) add(PowerConsumer(slot.path, powerGroup(type), demand, minimumPower(demand, flow.optDouble("minimumFraction", 0.0)), item))
        }
    }
    if (!draft.has("powerSegments")) return PowerAllocation(capacity, consumers,
        autoPower(consumers, capacity, weaponDemand, nav, active.firstNotNullOfOrNull { it.item?.optJSONObject("armor") }))
    val values = consumers.associate { it.path to 0 }.toMutableMap()
    var remaining = capacity
    val saved = draft.obj("powerSegments")
    val priority = listOf("维生", "散热", "引擎", "雷达", "护盾", "量子", "武器", "采矿", "打捞", "EMP", "其他")
    for (consumer in consumers.sortedBy { priority.indexOf(it.group) }) {
        val requested = saved.optInt(consumer.path, consumer.minimum).coerceIn(0, min(consumer.maximum, remaining))
        val allocated = requested.takeIf { it >= consumer.minimum } ?: 0
        values[consumer.path] = allocated
        remaining -= allocated
    }
    return PowerAllocation(capacity, consumers, values)
}

/** Select the minimum attainable cooler setting by testing the load after
 * surplus power has been distributed. This runs only for Auto, never for a
 * manually edited allocation. A block below an item's minimum stays off. */
private fun autoPower(
    consumers: List<PowerConsumer>, capacity: Int, weaponDemand: Double, nav: Boolean, armor: JSONObject?,
): Map<String, Int> {
    val ordered = consumers.groupBy { it.group }
    val coolers = ordered["散热"].orEmpty()
    val loads = consumers.filter { it.group in setOf("护盾", "雷达", "维生", "量子") }
    val priorities = if (nav) listOf("维生", "采矿", "打捞", "量子", "雷达", "引擎")
        else listOf("维生", "采矿", "打捞", "EMP", "武器", "护盾", "雷达", "引擎")
    val extras = if (nav) listOf("采矿", "打捞", "引擎") else listOf("采矿", "打捞", "武器", "护盾", "雷达", "引擎")
    val floor = consumers.associate { it.path to 0 }.toMutableMap()
    var budget = capacity
    for (group in priorities) for (c in ordered[group].orEmpty()) {
        if (budget < c.minimum) continue
        floor[c.path] = c.minimum
        budget -= c.minimum
    }

    // Heat-band modifiers are stepped. Precompute the handful of allowed
    // settings rather than repeatedly re-reading JSON in the search loop.
    val cooling = coolers.associate { c ->
        val rated = resourceUnits(c.item!!, true, "Coolant")
        c.path to DoubleArray(c.maximum + 1) { rated * powerOutputRatio(c.item, it) }
    }
    val addedHeat = loads.associate { c ->
        c.path to DoubleArray(c.maximum + 1) { it * powerRangeModifier(c.item!!, it.toDouble()) }
    }
    fun margin(s: Map<String, Int>): Double {
        val output = coolers.sumOf { cooling.getValue(it.path)[s.getValue(it.path)] }
        val heat = loads.sumOf { addedHeat.getValue(it.path)[s.getValue(it.path)] }
        val weapons = s["weapons"] ?: 0
        return output - (s.values.sum() - weapons + min(weaponDemand, weapons.toDouble()) + heat)
    }
    fun fill(s: MutableMap<String, Int>, amount: Int) {
        var remaining = amount
        for (group in extras) for (c in ordered[group].orEmpty()) {
            val present = s.getValue(c.path)
            if (present == 0) continue
            val add = min(c.maximum - present, remaining)
            s[c.path] = present + add
            remaining -= add
            if (remaining == 0) return
        }
    }
    val initial = floor.toMutableMap()
    fill(initial, budget)
    if (coolers.isEmpty()) return initial
    var solution = initial
    var reserve = budget
    for (cooler in coolers) {
        if (reserve < cooler.minimum || reserve == 0) continue
        for (step in cooler.minimum..min(reserve, cooler.maximum)) {
            val trial = floor.toMutableMap()
            trial[cooler.path] = step
            fill(trial, reserve - step)
            solution = trial
            if (margin(trial) >= -1e-9) break
        }
        if (margin(solution) >= -1e-9 || nav) break
        val allocated = solution.getValue(cooler.path)
        floor[cooler.path] = allocated
        reserve -= allocated
    }

    // When even full cooling cannot cover the load, retire optional pips.
    // Reuse freed capacity only if it keeps temperatures under control.
    for (group in listOf("雷达", "护盾", "引擎", "武器")) {
        if (margin(solution) >= -1e-9) break
        for (c in ordered[group].orEmpty().asReversed()) {
            while (solution.getValue(c.path) > c.minimum && margin(solution) < -1e-9)
                solution[c.path] = solution.getValue(c.path) - 1
        }
    }
    // If the last cooling step freed enough headroom, the load after
    // removing it may still be sustainable. Prefer propulsion for the spare.
    coolers.firstOrNull()?.let { cooler ->
        while (solution.getValue(cooler.path) > cooler.minimum) {
            solution[cooler.path] = solution.getValue(cooler.path) - 1
            if (margin(solution) < -1e-9) {
                solution[cooler.path] = solution.getValue(cooler.path) + 1
                break
            }
        }
    }
    val engine = ordered["引擎"]?.firstOrNull()
    if (engine != null && solution.values.sum() < capacity &&
        solution.getValue(engine.path) in 1 until engine.maximum - 1 && margin(solution) < 1) {
        val spare = ordered["雷达"]?.lastOrNull { solution.getValue(it.path) > it.minimum }
        if (spare != null) {
            val shifted = solution.toMutableMap()
            shifted[spare.path] = shifted.getValue(spare.path) - 1
            shifted[engine.path] = shifted.getValue(engine.path) + 2
            if (margin(shifted) >= -1e-9) solution = shifted
        }
    }
    for (group in listOf("引擎", "维生")) for (c in ordered[group].orEmpty()) {
        while (solution.values.sum() < capacity && solution.getValue(c.path) in 1 until c.maximum) {
            solution[c.path] = solution.getValue(c.path) + 1
            if (margin(solution) < -1e-9) {
                solution[c.path] = solution.getValue(c.path) - 1
                break
            }
        }
    }
    // Keep the cooling budget constant. Of the valid splits that meet the
    // thermal load prefer the one with the lowest combined IR and EM.
    val total = coolers.sumOf { solution.getValue(it.path) }
    if (coolers.size < 2 || total <= 0 || margin(solution) < -1e-9) return solution
    val heat = coolers.sumOf { cooling.getValue(it.path)[solution.getValue(it.path)] } - margin(solution)
    val trial = IntArray(coolers.size)
    val em = DoubleArray(coolers.size)
    val ir = DoubleArray(coolers.size)
    for ((i, c) in coolers.withIndex()) {
        val signature = onlineResource(c.item!!).obj("signature")
        val rated = resourceUnits(c.item, true, "Coolant").takeIf { it > 0 } ?: continue
        em[i] = (signature.obj("em").number("nominal") ?: 0.0) * (armor?.number("signalElectromagnetic") ?: 1.0) / rated
        ir[i] = (signature.obj("ir").number("nominal") ?: 0.0) * (armor?.number("signalInfrared") ?: 1.0) / rated
    }
    var best = Double.POSITIVE_INFINITY
    var checked = 0
    fun tune(index: Int, left: Int, generated: Double, electrical: Double, thermal: Double) {
        if (++checked > 4096) return
        if (index == coolers.size) {
            if (left != 0 || generated + 1e-9 < heat || generated <= 0.0) return
            val visibility = electrical + thermal * heat / generated
            if (visibility + 1e-6 < best) {
                best = visibility
                coolers.forEachIndexed { n, c -> solution[c.path] = trial[n] }
            }
            return
        }
        val cooler = coolers[index]
        for (level in min(left, cooler.maximum) downTo 0) {
            if (level in 1 until cooler.minimum) continue
            trial[index] = level
            val output = cooling.getValue(cooler.path)[level]
            tune(index + 1, left - level, generated + output, electrical + em[index] * output, thermal + ir[index] * output)
        }
    }
    tune(0,total,0.0,0.0,0.0)
    return solution
}

internal fun setPowerGroup(allocation: PowerAllocation, draft: JSONObject, group: String, requested: Int): JSONObject {
    val members = allocation.consumers.filter { it.group == group }
    val old = members.sumOf { allocation.supplied(it.path) }
    var remaining = requested.coerceIn(0, min(members.sumOf { it.maximum }, allocation.capacity - allocation.used + old))
    val values = allocation.segments.toMutableMap()
    members.forEach { values[it.path] = 0 }
    members.forEach { if (remaining >= it.minimum) { values[it.path] = it.minimum; remaining -= it.minimum } }
    while (remaining > 0) {
        val candidates = members.filter { values.getValue(it.path) in 1 until it.maximum }
        if (candidates.isEmpty()) break
        candidates.forEach { if (remaining > 0) { values[it.path] = values.getValue(it.path) + 1; remaining-- } }
    }
    return JSONObject(draft.toString()).put("powerSegments", JSONObject(values))
}

/** Toggle every component in a power group while keeping the draft format used by Erkul. */
internal fun togglePowerGroup(draft: JSONObject, members: List<PowerConsumer>, disable: Boolean): JSONObject {
    val next = JSONObject(draft.toString())
    val disabled = next.strings("disabled").toMutableSet()
    members.forEach { member ->
        if (disable) disabled.add(member.path) else disabled.remove(member.path)
    }
    if (disabled.isEmpty()) next.remove("disabled")
    else next.put("disabled", org.json.JSONArray(disabled.toList().sorted()))
    return next
}

/** Toggle one installed component without changing its saved power allocation. */
internal fun togglePowerSlot(draft: JSONObject, path: String, disable: Boolean): JSONObject {
    val next = JSONObject(draft.toString())
    val disabled = next.strings("disabled").toMutableSet()
    if (disable) disabled.add(path) else disabled.removeAll { it == path || it.startsWith("$path/") }
    if (disabled.isEmpty()) next.remove("disabled")
    else next.put("disabled", org.json.JSONArray(disabled.toList().sorted()))
    return next
}

internal fun powerRangeModifier(item: JSONObject, supplied: Double): Double =
    onlineResource(item).objects("powerRanges").lastOrNull { it.optDouble("start") <= supplied }?.number("modifier") ?: 1.0

internal fun powerOutputRatio(item: JSONObject, supplied: Int): Double {
    val demand = resourceUnits(item, false, "Power")
    if (demand <= 0) return 1.0
    if (supplied <= 0) return 0.0
    return min(1.0, supplied / demand) * powerRangeModifier(item, supplied.toDouble())
}
