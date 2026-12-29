package com.refuge.next.flutter

import com.refuge.next.data.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONObject
import java.util.Locale

internal class ErkulUiBridge(private val data: RefugeData) {
    private val repo = ErkulLoadoutRepository.shared(data.context)
    private val references = ShipReferenceCatalog.shared(data.context)
    private val draftLock = Mutex()
    private val history = LoadoutHistory()
    private val lastPicked = java.util.concurrent.ConcurrentHashMap<Pair<String?,String>,String>()


    suspend fun call(method: String, a: Args): Any {
        val branch = a.string("branch").ifEmpty { "LIVE" }
        require(branch in listOf("LIVE","PTU"))
        val owner = data.auth.currentAccountSnapshotKey()
        val key = owner to branch
        val requested = a.string("ship")
        val shipId = requested.ifEmpty { lastPicked[key].orEmpty() }
        val cat = if (method == "erkul.component") repo.equipmentCatalog(branch, a["refresh"] == true)
            ?: error("无法读取 Erkul 组件目录")
            else if (a["refresh"] == true) repo.catalog(branch, refresh = true, currentShip = shipId).also { check(!it.offline) { "无法连接 Erkul" } }
            else repo.cachedCatalog(branch) ?: repo.restoreCatalog(branch) ?: run {
                check(a["cacheOnly"] != true) { "Erkul 本地目录为空" }
                repo.catalog(branch)
            }
        if (method in setOf("erkul.options", "erkul.change", "erkul.shopping")) {
            check(a.string("knownRevision").let { it.isBlank() || it == cat.revision }) { "配装数据已更新，请刷新" }
        }
        val selectable = cat.ships.filterNot { isWikeloVehicle(it.itemName(), it.optString("className")) }
        val summary = (if (shipId.isEmpty()) selectable.firstOrNull() else cat.ships.firstOrNull {
            it.optString("ref").equals(shipId,true) || it.optString("className").equals(shipId,true) || it.itemName().equals(shipId,true)
        }) ?: cat.ships.singleOrNull { a.string("shipName").isNotBlank() && it.itemName().equals(a.string("shipName"), true) } ?: selectable.firstOrNull()?.takeIf { a["allowDefaultShip"] == true } ?: error("未找到该舰船")
        val id = summary.getString("className")
        val ship = repo.ship(cat,summary)
        val shipReference = references.cached().find(summary.itemName())
        val settings = data.settings.load()
        val chinese = settings.translationEnabled && !settings.english
        val wikiShip = data.terminal.cachedItems().firstOrNull {
            it.category == TerminalCategory.VEHICLES && it.id.equals(summary.optString("ref"), true)
        }
        fun name(item: JSONObject): String {
            val cls = item.optString("className")
            if (item.itemName() == cls && item.optString("type") == "MissileLauncher") {
                val torpedo = cls.contains("torpedo",true)
                return if (chinese) (if (torpedo) "鱼雷架" else "导弹架") else (if (torpedo) "Torpedo rack" else "Missile rack")
            }
            return displayName(item.itemName(), chinese, data.translation, gameItem = true, className = cls)
        }
        fun selection(i: JSONObject) = option(i.getString("className"),name(i)) + mapOf("originalName" to i.itemName(),
            "alias" to displayName(i.itemName(), true,data.translation,true,i.optString("className")),
            "subtitle" to i.optString("manufacturerName").takeIf(String::isNotBlank)
                ?.let { if (chinese) data.translation.translate(it) else it })
        val finderPrices = if (method == "erkul.component") repo.prices(refresh = a["cacheOnly"] != true) else null
        // Read the remote manifest and ship before locking the editable draft.
        val includeShips = method == "erkul.get" ||
            (method=="erkul.change" && (a.string("knownVersion")!=cat.version || a["keepShips"]!=true))
        val owned = if(!includeShips || owner == null) emptySet() else {
            val ships = data.hangar.awaitCachedInventory().flatMap { it.ownedShips() }
            if (owner != data.auth.currentAccountSnapshotKey()) emptySet() else
                ships.mapTo(hashSetOf()) { it.name.storeVehicleKey() }
        }
        val result = draftLock.withLock {
            check(owner==data.auth.currentAccountSnapshotKey()) { "账户已切换" }
            val build = a.int("slot").coerceIn(0,3)
            var draft = repo.loadDraft(branch,cat.version,id,build)
            val before = draft.toString()
            val scope = LoadoutHistory.Key(owner,branch,cat.revision,id,build)
            var slots = resolveErkulSlots(ship,cat,draft.obj("overrides"))
            if (method == "erkul.shopping") {
                check(branch == "LIVE" && sameEquipmentBuild(cat.version,a.string("knownVersion")) &&
                    sameEquipmentBuild(cat.version,data.market.minerals.getString("version"))) {
                    "配装与商店版本不同"
                }
                val original = resolveErkulSlots(ship,cat,JSONObject())
                return@withLock fittingNeeds(original,slots).associate { part ->
                    part.id to mapOf("name" to name(part.item), "quantity" to part.quantity)
                }
            }
            val path = a.string("path")
            val target = slots.find { it.path == path }
            val expansion = a["expansion"] as? Map<*, *> ?: emptyMap<String, Boolean>()
            fun localTargets(slot: ErkulSlot) = selectedSockets(slots, slot, draft, a["members"] as? List<*>, expansion)
            if (method == "erkul.component") {
                val part = checkNotNull(target?.item) { "该挂点没有安装组件" }
                return@withLock mapOf(
                    "id" to part.optString("ref"), "category" to erkulEquipmentCategory(part)?.name,
                    "name" to name(part), "originalName" to part.itemName(), "className" to part.optString("className"),
                    "description" to part.obj("i18n").optString("description"),
                    "blueprint" to (part.has("craftingBlueprint") && !part.isNull("craftingBlueprint")),
                    "finderUrl" to erkulFinderUrl(part.optString("className")),
                    "canReplace" to erkulSlotHasChoice(target, cat),
                    "size" to part.number("size")?.toInt(), "grade" to part.optString("grade"), "rating" to EquipmentRating.read(part)?.label(settings.english),
                    "shopSections" to erkulPurchaseSections(finderPrices, part.optString("ref"), branch, cat.version),
                    "sections" to listOf(section("Erkul", erkulComponentRows(part))),
                )
            }
            if (method == "erkul.options") {
                requireNotNull(target) { "挂点已变更" }
                val targets = localTargets(target)
                val simulation = if (draft.optString("flightMode") != "NAV" &&
                    (target.item ?: target.original)?.optString("type") == "WeaponGun")
                    GunComparison(ship,slots,draft) else null
                return@withLock mapOf("localCount" to targets.size, "rows" to cat.components.values.filter { part ->
                    targets.all { erkulSlotAccepts(it,part) }
                }.sortedBy { it.itemName() }.map {
                    val rating = EquipmentRating.read(it)
                    val compatible = matchingSockets(slots, target, it)
                    val metrics = moduleMetrics(it, settings.english)
                    val compared = if (simulation != null && it.optString("type") == "WeaponGun") {
                        val local = simulation.sustained(it, targets)
                        val all = if (compatible.size == targets.size) local else simulation.sustained(it, compatible)
                        listOf(mapOf("key" to "全舰持续 DPS", "name" to if (settings.english) "Ship" else "全舰持续",
                            "unit" to "DPS", "value" to local.display(), "bulk" to all.display(),
                            "baseline" to simulation.current.display())) + metrics.filter { m -> m["key"] == "射程" }
                    } else metrics
                    (selection(it) - "subtitle") + mapOf(
                        "compatible" to compatible.size,
                        "component" to true, "type" to it.optString("type"), "size" to it.number("size")?.toInt(),
                        "rating" to (rating?.label(settings.english) ?: armamentMark(it, settings.english)), "ratingTerms" to rating?.terms,
                        "metrics" to compared)
                })
            }
            if (method == "erkul.change") {
                check(a.string("knownVersion").let { it.isEmpty() || it==cat.version }) { "配装数据已更新，请刷新" }
                when (a.string("op")) {
                    "fold" -> Unit // Presentation only. No draft or history write.
                    "undo","redo" -> {
                        val next=history.target(scope,before,a.string("op")=="redo") ?: error("配装已变更，请刷新")
                        draft=JSONObject(next)
                    }
                    "equip","remove","stock","restoreSlot" -> {
                        requireNotNull(target) { "挂点已变更" }
                        val part = if (a.string("op") == "equip") {
                            cat.components[a.string("item").lowercase()] ?: error("未找到部件")
                        } else null
                        val local = localTargets(target)
                        val targets = if (part != null && a["all"] == true) {
                            val peers = matchingSockets(slots,target,part)
                            check(peers.size == a.int("count") && peers.containsAll(local)) { "挂点已变更，请重新选择" }
                            peers.filterNot { it.item?.optString("className").equals(part.optString("className"), true) }
                        } else local
                        if (targets.isNotEmpty()) draft = changeFitting(ship,slots,draft,targets,a.string("op"),part)
                    }
                    "reset" -> draft = JSONObject()
                    "save" -> { val name = a.string("name").trim(); require(name.isNotEmpty()); repo.savePlan(branch,cat.version,id,name,draft) }
                    "restore" -> draft = repo.savedPlans(branch,cat.version,id).firstOrNull { it.first == a.string("plan") }?.second ?: error("未找到方案")
                    "toggle" -> {
                        requireNotNull(target)
                        val disable = path !in draft.strings("disabled")
                        val affected = if (a["members"] == null) listOf(target) else localTargets(target)
                        for (socket in affected) draft = togglePowerSlot(draft, socket.path, disable)
                    }
                    "flightMode" -> {
                        val mode = a.string("value")
                        require(mode in setOf("SCM", "NAV"))
                        switchErkulFlightMode(draft, mode)
                    }
                    "gimbalMode" -> {
                        val mode = a.string("value")
                        require(mode in setOf("LOCK", "GIMBAL"))
                        draft.put("gimbalMode", mode)
                    }
                    "consumer" -> {
                        val allocation = allocateErkulPower(ship, slots, draft)
                        val member = allocation.consumers.single { it.path == path }
                        val remaining = allocation.capacity - allocation.used + allocation.supplied(path)
                        val value = a.int("value").coerceIn(0, minOf(member.maximum, remaining))
                        val next = JSONObject(allocation.segments)
                        next.put(path, if (value >= member.minimum) value else 0)
                        draft.put("powerSegments", next)
                    }
                    "autoPower" -> draft.remove("powerSegments")
                    "control" -> {
                        val allocation = allocateErkulPower(ship,slots,draft)
                        require(allocation.consumers.any { it.group == path })
                        draft = setPowerGroup(allocation,draft,path,(a["value"] as Number).toInt())
                    }
                    else -> error("未知的配装操作")
                }
                slots = resolveErkulSlots(ship,cat,draft.obj("overrides"))
            }
            val power = allocateErkulPower(ship,slots,draft)
            val m = calculateErkulMetrics(ship,slots,draft,power)
            fun metric(n: Double?) = n?.let { String.format(Locale.US,"%,.1f",it) }
            val active = activeErkulSlots(slots, draft)
            val capacitor = shipCapacitor(active)
            val disabled = draft.strings("disabled")
            val signatures = erkulSignatures(ship,active,power,m.cooling,m.coolingUsed)
            val modes = draft.optString("flightMode","SCM") to draft.optString("gimbalMode","LOCK")
            val weapons = active.filter { it.path in m.guns }
            val locations = mapOf("pilot" to "驾驶员", "mannedTurret" to "有人炮塔", "remoteOperator" to "遥控炮塔", "pdc" to "点防御")
            val hp = ship.obj("precomputed").obj("hp")
            val hullCounts = erkulHullPartCounts(ship)
            val controller = active.firstOrNull { it.item?.optString("type") == "FlightController" }
            val flight = ship.obj("precomputed").obj("flight")
            val flightParams = controller?.item?.obj("params") ?: JSONObject()
            val availableFlight = controller?.let { slot -> cat.components.values.filter {
                it.optString("type") == "FlightController" && erkulSlotAccepts(slot,it)
            }.sortedBy { it.itemName() }.map { selection(it) } }.orEmpty()
            val overrides = draft.obj("overrides")
            val computed = mapOf("version" to cat.version, "revision" to cat.revision, "branch" to branch, "offline" to cat.offline, "ship" to id, "name" to name(summary), "originalName" to summary.itemName(), "slot" to build,
                "photo" to (wikiShip?.imageUrl ?: shipReference?.images?.firstOrNull()),
                "manufacturer" to (wikiShip?.manufacturer ?: shipReference?.manufacturer ?: summary.optString("manufacturerName"))
                    .let { if (chinese) data.translation.translate(it) else it },
                "specs" to shipReference?.details?.filter { it.first in setOf("定位", "长 × 宽 × 高", "乘员") }?.map { (label, value) ->
                    when (label) {
                        "乘员" -> "乘员 $value 人"
                        "长 × 宽 × 高" -> "尺寸 $value"
                        else -> value
                    }
                },
                "burstDps" to metric(m.burst), "sustainedDps" to metric(m.sustained),
                "capacity" to power.capacity, "used" to power.used,
                "coolingRatio" to if (m.cooling > 0) m.coolingUsed / m.cooling else null,
                "shieldActive" to metric(m.shield), "regenActive" to metric(m.shieldRegen),
                "aim" to power.consumers.mapNotNull { c ->
                    val aim = c.item?.obj("radar")?.optJSONObject("aimAssist") ?: return@mapNotNull null
                    val high = aim.number("distanceMaxAssignment") ?: return@mapNotNull null
                    val low = aim.number("distanceMinAssignment") ?: 0.0
                    val amount = power.supplied(c.path)
                    val actual = if (amount == 0) 0.0 else low + (high-low).coerceAtLeast(0.0) * powerOutputRatio(c.item, amount)
                    mapOf("meters" to actual, "max" to high)
                }.maxByOrNull { it.getValue("meters") },

                "consumers" to power.consumers.map { member ->
                    mapOf("id" to member.path, "label" to member.group, "name" to member.item?.itemName(),
                        "max" to member.maximum, "threshold" to member.minimum,
                        "value" to power.supplied(member.path))
                },
                "slots" to fittingRows(slots, draft, expansion).map { row ->
                    val assembly = row.members
                    val s = assembly.firstOrNull { it.item != null } ?: assembly.first()
                    val mixed = missileRackKey(s) != null &&
                        assembly.any { it.item?.optString("className") != s.item?.optString("className") }
                    val isGun = s.item?.optString("type") == "WeaponGun"
                    mapOf("id" to s.path, "label" to erkulPortLabel(s, !settings.english),
                        "control" to erkulWeaponLocation(s), "editable" to assembly.all { erkulSlotHasChoice(it, cat) }, "removable" to assembly.all(::erkulSlotCanRemove),
                        "quantity" to assembly.size, "mixed" to mixed,
                        "foldKey" to row.foldKey, "expanded" to row.expanded,
                        "members" to if (assembly.size > 1) assembly.map { it.path } else null,
                        "positions" to if (row.foldKey != null) assembly.map { erkulPortLabel(it,!settings.english) } else null,
                        "changed" to assembly.any { overrides.has(it.path) && it.item !== it.original }, "depth" to s.depth,
                        "metrics" to s.item?.let { part ->
                            if (!isGun) moduleMetrics(part, settings.english)
                            else moduleMetrics(part, settings.english,
                                assembly.sumOf { m.guns[it.path]?.sustained ?: 0.0 })
                        },
                        "grade" to s.item?.optString("grade"),
                        "rating" to (EquipmentRating.read(s.item)?.label(settings.english) ?: armamentMark(s.item, settings.english)),
                        "ratingTerms" to EquipmentRating.read(s.item)?.terms,
                        "powerable" to (s.item?.let { item -> item.has("resource") && item.optString("type") in
                            setOf("WeaponGun","Shield","QuantumDrive","PowerPlant","Radar","Cooler","LifeSupportGenerator") } == true), "originalName" to s.item?.itemName(), "alias" to s.item?.let { displayName(it.itemName(), true,data.translation,true,it.optString("className")) }, "value" to (s.item?.let(::name) ?: "未安装"),
                        "item" to s.item?.optString("className"), "size" to (s.item?.number("size") ?: s.port.number("maxSize"))?.toInt(),
                        "type" to (s.item?.optString("type") ?: s.port.objects("accepts").firstOrNull()?.optString("type")),
                        "location" to if (s.item?.optString("type") == "WeaponGun") locations[erkulWeaponLocation(s)] else null,
                        "group" to equipmentGroup(s), "enabled" to disabled.none { s.path == it || s.path.startsWith("$it/") },
                        "parentDisabled" to disabled.any { s.path.startsWith("$it/") })
                },
                "flightMode" to modes.first, "gimbalMode" to modes.second,
                "signatures" to listOf(
                    mapOf("name" to "红外", "icon" to "infra_red", "value" to metric(signatures.infrared)),
                    mapOf("name" to "电磁", "icon" to "electromagnetic", "value" to metric(signatures.electromagnetic)),
                    mapOf("name" to "截面 ${signatures.largestAxis}", "icon" to "cross_section", "value" to metric(signatures.largestSection))),
                "flightController" to controller?.path, "flightOptions" to availableFlight,
                "flightItem" to controller?.item?.optString("className"),
                "weapons" to weapons.groupBy(::erkulWeaponLocation).map { (location, group) ->
                    val parts = group.map { m.guns.getValue(it.path) }
                    val alphas = parts.mapNotNull { it.alpha }
                    mapOf("name" to (locations[location] ?: location), "count" to parts.size,
                        "alpha" to metric(alphas.takeIf { it.size == parts.size }?.sum()),
                        "sustained" to metric(parts.sumOf { it.sustained }),
                        "burst" to metric(parts.sumOf { it.burst }))
                },
                "plans" to repo.savedPlans(branch,cat.version,id).map { option(it.first) },
                "controls" to groupedPowerColumns(power),
                "sections" to listOf(section("武器与防护",listOf("爆发 DPS" to metric(m.burst), "持续 DPS" to metric(m.sustained),
                    "驾驶员 DPS" to metric(m.pilotBurst), "护盾" to metric(m.shield), "护盾恢复" to metric(m.shieldRegen))),
                    section("能源与航行",listOf("供电" to metric(m.power),"用电" to metric(m.powerUsed),"散热" to metric(m.cooling),
                        "热负荷" to metric(m.coolingUsed),"质量 (kg)" to metric(m.mass),"量子速度 (km/s)" to metric(m.quantumSpeed?.div(1000)),"量子航程 (Gm)" to metric(m.quantumRange))),
                    section("武器电容",buildList {
                        add("电容池 (格)" to metric(m.weaponPool))
                        add("需电 (格)" to metric(m.weaponDemand))
                        add("供电 (格)" to power.supplied("weapons"))
                        if (capacitor.capacity != 1.0) add("能量弹容" to "×${capacitor.capacity.display()}")
                        if (capacitor.recharge != 1.0) add("弹容恢复" to "×${capacitor.recharge.display()}")
                    }),
                    section("船体",buildList {
                        add("总耐久 (HP)" to metric(hp.number("total")))
                        for ((key,name) in listOf("vital" to "关键部件","secondary" to "次要部件","breakable" to "可破坏部件","subpart" to "子部件")) {
                            hp.number(key)?.let { add(name to "${hullCounts[key] ?: 0} 件  ${metric(it)} HP") }
                        }
                    }),
                    section("飞行",listOf("SCM 速度 (m/s)" to metric(flightParams.number("scmSpeed") ?: flight.number("scmSpeed")),
                        "前向加力 (m/s)" to metric(flightParams.number("boostSpeedForward") ?: flight.number("boostSpeedForward")),
                        "NAV 速度 (m/s)" to metric(flightParams.number("maxSpeed") ?: flight.number("maxSpeed")),
                        "俯仰 (°/s)" to metric(flightParams.obj("maxAngularVelocity").number("x") ?: flight.number("pitch")),
                        "偏航 (°/s)" to metric(flightParams.obj("maxAngularVelocity").number("z") ?: flight.number("yaw")),
                        "滚转 (°/s)" to metric(flightParams.obj("maxAngularVelocity").number("y") ?: flight.number("roll"))))
                ) + defensiveSections(ship, active, power))
            check(owner==data.auth.currentAccountSnapshotKey()) { "账户已切换" }
            val after=draft.toString()
            if (method == "erkul.change" && before!=after) {
                repo.saveDraft(branch,cat.version,id,build,draft)
                history.record(scope,before,after,a.string("op"))
            }
            if(method=="erkul.get" && a["remember"]==true && requested.isNotEmpty())lastPicked[key]=id
            val stack=history.view(scope,after)
            val options = if (!includeShips) emptyMap() else {
                val labels = selectable.groupingBy { it.itemName().storeVehicleKey() }.eachCount()
                fun inHangar(v:JSONObject):Boolean {
                    val model=v.itemName().storeVehicleKey()
                    return model in owned && labels[model]==1
                }
                val ships=selectable.map { v ->
                    val option=selection(v)
                    if(inHangar(v))option + mapOf("owned" to true, "subtitle" to
                        listOf(if(chinese) "机库中" else "In hangar",option["subtitle"]).filterNotNull().joinToString("  "))
                    else option
                }.sortedBy { it["owned"]!=true }
                mapOf("ships" to ships)
            }
            computed + options + mapOf("canUndo" to stack.undo, "canRedo" to stack.redo)
        }
        return result
    }
}

