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
    "FlightController" -> "引擎"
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

internal fun onlineResource(item: JSONObject) = item.obj("resource").objects("states").firstOrNull { it.optString("name") == "Online" } ?: JSONObject()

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
    val consumers = buildList {
        val pool = ship.obj("vehicle").obj("powerPools").objects("pools").firstOrNull { it.optString("itemType") == "WeaponGun" }?.optInt("poolSize") ?: 0
        val weaponDemand = active.filter { it.item!!.optString("type") == "WeaponGun" }.sumOf { resourceUnits(it.item!!, false, "Power") }
        val usablePool = min(pool, ceil(weaponDemand).toInt())
        if (usablePool > 0 && !nav) add(PowerConsumer("weapons", "武器", usablePool, 1, null))
        active.forEach { slot ->
            val item = slot.item!!
            val type = item.optString("type")
            if (type == "WeaponGun" || (nav && type == "Shield") || (!nav && type == "QuantumDrive")) return@forEach
            val flow = onlineResource(item).objects("flows").firstOrNull { row -> row.objects("consumes").any { it.optString("resource") == "Power" } } ?: return@forEach
            val demand = flow.objects("consumes").first { it.optString("resource") == "Power" }.optDouble("units", 0.0).roundToInt()
            if (demand > 0) add(PowerConsumer(slot.path, powerGroup(type), demand, minimumPower(demand, flow.optDouble("minimumFraction", 0.0)), item))
        }
    }
    val values = consumers.associate { it.path to 0 }.toMutableMap()
    var remaining = capacity
    // Bring essential systems online first, then spread surplus across enabled devices.
    val priority = listOf("维生", "散热", "引擎", "雷达", "护盾", "量子", "武器", "其他")
    val ordered = consumers.sortedBy { priority.indexOf(it.group) }
    if (draft.has("powerSegments")) {
        val saved = draft.obj("powerSegments")
        ordered.forEach { consumer ->
            val requested = saved.optInt(consumer.path, consumer.minimum).coerceIn(0, min(consumer.maximum, remaining))
            val allocated = requested.takeIf { it >= consumer.minimum } ?: 0
            values[consumer.path] = allocated; remaining -= allocated
        }
    } else {
        // Erkul starts with the weapon pool fully selected; the user can then
        // lower it in the power panel. Reserve that fixed pool before spreading
        // the remaining plant capacity across other powered components.
        ordered.firstOrNull { it.path == "weapons" }?.let { weaponPool ->
            val allocated = min(weaponPool.maximum, remaining)
            values[weaponPool.path] = allocated
            remaining -= allocated
        }
        ordered.filterNot { it.path == "weapons" }.forEach { consumer ->
            if (remaining >= consumer.minimum) { values[consumer.path] = consumer.minimum; remaining -= consumer.minimum }
        }
        while (remaining > 0) {
            val candidates = ordered.filter { values.getValue(it.path) in 1 until it.maximum }
            if (candidates.isEmpty()) break
            candidates.forEach { if (remaining > 0) { values[it.path] = values.getValue(it.path) + 1; remaining-- } }
        }
    }
    return PowerAllocation(capacity, consumers, values)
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
