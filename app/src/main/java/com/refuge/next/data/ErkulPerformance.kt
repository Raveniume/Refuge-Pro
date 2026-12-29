package com.refuge.next.data

import org.json.JSONObject
import kotlin.math.*

internal data class ErkulMetrics(
    val burst: Double, val sustained: Double, val pilotBurst: Double, val shield: Double,
    val shieldRegen: Double, val power: Double, val powerUsed: Double, val cooling: Double,
    val coolingUsed: Double, val mass: Double, val quantumSpeed: Double?, val quantumRange: Double?,
    val weaponPool: Double, val weaponDemand: Double, val guns: Map<String, GunOutput>,
)

/** Public ship data contains an array of root parts, each with child parts. */
internal fun erkulHullPartCounts(ship: JSONObject): Map<String, Int> {
    val counts = mutableMapOf<String, Int>()
    fun visit(part: JSONObject) {
        val category = part.optString("criticality")
        if (category.isNotBlank()) counts[category] = (counts[category] ?: 0) + 1
        part.objects("children").forEach(::visit)
    }
    ship.obj("vehicle").objects("parts").forEach(::visit)
    return counts
}

internal fun resourceUnits(item: JSONObject, output: Boolean, resource: String, unit: String? = null): Double {
    val online = onlineResource(item)
    return online.objects("flows").flatMap { it.objects(if (output) "produces" else "consumes") }
        .filter { it.optString("resource") == resource && (unit == null || it.optString("unitKind") == unit) }
        .sumOf { it.number("units") ?: 0.0 }
}

/** Erkul uses the Travelling resource flow, not the legacy qdrive tuning field. */
internal fun quantumFuelPerGm(item: JSONObject): Double? = item.obj("resource").objects("states")
    .flatMap { it.objects("flows") }.flatMap { it.objects("consumes") }
    .firstOrNull { it.optString("resource") == "QuantumFuel" }?.number("units")
    ?: item.obj("qdrive").number("quantumFuelRequirement")

/** Erkul's alpha model: fire-action projectile count and damage multiplier are
 * part of the shot. Bare ammo containers and beams do not have alpha damage. */
internal fun weaponAlphaMax(item: JSONObject): Double? {
    val weapon = item.obj("weapon")
    val ammo = weapon.obj("ammo")
    if (ammo.optString("kind").isBlank() || ammo.optString("kind") == "countermeasure") return null
    val fire = weapon.objects("fireActions").firstOrNull() ?: return null
    if (fire.optString("kind") == "beam") return null
    val damage = ammo.obj("damage")
    if (damage.length() == 0) return null
    val charge = if (fire.optString("kind") == "charged") fire.number("maxChargeDamageMultiplier") ?: 1.0 else 1.0
    val totalDamage = damage.keys().asSequence().sumOf { damage.number(it) ?: 0.0 }
    return totalDamage * (fire.number("pelletCount") ?: 1.0) * (fire.number("damageMultiplier") ?: 1.0) * charge
}

internal fun fireRateHz(fire: JSONObject): Double = when (fire.optString("kind")) {
    "single", "rapid" -> (fire.number("fireRate") ?: 0.0) / 60.0
    "burst" -> {
        val count = fire.number("shotCount") ?: 0.0
        val duration = 60.0 + (fire.number("cooldownTime") ?: 0.0) * count
        if (duration <= 0.0) 0.0 else count * (fire.number("fireRate") ?: 0.0) / duration
    }
    "charged" -> {
        val interval = max(fire.number("cooldownTime") ?: 0.0, fire.number("fireRate")?.takeIf { it > 0 }?.let { 60.0 / it } ?: 0.0)
        val cycle = (fire.number("chargeTime") ?: 0.0) + interval
        if (cycle <= 0.0) 0.0 else 1.0 / cycle
    }
    else -> 0.0
}

/** A firing sequence has its own timing. For example the Wolf has two
 * alternating actions, while the Meteor's long and short intervals differ.
 * Per-action fireRate alone is not the cyclic rate of the assembly. */
internal fun weaponRateHz(weapon: JSONObject): Double {
    val actions = weapon.objects("fireActions")
    val first = actions.firstOrNull() ?: return 0.0
    val mode = first.optString("mode")
    if (actions.size > 1 || mode.isNotBlank() && mode != "Looping") {
        val intervals = actions.sumOf { it.number("delay")?.takeIf { rpm -> rpm > 0 }?.let { rpm -> 60 / rpm } ?: 0.0 }
        if (intervals > 0.0) {
            val cycle = actions.maxOf { action ->
                action.number("fireRate")?.takeIf { rpm -> rpm > 0 }?.let { rpm -> 60 / rpm } ?: 0.0
            }
            return actions.size / max(cycle, intervals)
        }
    }
    return fireRateHz(first)
}