private fun equipmentGroup(slot: ErkulSlot): String = if (erkulWeaponLocation(slot) == "pdc") "pdc" else when (
    slot.rootItem?.optString("type") ?: slot.item?.optString("type") ?: slot.port.objects("accepts").firstOrNull()?.optString("type")
) {
    "WeaponGun", "Turret", "TurretBase", "WeaponMount" -> "armament"
    "Missile", "MissileLauncher", "GroundVehicleMissileLauncher", "Bomb", "BombLauncher" -> "ordnance"
    "MiningLaser", "WeaponMining", "TractorBeam", "MiningArm", "SalvageHead", "EMP", "QuantumInterdictionGenerator" -> "utility"
    "Shield" -> "shields"
    "PowerPlant" -> "power"
    "Cooler" -> "coolers"
    "QuantumDrive", "JumpDrive", "FlightController", "WheeledController", "Engine" -> "flight"
    "Radar" -> "radar"
    "LifeSupport", "LifeSupportGenerator" -> "life"
    else -> "other"
}

private fun Double.display(unit: String = "") = String.format(Locale.US, "%,.1f", this).removeSuffix(".0") + unit
private fun JSONObject.sumValues() = keys().asSequence().sumOf { number(it) ?: 0.0 }

private fun defensiveSections(ship: JSONObject, active: List<ErkulSlot>, power: PowerAllocation): List<Map<String,Any>> = buildList {
    val shields = active.filter { it.item?.has("shield") == true && power.supplied(it.path) > 0 }
    if (shields.isNotEmpty()) add(section("护盾防护",buildList {
        add("形状" to ship.optString("shield"))
        for ((field,label) in listOf("resistance" to "抗性","absorption" to "吸收")) {
            for ((key,kind) in listOf("physical" to "物理","energy" to "能量","distortion" to "畸变")) {
                val values = shields.mapNotNull { it.item!!.obj("shield").obj(field).obj(key).number("max") }.sorted()
                if (values.isNotEmpty()) {
                    val low = (100 * values.first()).display("%")
                    val high = (100 * values.last()).display("%")
                    add("$kind$label" to if (low == high) low else "$low–$high")
                }
            }
        }
    }))
    val armorItem = active.firstOrNull { it.item?.has("armor") == true }?.item
    if (armorItem != null) add(section("装甲",buildList {
        val armor = armorItem.obj("armor")
        add("装甲耐久" to armorItem.obj("health").number("hp")?.display(" HP"))
        for ((field,label) in listOf("deflectionValue" to "偏转","damageMultiplier" to "减伤","selfResistance" to "自身抗性")) {
            for ((key,type) in listOf("physical" to "物理","energy" to "能量")) {
                armor.obj(field).number(key)?.let { add("$type$label" to if (field == "deflectionValue") it.display() else ((1 - it)*100).display("%")) }
            }
        }
        for ((key,name) in listOf("signalElectromagnetic" to "电磁变化","signalInfrared" to "红外变化","signalCrossSection" to "截面变化")) {
            armor.number(key)?.let { add(name to ((it - 1)*100).display("%")) }
        }
    }))
    val ordnance = buildList<Pair<String,Any?>> {
        for ((name,type) in listOf("导弹总伤害" to "Missile","炸弹总伤害" to "Bomb")) {
            val items = active.mapNotNull { it.item }.filter { it.optString("type") == type }
            if (items.isNotEmpty()) add(name to items.sumOf { it.obj(type.lowercase(Locale.US)).obj("damage").sumValues() }.display())
        }
        for ((name,type) in listOf("诱饵" to "Decoy","噪声" to "Noise")) {
            val items = active.mapNotNull { it.item }.filter { it.optString("type") == "WeaponDefensive" && it.obj("i18n").optString("shortName").equals(type,true) }
            if (items.isNotEmpty()) add(name to items.sumOf { it.obj("ammo").optInt("maxCount") })
        }
    }
    if (ordnance.isNotEmpty()) add(section("弹药与对抗",ordnance))
}

