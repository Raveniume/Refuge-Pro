package com.refuge.next.data

import android.content.Context
import org.json.JSONObject

internal class ShipCharts(context: Context) {
    private val rows = context.assets.open("data/ship_charts.json").bufferedReader().use { JSONObject(it.readText()) }

    private val mountAxes by lazy {
        val map = context.assets.open("data/thrust_axes.json").bufferedReader().use { JSONObject(it.readText()) }
        stockThrustAxes(map, StockFittings.shared(context).version)
    }

    fun largestBox(item: TerminalItem, capacity: Int): Int? {
        val row = rows.optJSONObject(item.className?.lowercase().orEmpty()) ?: return null
        if (row.optInt("capacity") != capacity || !row.optString("uuid").equals(item.id, true)) return null
        val boxes = row.optJSONArray("boxes") ?: return null
        val volumes = (0 until boxes.length()).map { i ->
            val box = boxes.getJSONArray(i)
            box.getInt(3) * box.getInt(4) * box.getInt(5)
        }
        return volumes.maxOrNull()?.takeIf { it in 1..32 && volumes.sum() == capacity }
    }

    fun forShip(item: TerminalItem, repo: ErkulLoadoutRepository): Map<String,Any> {
        val key = item.className?.lowercase() ?: return emptyMap()
        val row = rows.optJSONObject(key)?.takeIf { it.optString("uuid").equals(item.id, true) }
        return shipChartData(repo.stockShip(item), row, mountAxes?.optJSONObject(key))
    }
}

internal fun stockThrustAxes(source: JSONObject, version: String): JSONObject? =
    source.optJSONObject("ships")?.takeIf { sameEquipmentBuild(source.optString("version"), version) }

internal fun shipChartData(
    ship: JSONObject?, wiki: JSONObject?, portAxes: JSONObject? = null,
): Map<String,Any> = buildMap {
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
    // These are independent flight-controller readings. Missing mass/thrust
    // only prevents derived acceleration, not speed or individual turn rates.
    val speed = listOf("scmSpeed", "boostSpeedForward", "maxSpeed").map {
        flight.number(it)?.takeIf { value -> value.isFinite() && value > 0 }
    }
    if (speed.any { it != null }) put("speed", speed)
    val turns = listOf("pitch", "yaw", "roll").map { axis ->
        val rate = flight.number(axis)?.takeIf { it.isFinite() && it > 0 } ?: return@map null
        listOf(rate, flight.number("boosted" + axis.replaceFirstChar { it.uppercase() })?.takeIf { it.isFinite() && it > 0 })
    }
    if (turns.any { it != null }) put("turn", turns)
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
        // A verified port orientation can disambiguate names such as
        // "middle" on the 300 series. Strength always comes from Erkul.
        val index = portAxes?.optInt(name)?.takeIf { it in 2..5 } ?: when {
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
    if (acc.any { it != null }) put("acceleration", acc)
}