// Schema 8 can encode a beam as a scalar or a per-damage-type breakdown.
private fun beamDps(fire: JSONObject): Double {
    fire.number("damagePerSecond")?.let { return it }
    val damage = fire.obj("damagePerSecond")
    return damage.keys().asSequence().sumOf { damage.number(it) ?: 0.0 }
}

internal fun weaponBurst(item: JSONObject): Double {
    val weapon = item.obj("weapon")
    val fire = weapon.objects("fireActions").firstOrNull() ?: return 0.0
    if (fire.optString("kind") == "beam") return beamDps(fire)
    val alpha = weaponAlphaMax(item) ?: return 0.0
    return alpha * weaponRateHz(weapon)
}

/** Apply the selected gimbal penalty to computed DPS. It does not alter
 * the gun's heat thresholds or the order of its firing sequence. */
internal data class GunOutput(val alpha: Double?, val burst: Double, val sustained: Double)

private fun gunOutput(part: JSONObject, gimbal: Boolean, ratio: Double, capacitor: WeaponCapacitor): GunOutput {
    val factor = if (gimbal && part.obj("weapon").objects("fireActions").firstOrNull()?.optString("kind") != "beam")
        part.objects("gimbalModes").firstOrNull()?.number("fireRateMultiplier") ?: 1.0 else 1.0
    return GunOutput(weaponAlphaMax(part), weaponBurst(part) * factor,
        weaponSustained(part, ratio, capacitor) * factor)
}

/** Engineering modules on capital ships change energy magazines and refill
 * rate. They are part of the assembled ship, not the gun catalog. */
internal data class WeaponCapacitor(
    val capacity: Double = 1.0, val recharge: Double = 1.0, val power: Double = 1.0,
)

internal fun shipCapacitor(active: List<ErkulSlot>): WeaponCapacitor {
    for (slot in active) {
        val utility = slot.item ?: continue
        if (!slot.fixed || utility.optString("category") != "Utility") continue
        val buff = utility.objects("modifiers").firstOrNull {
            it.optString("targetItemType") == "WeaponGun" && it.has("weaponBuff")
        }?.optJSONObject("weaponBuff") ?: continue
        return WeaponCapacitor(buff.number("regenMaxAmmoLoadMultiplier") ?: 1.0,
            buff.number("regenMaxRegenPerSecMultiplier") ?: 1.0, buff.number("regenPowerRatioMultiplier") ?: 1.0)
    }
    return WeaponCapacitor()
}

/**
 * Mirrors the public Erkul calculator's two sustained-DPS paths.
 * Energy weapons use a rounded pool magazine and recharge cycle. Ballistic
 * weapons use net heat per shot and count complete shots before overheat;
 * treating both as one continuous cycle was the source of the old DPS drift.
 */