internal fun erkulFinderUrl(className: String?): String? = className?.takeIf { it.isNotBlank() }?.let {
    "https://erkul.games/finder?item=" + java.net.URLEncoder.encode(it, "UTF-8")
}

private data class EquipmentQuote(
    val path: String, val shop: String, val location: String?, val price: Double, val attribution: String,
) {
    // Both sources must identify the outlet AND its locality before two quotes collapse.
    fun identity(): Triple<String, String, Double> {
        val place = location?.trim()?.lowercase().orEmpty()
        val outlet = shop.trim().lowercase()
        val canonical = if (place.isEmpty()) path.lowercase() else outlet.removeSuffix(" - $place")
        return Triple(place, canonical, price)
    }
}

internal fun erkulPurchaseSections(prices: JSONObject?, ref: String, branch: String, version: String?) =
    equipmentPurchaseSections(prices, ref, branch, version, emptyList())

internal fun equipmentPurchaseSections(prices: JSONObject?, ref: String, branch: String, version: String?, wiki: List<ComponentShop>): List<Map<String, Any>> {
    val quotes = mutableListOf<EquipmentQuote>()
    val finderBuild = prices?.obj("catalog")?.optString(branch)
    if (prices != null && sameEquipmentBuild(version, finderBuild) && ref.isNotBlank()) {
        val attribution = "Erkul Finder"
        val vendors = prices.obj("terminals")
        for (listing in prices.obj("items").objects(ref)) {
            val buy = listing.number("buy")?.takeIf { it > 0 } ?: continue
            val terminal = vendors.optJSONObject(listing.optInt("terminal").toString()) ?: continue
            fun place(key: String) = (terminal.opt(key) as? String)?.trim()?.takeIf(String::isNotEmpty)
            val shop = place("name") ?: continue
            val path = listOf("system", "planet", "moon", "city", "station", "outpost", "name").mapNotNull(::place).distinct()
            val nearest = listOf("outpost", "station", "city", "moon", "planet").firstNotNullOfOrNull(::place)
            quotes += EquipmentQuote(path.joinToString("  "), shop, nearest, buy, attribution)
        }
    }
    if (branch == "LIVE") for (shop in wiki) {
        if (!sameEquipmentBuild(shop.version,version) || shop.price <= 0) continue
        val path = listOfNotNull(shop.location, shop.terminal).distinct().joinToString("  ")
        quotes += EquipmentQuote(path, shop.terminal, shop.location, shop.price, "UEX")
    }
    if (quotes.isEmpty()) return emptyList()
    val rows = quotes.groupBy { it.identity().let { key -> key.first to key.second } }.values
        .map { matches -> matches.first() }.sortedBy { it.price }
    return listOf(section("购买地点",rows.map { it.path to it.price.display(" aUEC") }))
}

