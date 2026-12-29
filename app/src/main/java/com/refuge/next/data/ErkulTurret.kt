package com.refuge.next.data

import org.json.JSONObject

/** A row represents the actual sockets it operates on. There is no synthetic
 * loadout: power, ammunition, fitting history and damage still see every slot. */
internal data class FittingRow(
    val members: List<ErkulSlot>,
    val foldKey: String? = null,
    val expanded: Boolean = false,
)

private val armamentTypes = setOf("WeaponGun", "TurretBase", "Turret", "WeaponMount")
private val stationWords = Regex("[_\\s]+")

/** Prefer the installed assembly's position to a chassis label. For example,
 * a rear socket may carry a turret whose model explicitly identifies its side. */
private fun foreAft(name: String): Int? {
    var other = false
    for (word in name.lowercase().split(stationWords)) {
        when (word) {
            "nose", "front", "frontleft", "frontright" -> return 0
            "back", "tail", "rear", "backleft", "backright", "reartop", "rearbottom" -> return 2
            "top", "bottom", "upper", "lower", "mid", "middle", "left", "right", "side",
            "topleft", "topright", "bottomleft", "bottomright" -> other = true
        }
    }
    return if (other) 1 else null
}

/** Keep children under their own root. Pilot hardpoints precede pilot-operated
 * remote turrets. Crew stations run from bow to stern with larger mounts first
 * within each position and station type. Equal keys retain catalog order. */
private data class FittingBranch(
    val rows: List<FittingRow>,
    val station: Int,
    val position: Int = 0,
    val remote: Boolean = false,
    val mount: Int = 0,
    val weapon: Int = 0,
)

private val branchOrder = compareBy<FittingBranch>({ it.station }, { it.position }, { it.remote })
    .thenByDescending { it.mount }.thenByDescending { it.weapon }

private fun fittingBranch(rows: List<FittingRow>): FittingBranch {
    val slot = rows.first().members.first()
    val item = slot.item ?: slot.original
    val type = item?.optString("type") ?: slot.port.objects("accepts").firstOrNull()?.optString("type")
    if (type !in armamentTypes) return FittingBranch(rows, 4)
    val control = erkulWeaponLocation(slot)
    if (control == "pdc") return FittingBranch(rows, 3)
    if (control == "pilot") {
        val remote = item?.optJSONObject("motion")?.optBoolean("remote") == true ||
            slot.item == null && slot.port.objects("accepts").any { "BallTurret" in it.strings("subTypes") }
        return FittingBranch(rows, if (remote) 1 else 0)
    }
    val position = foreAft(item?.optString("className").orEmpty())
        ?: foreAft(slot.port.optString("name").ifBlank { slot.path.substringBefore('/') }) ?: 1
    val size = if (type == "WeaponGun") 0 else item?.optInt("size") ?: slot.port.optInt("maxSize")
    val largest = rows.maxOf { row ->
        val part = row.members.first().item
        if (part?.optString("type") == "WeaponGun") part.optInt("size") else 0
    }
    return FittingBranch(rows, 2, position, control != "mannedTurret", size, largest)
}

private val foldingParts = setOf(
    "Turret", "TurretBase", "WeaponMount", "WeaponGun", "MissileLauncher",
    "GroundVehicleMissileLauncher", "BombLauncher", "EMP", "QuantumInterdictionGenerator",
    "MiningLaser", "MiningArm", "TractorBeam", "SalvageHead", "SalvageModifier",
)

/** Intern identical subtrees bottom up. Mirrored gimbals use distinct class IDs
 * and different travel limits. Their model name, speed, sockets, installed guns
 * and controls determine whether the assembly can be edited together. */