internal fun weaponSustained(
    item: JSONObject, poolRatio: Double, capacitor: WeaponCapacitor = WeaponCapacitor(),
): Double {
    val weapon = item.obj("weapon")
    val fire = weapon.objects("fireActions").firstOrNull() ?: return 0.0
    if (fire.optString("kind") == "beam") {
        if (poolRatio <= 0.0) return 0.0
        val heat = weapon.obj("connection").obj("heat")
        val seconds = fire.number("heatPerSecond")?.takeIf { it > 0 }?.let { rate ->
            ((heat.number("overheatTemperature") ?: 0.0) - (heat.number("temperatureAfterOverheatFix") ?: 0.0)) / rate
        } ?: 0.0
        val cooling = heat.number("overheatFixTime") ?: 0.0
        val heatDuty = if (seconds > 0) seconds / (seconds + cooling) else 1.0
        val regen = weapon.obj("regen")
        val capacity = floor((regen.number("maxAmmoLoad") ?: 0.0) * poolRatio + .5)
        val draw = fire.number("maxEnergyDraw") ?: 0.0
        val rate = (regen.number("maxRegenPerSec") ?: 0.0) * poolRatio
        val energyDuty = if (draw > 0 && capacity > 0 && rate > 0) {
            val duration = capacity / draw
            duration / (duration + (regen.number("regenerationCooldown") ?: 0.0) + capacity / rate)
        } else 1.0
        return beamDps(fire) * min(heatDuty, energyDuty)
    }
    val rate = weaponRateHz(weapon)
    val alpha = weaponAlphaMax(item) ?: return 0.0
    if (rate <= 0.0 || alpha <= 0.0) return 0.0

    val regen = weapon.optJSONObject("regen")
    if (regen != null) {
        val powered = (poolRatio * capacitor.power).coerceIn(0.0, 1.0)
        val pool = floor((regen.number("maxAmmoLoad") ?: 0.0) * powered * capacitor.capacity + .5)
        val refill = (regen.number("maxRegenPerSec") ?: 0.0) * powered * capacitor.recharge
        if (pool <= 0.0 || refill <= 0.0) return 0.0
        val recharge = (regen.number("regenerationCooldown") ?: 0.0) + pool / refill
        val continuous = pool / rate
        val cycle = recharge + continuous
        return if (cycle > 0.0) pool * alpha / cycle else 0.0
    }

    val heat = weapon.obj("connection").obj("heat")
    val heatPerShot = fire.number("heatPerShot") ?: 0.0
    if (heat.length() == 0 || heatPerShot <= 0.0) return alpha * rate
    val timePerShot = 1.0 / rate
    val coolingBeforeNextShot = max(
        0.0,
        timePerShot - (heat.number("timeTillCoolingStarts") ?: 0.0),
    ) * (heat.number("coolingPerSecond") ?: 0.0)
    val netHeatPerSecond = heatPerShot * rate - coolingBeforeNextShot * rate
    if (netHeatPerSecond <= 0.0) return alpha * rate
    val resetTemperature = heat.number("temperatureAfterOverheatFix") ?: heat.number("minTemperature") ?: 0.0
    val reducedTemperature = weapon.obj("connection").number("heatReduceWhenOverheatIsFixed")?.let {
        max(heat.number("minTemperature") ?: 0.0, (heat.number("overheatTemperature") ?: 0.0) - it)
    } ?: resetTemperature
    val usableHeat = (heat.number("overheatTemperature") ?: 0.0) - reducedTemperature
    if (usableHeat <= 0.0) return alpha * rate
    val overheatTime = usableHeat / netHeatPerSecond
    val shots = ceil(overheatTime * rate)
    val cycle = overheatTime + (heat.number("overheatFixTime") ?: 0.0)
    return if (cycle > 0.0) shots * alpha / cycle else 0.0
}

/**
 * Heat is represented by two different fields in the Erkul data set.  Items
 * that radiate heat while online expose `connection.heatRateOnline`; weapons
 * normally expose heat per shot on their fire action instead.  Keeping this
 * conversion here makes the performance sheet useful even when no component
 * has an explicit Coolant consume flow (which is the common case for weapons).
 */
internal fun heatGenerationPerSecond(item: JSONObject): Double {
    val weapon = item.obj("weapon")
    val connection = weapon.obj("connection")
    val online = connection.number("heatRateOnline") ?: 0.0
    val firing = weapon.objects("fireActions").sumOf { action ->
        val heatPerShot = action.number("heatPerShot") ?: 0.0
        val fireRate = action.number("fireRate") ?: 0.0
        val pellets = (action.number("pelletCount") ?: 1.0).coerceAtLeast(1.0)
        if (heatPerShot > 0.0 && fireRate > 0.0) heatPerShot * fireRate / 60.0 * pellets else 0.0
    }
    return (online + firing).coerceAtLeast(0.0)
}

/** Weapon barrel heat is not ship coolant. Erkul's coolant model uses
 * generator load plus the powered shield/radar/life-support/quantum flows. */
internal fun erkulPowerDraw(active: List<ErkulSlot>, allocation: PowerAllocation): Double =
    allocation.segments.filterKeys { it != "weapons" }.values.sum() +
        min(allocation.supplied("weapons").toDouble(), active.filter { it.item!!.optString("type") == "WeaponGun" }
            .sumOf { resourceUnits(it.item!!, false, "Power") })

internal fun erkulCoolingDemand(active: List<ErkulSlot>, allocation: PowerAllocation): Double =
    erkulPowerDraw(active, allocation) + active.filter {
        it.item!!.optString("type") in setOf("Shield", "Radar", "LifeSupportGenerator", "QuantumDrive")
    }.sumOf { slot ->
        resourceUnits(slot.item!!, false, "Power") * powerOutputRatio(slot.item, allocation.supplied(slot.path))
    }