internal fun erkulComponentRows(item: JSONObject): List<Pair<String, String>> = buildList {
    fun value(label: String, obj: JSONObject, key: String, unit: String = "", scale: Double = 1.0) {
        obj.number(key)?.let { add(label to (it * scale).display(unit)) }
    }
    add("规格" to listOfNotNull(item.number("size")?.let { "S${it.toInt()}" },
        (item.opt("grade") as? String)?.takeIf { it.isNotBlank() },
        (item.obj("i18n").opt("class") as? String)?.takeIf { it.isNotBlank() }).joinToString("  "))
    item.optString("className").takeIf(String::isNotBlank)?.let { add("ClassName" to it) }
    item.optString("ref").takeIf(String::isNotBlank)?.let { add("UUID" to it) }
    value("质量", item, "mass", " kg")
    value("组件生命值", item.obj("health"), "hp", " HP")
    if (item.has("weapon")) {
        val weapon = item.obj("weapon"); val ammo = weapon.obj("ammo")
        add("单发伤害" to weaponAlphaMax(item)?.display().orEmpty())
        val fire = weapon.objects("fireActions").firstOrNull()
        for ((key, label) in listOf("physical" to "物理伤害", "energy" to "能量伤害", "distortion" to "畸变伤害"))
            value(label, ammo.obj("damage"), key)
        fire?.obj("spread")?.number("max")?.let { add("散布" to it.display("°")) }
        val pool = weapon.obj("regen").number("maxAmmoLoad")
        val rate = fire?.let { weaponRateHz(weapon) }
        if (pool != null && rate != null && rate > 0) add("持续射击" to (pool / rate).display(" s"))
        add("爆发 DPS" to weaponBurst(item).display())
        add("持续 DPS（额定）" to weaponSustained(item, 1.0).display())
        if (rate != null && rate > 0) add("射速" to (rate * 60).display(" RPM"))
        value("弹速", ammo, "speed", " m/s")
        val speed = ammo.number("speed"); val life = ammo.number("lifetime")
        if (speed != null && life != null) add("射程" to (speed * life).display(" m"))
        ammo.obj("penetration").number("base")?.let { add("穿透" to "${it} m") }
        value("弹量", ammo, "maxAmmoCount")
        value("电容弹量", weapon.obj("regen"), "maxAmmoLoad")
    }
    value("护盾容量", item.obj("shield"), "maxShieldHealth", " HP")
    value("护盾回复", item.obj("shield"), "maxShieldRegen", " HP/s")
    value("受击回复延迟", item.obj("shield"), "damagedRegenDelay", " s")
    value("击穿回复延迟", item.obj("shield"), "downedRegenDelay", " s")
    value("量子速度", item.obj("qdrive").obj("params"), "driveSpeed", " km/s", .001)
    if (item.has("qdrive")) quantumFuelPerGm(item)?.let { add("量子燃耗" to (it * 1000).display(" mSCU/Gm")) }
    if (item.has("missile")) {
        val missile = item.obj("missile")
        add("单枚伤害" to missile.obj("damage").sumValues().display())
        add("制导方式" to missile.obj("targeting").optString("trackingSignalType"))
        value("锁定时间", missile.obj("targeting"), "lockTime", " s")
        value("最小锁定距离", missile.obj("targeting"), "lockRangeMin", " m")
        value("最大锁定距离", missile.obj("targeting"), "lockRangeMax", " m")
        value("速度", missile.obj("gcs"), "linearSpeed", " m/s")
    }
    val power = resourceUnits(item, true, "Power", "powerSegment")
    if (power > 0) add("发电量" to power.display(" 格"))
    val cooling = resourceUnits(item, true, "Coolant")
    if (cooling > 0) add("冷却能力" to cooling.display(" /s"))
    value("瞄准辅助下限", item.obj("radar").obj("aimAssist"), "distanceMinAssignment", " m")
    value("瞄准辅助上限", item.obj("radar").obj("aimAssist"), "distanceMaxAssignment", " m")
}