internal fun fittingRows(
    slots: List<ErkulSlot>, draft: JSONObject, expansion: Map<*, *> = emptyMap<String, Boolean>(),
): List<FittingRow> {
    val disabled = draft.strings("disabled").toSet()
    val rows = slots.filter { it.item != null || erkulSlotCanEdit(it) && it.port.objects("accepts").isNotEmpty() }
        .groupBy { missileRackKey(it) ?: it.path }.values
    val children = rows.groupBy { it.first().path.substringBeforeLast('/', "") }
    val symbols = mutableMapOf<List<Any?>, Int>()
    val code = mutableMapOf<String, Int>()
    fun symbol(row: List<ErkulSlot>): Int = code.getValue(row.first().path)
    for (row in rows.reversed()) {
        val slot = row.first()
        val part = slot.item ?: slot.original
        val type = part?.optString("type")
        val motion = part?.optJSONObject("motion")
        val isMount = type == "TurretBase" || type == "WeaponMount" || type == "Turret"
        val key = if (type !in foldingParts && missileRackKey(slot) == null) {
            // Generators, shields, drives, coolers etc. have individual allocation controls.
            listOf(slot.path)
        } else listOf(
            type, part?.optInt("size"), erkulWeaponLocation(slot), slot.item != null,
            if (isMount) part.itemName() else part?.optString("className"),
            motion?.optBoolean("remote"), motion?.obj("yaw")?.number("speed"), motion?.obj("pitch")?.number("speed"),
            slot.port.optInt("minSize"), slot.port.optInt("maxSize"),
            slot.port.objects("accepts").map { it.optString("type") to it.strings("subTypes").toSet() }.toSet(),
            slot.port.strings("requiredTags").toSet(), slot.port.strings("portTags").toSet(),
            slot.original?.strings("requiredTags")?.toSet(),
            if (isMount) null else erkulSlotCanEdit(slot),
            if (isMount) null else erkulSlotCanRemove(slot), slot.path in disabled,
            if (row.size > 1) row.map { it.item?.optString("className") } else null,
            children[slot.path].orEmpty().map(::symbol).sorted(),
        )
        code[slot.path] = symbols.getOrPut(key) { symbols.size }
    }
    val result = mutableListOf<FittingRow>()
    fun visit(parents: List<String>, inherited: String?) {
        val levels = parents.map { children[it].orEmpty().groupBy(::symbol) }
        val first = levels.first()
        val emitted = mutableSetOf<Int>()
        for (branch in children[parents.first()].orEmpty()) {
            val token = symbol(branch)
            val peers = first.getValue(token)
            val start = peers.first().first()
            val key = start.path.takeIf { peers.size > 1 }
            val armament = start.item?.optString("type") in armamentTypes
            val defaultOpen = start.depth == 0 && armament && erkulWeaponLocation(start) != "pdc"
            val expanded = key != null && (expansion[key] as? Boolean ?: defaultOpen)
            if (!expanded && !emitted.add(token)) continue
            val ordinal = if (expanded) peers.indexOfFirst { it === branch } else 0
            val members = levels.flatMap { group ->
                val matches = group.getValue(token)
                if (expanded) matches[ordinal] else matches.flatten()
            }
            result += FittingRow(members, key ?: inherited, expanded)
            if (members.first().path in children) {
                visit(members.map { it.path }, if (expanded) inherited else key ?: inherited)
            }
        }
    }
    visit(listOf(""), null)
    return result.groupBy { it.members.first().path.substringBefore('/') }.values
        .map(::fittingBranch).sortedWith(branchOrder).flatMap { it.rows }
}

/** Reject a stale selection if a ship refresh or a separate edit split a group
 * while the picker was up. Never use arbitrary client-provided paths as targets. */
internal fun selectedSockets(
    slots: List<ErkulSlot>, selected: ErkulSlot, draft: JSONObject, requested: List<*>?,
    expansion: Map<*, *> = emptyMap<String, Boolean>(),
): List<ErkulSlot> {
    if (requested == null) return loadoutTargets(slots, selected)
    val row = fittingRows(slots, draft, expansion).singleOrNull { selected in it.members }
    check(row != null && row.members.map { it.path } == requested) { "挂点已变更，请重新选择" }
    return row.members
}
