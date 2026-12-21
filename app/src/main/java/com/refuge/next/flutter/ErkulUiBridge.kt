package com.refuge.next.flutter

import com.refuge.next.data.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONObject
import java.util.Locale

internal class ErkulUiBridge(private val data: RefugeData) {
    private val wiki by lazy { WikiLoadoutBridge(data) }
    private val repo = ErkulLoadoutRepository.shared(data.context)
    private val references = ShipReferenceCatalog.shared(data.context)
    private val draftLock = Mutex()
    private var stockShip: Triple<String,String,String>? = null
    private var stockMetrics: ErkulMetrics? = null
    suspend fun call(method: String, a: Args): Any {
        if (a["source"] == "Wiki") return wiki.call(method,a)
        val branch = a.string("branch").ifEmpty { "LIVE" }
        require(branch in listOf("LIVE","PTU"))
        val cat = if (method == "erkul.component") repo.equipmentCatalog(branch, a["refresh"] == true)
            ?: error("无法读取 Erkul 组件目录")
            else if (a["refresh"] == true) repo.catalog(branch, refresh = true).also { check(!it.offline) { "无法连接 Erkul" } }
            else repo.cachedCatalog(branch) ?: repo.restoreCatalog(branch) ?: run {
                check(a["cacheOnly"] != true) { "Erkul 本地目录为空" }
                repo.catalog(branch)
            }
        val shipId = a.string("ship")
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
        fun name(item: JSONObject) = displayName(item.itemName(), chinese, data.translation, gameItem = true, className = item.optString("className"))
        fun selection(i: JSONObject) = option(i.getString("className"),name(i)) + mapOf("originalName" to i.itemName(),
            "alias" to displayName(i.itemName(), true,data.translation,true,i.optString("className")),
            "subtitle" to i.optString("manufacturerName").takeIf(String::isNotBlank)
                ?.let { if (chinese) data.translation.translate(it) else it })
        val finderPrices = if (method == "erkul.component") repo.prices(refresh = a["cacheOnly"] != true) else null
        // Read the remote manifest and ship before locking the editable draft.
        val result = draftLock.withLock {
            val build = a.int("slot").coerceIn(0,3)
            var draft = repo.loadDraft(branch,cat.version,id,build)
            var slots = resolveErkulSlots(ship,cat,draft.obj("overrides"))
            val path = a.string("path")
            val target = slots.find { it.path == path }
            if (method == "erkul.component") {
                val part = checkNotNull(target?.item) { "该挂点没有安装组件" }
                return@withLock mapOf(
                    "id" to part.optString("ref"), "category" to erkulEquipmentCategory(part)?.name,
                    "name" to name(part), "originalName" to part.itemName(), "className" to part.optString("className"),
                    "description" to part.obj("i18n").optString("description"),
                    "blueprint" to (part.has("craftingBlueprint") && !part.isNull("craftingBlueprint")),
                    "finderUrl" to erkulFinderUrl(part.optString("className")),
                    "canReplace" to erkulSlotCanEdit(target),
                    "size" to part.number("size")?.toInt(), "grade" to part.optString("grade"), "rating" to EquipmentRating.read(part)?.label(settings.english),
                    "shopSections" to erkulPurchaseSections(finderPrices, part.optString("ref"), branch, cat.version),
                    "sections" to listOf(section("Erkul", erkulComponentRows(part))),
                )
            }
            if (method == "erkul.options") {
                requireNotNull(target) { "挂点已变更" }
                return@withLock mapOf("rows" to cat.components.values.filter { erkulSlotAccepts(target,it) }.sortedBy { it.itemName() }.map {
                    val rating = EquipmentRating.read(it)
                    (selection(it) - "subtitle") + mapOf(
                        "component" to true, "size" to it.number("size")?.toInt(),
                        "rating" to rating?.label(settings.english), "ratingTerms" to rating?.terms,
                        "metrics" to moduleMetrics(it, settings.english))
                })
            }
            if (method == "erkul.change") {
                when (a.string("op")) {
                    "equip","remove","stock","restoreSlot" -> {
                        requireNotNull(target) { "挂点已变更" }
                        val overrides = draft.obj("overrides")
                        if (a.string("op") == "remove") require(erkulSlotCanRemove(target)) { "该挂点不可替换" }
                        // Retire stale child choices and power state with the old assembly.
                        draft = togglePowerSlot(draft, path, false)
                        val allocations = draft.obj("allocationsByMode")
                        for (allocation in listOf(draft.obj("powerSegments"), allocations.obj("SCM"), allocations.obj("NAV"))) {
                            allocation.keys().asSequence().filter { it == path || it.startsWith("$path/") }
                                .toList().forEach(allocation::remove)
                        }
                        overrides.keys().asSequence().filter { it.startsWith(path+"/") }.toList().forEach(overrides::remove)
                        when (a.string("op")) {
                            "stock", "restoreSlot" -> overrides.remove(path)
                            "remove" -> overrides.put(path,"")
                            else -> {
                                val part = cat.components[a.string("item").lowercase()] ?: error("未找到部件")
                                require(erkulSlotAccepts(target,part)) { "部件与挂点不兼容" }
                                if (part.getString("className").equals(target.original?.optString("className"), true))
                                    overrides.remove(path)
                                else overrides.put(path,part.getString("className"))
                            }
                        }
                        draft.put("overrides",overrides)
                    }
                    "reset" -> draft = JSONObject()
                    "save" -> { val name = a.string("name").trim(); require(name.isNotEmpty()); repo.savePlan(branch,cat.version,id,name,draft) }
                    "restore" -> draft = repo.savedPlans(branch,cat.version,id).firstOrNull { it.first == a.string("plan") }?.second ?: error("未找到方案")
                    "toggle" -> { requireNotNull(target); draft = togglePowerSlot(draft,path,path !in draft.strings("disabled")) }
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
                repo.saveDraft(branch,cat.version,id,build,draft)
                slots = resolveErkulSlots(ship,cat,draft.obj("overrides"))
            }
            val m = calculateErkulMetrics(ship,slots,draft)
            val power = allocateErkulPower(ship,slots,draft)
            fun metric(n: Double?) = n?.let { String.format(Locale.US,"%,.1f",it) }
            val active = activeErkulSlots(slots, draft)
            val disabled = draft.strings("disabled")
            val signatures = erkulSignatures(ship,active,power,m.cooling,m.coolingUsed)
            val stockKey = Triple(branch,cat.version,id)
            val reference = stockMetrics?.takeIf { stockShip == stockKey && a["refresh"] != true }
                ?: calculateErkulMetrics(ship, resolveErkulSlots(ship,cat,JSONObject()), JSONObject()).also {
                    stockShip = stockKey
                    stockMetrics = it
                }
            val modes = draft.optString("flightMode","SCM") to draft.optString("gimbalMode","LOCK")
            val weapons = active.filter { it.item?.optString("type") == "WeaponGun" && modes.first != "NAV" }
            val ratio = if (m.weaponDemand > 0.0) (power.supplied("weapons") / m.weaponDemand).coerceIn(0.0,1.0) else 1.0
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
            mapOf("version" to cat.version,"branch" to branch, "offline" to cat.offline, "ship" to id, "name" to name(summary), "originalName" to summary.itemName(), "slot" to build,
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
                "ships" to selectable.map { selection(it) },
                "slots" to slots.filter { it.item != null || erkulSlotCanEdit(it) && it.port.objects("accepts").isNotEmpty() }.map { s ->
                    mapOf("id" to s.path, "label" to erkulPortLabel(s, !settings.english),
                        "editable" to erkulSlotCanEdit(s), "removable" to erkulSlotCanRemove(s),
                        "changed" to overrides.has(s.path), "depth" to s.depth,
                        "metrics" to s.item?.let { moduleMetrics(it, settings.english) },
                        "grade" to s.item?.optString("grade"),
                        "rating" to EquipmentRating.read(s.item)?.label(settings.english),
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
                    mapOf("name" to "截面 Z", "icon" to "cross_section", "value" to metric(signatures.crossSectionZ))),
                "flightController" to controller?.path, "flightOptions" to availableFlight,
                "flightItem" to controller?.item?.optString("className"),
                "weapons" to weapons.groupBy(::erkulWeaponLocation).map { (location, group) ->
                    val parts = group.map { weaponForMode(it.item!!,draft) }
                    val alphas = parts.mapNotNull(::weaponAlphaMax)
                    mapOf("name" to (locations[location] ?: location), "count" to parts.size,
                        "alpha" to metric(alphas.takeIf { it.size == parts.size }?.sum()),
                        "sustained" to metric(parts.sumOf { weaponSustained(it,ratio) }),
                        "burst" to metric(parts.sumOf(::weaponBurst)))
                },
                "stock" to listOf(
                    section("原厂火力与防护",listOf("爆发 DPS" to metric(reference.burst),"持续 DPS" to metric(reference.sustained),
                        "驾驶员 DPS" to metric(reference.pilotBurst),"护盾" to metric(reference.shield),"护盾恢复" to metric(reference.shieldRegen))),
                    section("原厂能源与航行",listOf("供电" to metric(reference.power),"用电" to metric(reference.powerUsed),
                        "散热" to metric(reference.cooling),"热负荷" to metric(reference.coolingUsed),"质量 (kg)" to metric(reference.mass),
                        "量子速度 (km/s)" to metric(reference.quantumSpeed?.div(1000)),"量子航程 (Gm)" to metric(reference.quantumRange)))),
                "plans" to repo.savedPlans(branch,cat.version,id).map { option(it.first) },
                "controls" to groupedPowerColumns(power),
                "sections" to listOf(section("武器与防护",listOf("爆发 DPS" to metric(m.burst), "持续 DPS" to metric(m.sustained),
                    "驾驶员 DPS" to metric(m.pilotBurst), "护盾" to metric(m.shield), "护盾恢复" to metric(m.shieldRegen))),
                    section("能源与航行",listOf("供电" to metric(m.power),"用电" to metric(m.powerUsed),"散热" to metric(m.cooling),
                        "热负荷" to metric(m.coolingUsed),"质量 (kg)" to metric(m.mass),"量子速度 (km/s)" to metric(m.quantumSpeed?.div(1000)),"量子航程 (Gm)" to metric(m.quantumRange))),
                    section("武器电容",listOf("电容池 (格)" to metric(m.weaponPool),"需电 (格)" to metric(m.weaponDemand),"供电 (格)" to power.supplied("weapons"))),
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
        }
        if (method != "erkul.component" || branch != "LIVE") return result
        val ref = result["id"] as? String ?: return result
        val category = TerminalCategory.entries.find { it.name == result["category"] } ?: return result
        val known = data.terminal.awaitCachedItems().singleOrNull { it.id.equals(ref, true) && it.category == category }
        val item = known ?: TerminalItem(ref, result["originalName"].toString(), "", category, emptyList(), "—", "—", "", className = result["className"] as? String)
        val detailed = if (a["refresh"] == true) data.terminal.detail(item) else item
        if (cat.referenceEquipment(detailed) == null) return result
        val wikiSections = detailed.componentWikiSections()
        return result + mapOf(
            "sections" to (result["sections"] as List<*>) + wikiSections,
            "shopSections" to equipmentPurchaseSections(finderPrices, ref, branch, cat.version, detailed.shops),
        )
    }
}

private fun equipmentGroup(slot: ErkulSlot): String = when (
    slot.rootItem?.optString("type") ?: slot.item?.optString("type") ?: slot.port.objects("accepts").firstOrNull()?.optString("type")
) {
    "WeaponGun", "Turret", "TurretBase", "WeaponMount" -> "armament"
    "Missile", "MissileLauncher", "GroundVehicleMissileLauncher", "Bomb", "BombLauncher" -> "ordnance"
    "Shield" -> "shields"
    "PowerPlant" -> "power"
    "Cooler" -> "coolers"
    "QuantumDrive", "JumpDrive", "FlightController", "Engine" -> "flight"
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

internal fun TerminalItem.componentWikiSections() = terminalSpecificationSections().map {
    section(it.title, it.rows)
}
    .ifEmpty {
        val p = performance ?: return@ifEmpty emptyList()
        val rows = listOf("质量 (kg)" to p.massKg, "护盾 (HP)" to p.shieldHp, "护盾恢复" to p.shieldRegen,
            "爆发 DPS" to p.burstDps, "持续 DPS" to p.sustainedDps, "供电" to p.powerGeneration, "散热" to p.coolingGeneration)
            .filter { it.second != null }
        if (rows.isEmpty()) emptyList() else listOf(section("Wiki", rows))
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
        if (!shop.version.contains("LIVE", true) || shop.price <= 0) continue
        val path = listOfNotNull(shop.location, shop.terminal).distinct().joinToString("  ")
        quotes += EquipmentQuote(path, shop.terminal, shop.location, shop.price, "UEX")
    }
    return quotes.sortedBy { it.price }.groupBy(EquipmentQuote::identity).values
        .groupBy { listings -> listings.map { it.attribution }.distinct().joinToString(" / ") }
        .map { (attribution, offers) ->
            section(attribution, offers.map { rows -> rows.first().let { it.path to it.price.display(" aUEC") } })
        }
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
        val rate = fire?.let(::fireRateHz)
        if (pool != null && rate != null && rate > 0) add("持续射击" to (pool / rate).display(" s"))
        add("爆发 DPS" to weaponBurst(item).display())
        add("持续 DPS（额定）" to weaponSustained(item, 1.0).display())
        value("射速", weapon.objects("fireActions").firstOrNull() ?: JSONObject(), "fireRate", " RPM")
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
internal fun moduleMetrics(item: JSONObject, english: Boolean): List<Map<String,String>> {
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
        val value = stats[key]?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
        val name = when(key) {
            "爆发 DPS" -> "DPS"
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
        val unit = value.substringAfter(" ", "").let { if (it == "格" && english) "pips" else it }
        mapOf("key" to key,"name" to name,"value" to value.substringBefore(" "),"unit" to unit)
    }
}