internal data class ErkulSignatures(
    val infrared: Double, val electromagnetic: Double, val crossSectionZ: Double,
    val largestAxis: String, val largestSection: Double,
)

internal fun erkulSignatures(ship: JSONObject, active: List<ErkulSlot>, allocation: PowerAllocation,
    cooling: Double, coolingUsed: Double): ErkulSignatures {
    val armor = active.firstOrNull { it.item!!.has("armor") }?.item?.obj("armor") ?: JSONObject()
    fun nominal(item: JSONObject, axis: String) = onlineResource(item).obj("signature").obj(axis).number("nominal") ?: 0.0
    val heatRatio = if (cooling > 0) (coolingUsed / cooling).coerceIn(0.0, 1.0) else 1.0
    val infrared = active.filter { it.item!!.optString("type") == "Cooler" }.sumOf {
        nominal(it.item!!, "ir") * powerOutputRatio(it.item, allocation.supplied(it.path))
    } * heatRatio * (armor.number("signalInfrared") ?: 1.0)
    val plants = active.filter { it.item!!.optString("type") == "PowerPlant" && !it.path.substringAfterLast('/').contains("batter",true) }
    val load = if (allocation.capacity > 0) (erkulPowerDraw(active, allocation) / allocation.capacity).coerceIn(0.0, 1.0) else 0.0
    val plantSegments = if (plants.isEmpty()) 0.0 else floor(allocation.capacity * load + .5) / plants.size
    val weaponBlocks = allocation.consumers.firstOrNull { it.path == "weapons" }?.maximum?.toDouble() ?: 1.0
    val electromagnetic = active.sumOf { slot ->
        val item = slot.item!!
        val ratio = when (item.optString("type")) {
            "PowerPlant" -> if (slot in plants) load * powerRangeModifier(item, plantSegments) else 0.0
            "WeaponGun" -> allocation.supplied("weapons") / weaponBlocks * powerRangeModifier(item, allocation.supplied("weapons").toDouble())
            else -> if (resourceUnits(item, false, "Power") > 0) powerOutputRatio(item, allocation.supplied(slot.path)) else 0.0
        }
        nominal(item, "em") * ratio
    } * (armor.number("signalElectromagnetic") ?: 1.0)
    val section = ship.obj("vehicle").obj("crossSection")
    val multiplier = armor.number("signalCrossSection") ?: 1.0
    fun area(axis: String) = (section.number(axis) ?: 0.0) * multiplier
    val axis = listOf("x","y","z").maxBy(::area)
    return ErkulSignatures(infrared, electromagnetic, area("z"), axis.uppercase(), area(axis))
}

/** Coolant generated by a powered convert flow, in Erkul's rating units. */
internal fun coolingGenerationPerSecond(item: JSONObject, powerRatio: Double): Double {
    if (powerRatio <= 0.0) return 0.0
    val generated = resourceUnits(item, output = true, resource = "Coolant")
    return generated * powerRatio
}

