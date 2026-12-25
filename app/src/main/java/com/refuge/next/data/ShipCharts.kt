package com.refuge.next.data

import android.content.Context
import org.json.JSONObject

internal class ShipCharts(context: Context) {
    private val rows = context.assets.open("data/ship_charts.json").bufferedReader().use { JSONObject(it.readText()) }

    fun forShip(item: TerminalItem, repo: ErkulLoadoutRepository): Map<String,Any> {
        val key = item.className?.lowercase() ?: return emptyMap()
        val row = rows.optJSONObject(key)?.takeIf { it.optString("uuid").equals(item.id, true) }
        return shipChartData(repo.stockShip(item), row)
    }
}

internal fun shipChartData(ship: JSONObject?, wiki: JSONObject?): Map<String,Any> = buildMap {
    val packed = wiki?.optJSONArray("boxes")
    if (packed != null && packed.length()>0) {
        val boxes = (0 until packed.length()).map { i ->
            (0..5).map { packed.getJSONArray(i).getInt(it) }
        }
        val sum = boxes.sumOf { it[3]*it[4]*it[5] }
        val liveCapacity = ship?.obj("precomputed")?.number("cargo")
        if (sum == wiki.optInt("capacity") && sum > 0 && (liveCapacity == null || liveCapacity == sum.toDouble())) {
            put("capacity", sum)
            put("boxes", boxes)
        }
    }
    if (ship == null || ship.obj("vehicle").optString("movementClass")!="Spaceship") return@buildMap
    val pre = ship.obj("precomputed")
    val flight = pre.obj("flight")
    val turns = listOf("pitch","yaw","roll").mapNotNull { axis ->
        val rate = flight.number(axis)?.takeIf { it > 0 } ?: return@mapNotNull null
        listOf(rate,flight.number("boosted"+axis.replaceFirstChar { it.uppercase() }))
    }
    if (turns.size == 3) put("turn",turns)
    val mass = (pre.number("massFixedKg") ?: ship.obj("vehicle").number("totalMass"))
        ?.takeIf { it > 0 } ?: return@buildMap
    val slots = ship.objects("slots")
    val controller = slots.firstOrNull { it.obj("item").optString("type")=="FlightController" }
        ?.obj("item")?.obj("params") ?: return@buildMap
    val boost = controller.obj("afterburner")
    // Acceleration is opposite the exhaust port. Do not split total maneuver
    // thrust evenly across axes or double-count VTOL and vectoring engines.
    val thrust = DoubleArray(6)
    thrust[0] = pre.obj("thrust").optDouble("main",0.0)
    thrust[1] = pre.obj("thrust").optDouble("retro",0.0)
    var known = true
    for (s in slots) {
        val engine = s.obj("item").obj("thruster")
        val name = s.optString("portName").lowercase()
        if (engine.optString("thrusterType") != "Maneuver" || "vtol" in name || engine.optBoolean("onlyActiveInVTOL")) continue
        val parts = name.split('_')
        val index = when {
            "top" in parts || parts.last() in setOf("ftl","ftr","rtl","rtr") -> 5
            "bottom" in parts || parts.last() in setOf("fbl","fbr","rbl","rbr") -> 4
            ("side" in parts && "left" in parts) || parts.last() in setOf("fl","rl") -> 3
            ("side" in parts && "right" in parts) || parts.last() in setOf("fr","rr") -> 2
            else -> { known=false; continue }
        }
        thrust[index]+=engine.optDouble("thrustCapacity",0.0)
    }
    val axes = listOf("y","y","x","x","z","z")
    val acc = thrust.mapIndexed { i, force ->
        if (force<=0 || i>=2 && !known) return@mapIndexed null
        val positive = i in listOf(0,3,4)
        val scale = controller.obj(if (positive) "positiveLinearScale" else "negativeLinearScale").optDouble(axes[i],1.0)
        val multiplier = boost.obj(if (positive) "accelMultiplierPositive" else "accelMultiplierNegative").number(axes[i])
        val g = force*scale/(mass*9.80665)
        listOf(g,multiplier?.let { g*it })
    }
    if (acc[0]!=null && acc[1]!=null) put("acceleration",acc)
    val speed = listOf("scmSpeed","boostSpeedForward","maxSpeed").mapNotNull { flight.number(it)?.takeIf { v -> v>0 } }
    if (speed.size==3) put("speed",speed)
}