internal fun groupedPowerColumns(power: PowerAllocation) =
    power.consumers.groupBy { it.group }.map { (group,items) ->
        val total = items.sumOf { power.supplied(it.path) }
        mapOf("id" to group, "label" to group, "threshold" to items.minOf { it.minimum },
            "steps" to items.map { it.minimum }, "members" to items.size,
            "max" to items.sumOf { it.maximum }, "value" to total)
    }

/** Stable columns for direct comparison. Units are shared by the header. */
internal fun armamentMark(item: JSONObject?, english: Boolean): String? {
    if (item?.optString("type") != "WeaponGun") return null
    return when (item.obj("weaponType").optString("class")) {
        "Laser", "Neutron", "Plasma", "Tachyon" -> if (english) "Energy" else "能量"
        "Ballistic", "Mass Driver" -> if (english) "Ballistic" else "实弹"
        "Distortion" -> if (english) "Distortion" else "畸变"
        else -> null
    }
}

internal fun moduleMetrics(item: JSONObject, english: Boolean, sustained: Double? = null): List<Map<String,String>> {
    val fields = when (item.optString("type")) {
        "WeaponGun" -> listOf("爆发 DPS","射程")
        "Shield" -> listOf("护盾容量","护盾回复")
        "Missile","Bomb" -> listOf("单枚伤害","制导方式")
        "QuantumDrive" -> listOf("量子速度","量子燃耗")
        "PowerPlant" -> listOf("发电量","组件生命值")
        "Cooler" -> listOf("冷却能力","组件生命值")
        "Radar" -> listOf("瞄准辅助上限","组件生命值")
        "FlightController" -> listOf("SCM")
        else -> return emptyList()
    }
    val stats = if (fields.first() == "SCM") mapOf("SCM" to item.obj("params").number("scmSpeed")?.display(" m/s"))
        else erkulComponentRows(item).toMap()
    return fields.mapNotNull { key ->
        val value = if (key == "爆发 DPS" && sustained != null) sustained.display()
            else stats[key]?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
        val name = when(key) {
            "爆发 DPS" -> if (sustained != null) (if (english) "Sust." else "持续") else "DPS"
            "发电量" -> if (english) "Power" else "发电"
            "冷却能力" -> if (english) "Cooling" else "冷却"
            "单枚伤害" -> if (english) "DMG" else "伤害"
            "瞄准辅助上限" -> if (english) "Aim" else "瞄准"
            "量子速度" -> if (english) "Speed" else "航速"
            "量子燃耗" -> if (english) "Fuel" else "油耗"
            "射程" -> if (english) "Range" else "射程"
            "护盾回复" -> if (english) "Regen" else "回复"
            "护盾容量" -> if (english) "Shield" else "盾容"
            "组件生命值" -> if (english) "Health" else "耐久"
            "制导方式" -> if (english) "Tracking" else "制导"
            else -> key
        }
        if (key == "制导方式") {
            val short = when (value.lowercase().filter(Char::isLetterOrDigit)) {
                "infrared", "ir" -> if (english) "IR" else "红外"
                "electromagnetic", "em" -> if (english) "EM" else "电磁"
                "crosssection", "cs" -> if (english) "CS" else "截面"
                else -> value
            }
            return@mapNotNull mapOf("key" to key, "name" to name, "value" to short, "unit" to "")
        }
        val unit = value.substringAfter(" ", "").let { if (it == "格" && english) "pips" else it }
        val dps = key == "爆发 DPS" && sustained != null
        mapOf("key" to if (dps) "持续 DPS" else key, "name" to name,
            "value" to value.substringBefore(" "), "unit" to if (dps) "DPS" else unit)
    }
}