internal fun calculateErkulMetrics(
    ship: JSONObject, slots: List<ErkulSlot>, draft: JSONObject,
    allocation: PowerAllocation = allocateErkulPower(ship, slots, draft),
): ErkulMetrics {
    val active = activeErkulSlots(slots, draft)
    val capacitor = shipCapacitor(active)
    val weapons = active.filter { it.item!!.optString("type") == "WeaponGun" && draft.optString("flightMode") != "NAV" }
    // The rendered capacity follows Erkul's multi-generator distribution
    // model, rather than summing the raw output of every generator.
    val power = allocation.capacity.toDouble()
    val fixedPool = ship.obj("vehicle").obj("powerPools").objects("pools")
        .firstOrNull { it.optString("itemType") == "WeaponGun" }?.number("poolSize") ?: 0.0
    // Only the interaction blocks are integer pips. Capacitor charging uses
    // fractional power consumption before rounding the ammunition count.
    val demand = weapons.sumOf { resourceUnits(it.item!!, false, "Power") }
    val pool = allocation.supplied("weapons").toDouble()
    val ratio = if (demand <= 0 || fixedPool <= 0) 1.0 else min(1.0, pool / demand)
    val cooling = active.sumOf { slot ->
        val item = slot.item!!
        val itemRatio = if (item.optString("type") == "WeaponGun") ratio
        else powerOutputRatio(item, allocation.supplied(slot.path))
        coolingGenerationPerSecond(item, itemRatio)
    }
    val coolingUsed = erkulCoolingDemand(active, allocation)
    val quantumItem = active.firstOrNull { it.item!!.has("qdrive") }?.item
    val quantum = quantumItem?.obj("qdrive")
    val fuel = ship.obj("precomputed").obj("fuel").number("quantumCapacity")
    val burn = quantumItem?.let(::quantumFuelPerGm)
    val nav = draft.optString("flightMode") == "NAV"
    val factorySlots = if (draft.obj("overrides").length() > 0) resolveErkulSlots(ship, null, JSONObject()) else slots
    val guns = if (ratio <= 0) emptyMap() else weapons.associate { slot ->
        slot.path to gunOutput(slot.item!!, draft.optString("gimbalMode") == "GIMBAL", ratio, capacitor)
    }
    // Shield reserves still contribute HP when the vehicle only powers the
    // first two emitters for regeneration. Explicit power-off removes the item.
    val shieldSlots = active.filter { !nav && it.item?.optString("type") == "Shield" }
    return ErkulMetrics(
        burst = guns.values.sumOf { it.burst },
        sustained = guns.values.sumOf { it.sustained },
        pilotBurst = weapons.filter { erkulWeaponLocation(it) == "pilot" }.sumOf { guns[it.path]?.burst ?: 0.0 },
        shield = shieldSlots.sumOf { it.item!!.obj("shield").number("maxShieldHealth") ?: 0.0 },
        shieldRegen = shieldSlots.sumOf { (it.item!!.obj("shield").number("maxShieldRegen") ?: 0.0) * powerOutputRatio(it.item, allocation.supplied(it.path)) },
        power = power,
        powerUsed = allocation.used.toDouble(),
        cooling = cooling,
        coolingUsed = coolingUsed,
        // Removed assemblies may have entire subtrees absent from the current slots.
        mass = (ship.obj("precomputed").number("massFixedKg") ?: 0.0) +
            slots.sumOf { it.item?.number("mass") ?: 0.0 } -
            factorySlots.sumOf { it.original?.number("mass") ?: 0.0 },
        quantumSpeed = quantum?.obj("params")?.number("driveSpeed"),
        quantumRange = if (fuel != null && burn != null && burn > 0) fuel / burn else null,
        weaponPool = fixedPool, weaponDemand = demand, guns = guns,
    )
}

/** Local comparison on the open version. Only the affected leaf guns change
 * while browsing, so there is no need to copy the vehicle JSON or run a
 * complete power and flight simulation for every line of the picker. */
internal class GunComparison(
    ship: JSONObject, slots: List<ErkulSlot>, private val draft: JSONObject,
) {
    private val supply = allocateErkulPower(ship, slots, draft)
    private val active = activeErkulSlots(slots, draft)
    private val capacitor = shipCapacitor(active)
    private val guns = active.filter { it.item?.optString("type") == "WeaponGun" }
    private val gimbal = draft.optString("gimbalMode") == "GIMBAL"
    private val limited = ship.obj("vehicle").obj("powerPools").objects("pools").any {
        it.optString("itemType") == "WeaponGun" && it.optString("kind") == "Fixed" && it.optInt("poolSize") > 0
    }
    private val pips = supply.supplied("weapons").takeIf { supply.consumers.any { c -> c.path == "weapons" } }
        ?: min(1, supply.capacity - supply.used)
    private val disabled = draft.strings("disabled")
    private val demand = guns.associate { it.path to resourceUnits(it.item!!, false, "Power") }
    private val byGun = guns.groupBy { it.item!!.optString("className") }
    val current = calculateErkulMetrics(ship, slots, draft, supply).sustained

    fun sustained(part: JSONObject, sockets: List<ErkulSlot>): Double {
        val replaced = sockets.filter { socket ->
            !socket.item?.optString("className").equals(part.optString("className"), true) &&
                disabled.none { it == "weapons" || socket.path.startsWith("$it/") }
        }
        if (replaced.isEmpty()) return current
        val paths = replaced.mapTo(hashSetOf()) { it.path }
        val units = demand.entries.sumOf { if (it.key in paths) 0.0 else it.value } +
            replaced.size * resourceUnits(part,false,"Power")
        val ratio = if (limited && units > 0.0) min(1.0, pips / units) else 1.0
        if (ratio == 0.0) return 0.0
        return byGun.values.sumOf { existing ->
            val n = existing.count { it.path !in paths }
            if (n == 0) 0.0 else n * gunOutput(existing.first().item!!,gimbal,ratio,capacitor).sustained
        } + replaced.size * gunOutput(part,gimbal,ratio,capacitor).sustained
    }
}
