package com.refuge.next.flutter

import com.refuge.next.data.*
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONObject

/** The Wiki uses UUIDs and versioned port compatibility. Its drafts stay independent of Erkul. */
internal class WikiLoadoutBridge(private val data: RefugeData) {
    private val drafts = ErkulLoadoutRepository.shared(data.context)
    private val lock = Mutex()
    @Volatile private var lastShip: TerminalItem? = null
    private val starter by lazy {
        data.context.assets.open("data/wiki_loadouts.json").bufferedReader().use {
            parseWikiLoadoutSample(JSONObject(it.readText()))
        }
    }

    suspend fun call(method: String, a: Args): Any {
        val refreshShip = a["refresh"] == true && method != "erkul.component"
        // Network revalidation must not hold the draft lock while the user is editing.
        val available = if (refreshShip) data.terminal.refreshItems() else data.terminal.awaitCachedItems()
        val liveFleet = available.filter { it.category == TerminalCategory.VEHICLES && !it.sourceVersion.isNullOrBlank() }
        val versions = liveFleet.mapNotNullTo(mutableSetOf()) { it.sourceVersion }
        val baseline = if (liveFleet.isEmpty()) starter else starter.filter { it.sourceVersion in versions }
        val fleet = (baseline + liveFleet).filter { !it.isWikeloEdition() && it.category == TerminalCategory.VEHICLES && it.className?.endsWith("_Display", true) != true }
            .associateBy { it.id }.values.toList()
        val key = a.string("ship")
        val selected = (if (key.isBlank()) fleet.firstOrNull() else fleet.firstOrNull {
            it.id == key || it.className.equals(key, true) || it.name.equals(key, true)
        }) ?: fleet.singleOrNull { it.name.equals(a.string("shipName").ifBlank { key.substringAfter('_').replace('_', ' ') }, true) } ?: fleet.firstOrNull()?.takeIf { a["allowDefaultShip"] == true } ?: error("Wiki 未收录这艘船")
        val cached = lastShip?.takeIf { it.id == selected.id && it.sourceVersion == selected.sourceVersion }
            ?: selected.takeIf { it.ports.isNotEmpty() }
            ?: starter.firstOrNull { it.id == selected.id && it.sourceVersion == selected.sourceVersion }
        val ship = if (cached != null && !refreshShip) cached else {
            val detail = data.terminal.detail(selected)
            if (detail.ports.isEmpty() && cached != null && detail.sourceVersion == cached.sourceVersion) cached else detail
        }
        val rows = wikiFittingDirectory(available, starter, ship.sourceVersion)
        lastShip = ship
        return if (method == "erkul.change") lock.withLock { render(method, a, rows, fleet, ship) }
            else render(method, a, rows, fleet, ship)
    }

    private suspend fun render(method: String, a: Args, rows: List<TerminalItem>, fleet: List<TerminalItem>, ship: TerminalItem): Any {
        val version = ship.sourceVersion ?: error("Wiki 未提供数据版本")
        val slot = a.int("slot")
        var draft = drafts.loadDraft("WIKI",version,ship.id,slot)
        val byId = rows.associateBy { it.id }
        val path = a.string("path")
        val port = ship.ports.firstOrNull { it.id == path }
        val settings = data.settings.load()
        val chinese = settings.translationEnabled && !settings.english
        fun rating(i: TerminalItem): EquipmentRating? {
            val part = (drafts.cachedCatalog("LIVE") ?: StockFittings.shared(data.context).catalog)
                .part(i.id, i.className)
            return EquipmentRating.read(part,i)
        }
        fun name(i: TerminalItem) = displayName(i.name, chinese, data.translation, gameItem = true, className = i.className)
        fun selection(i: TerminalItem) = option(i.id,name(i)) + mapOf("originalName" to i.name,
            "alias" to displayName(i.name, true,data.translation,true,i.className))
        fun selectedPart(p: TerminalPort): TerminalItem? {
            if (draft.has(p.id)) return byId[draft.optString(p.id)]
            return p.equippedItem ?: byId[p.equippedItemId]
        }
        when (method) {
            "erkul.options" -> {
                requireNotNull(port)
                return mapOf("rows" to rows.filter { terminalPortAccepts(port,it,version) }.sortedBy { name(it) }.map {
                    val part = (drafts.cachedCatalog("LIVE") ?: StockFittings.shared(data.context).catalog)
                        .referenceEquipment(it)
                    selection(it) + mapOf("component" to true, "ratingTerms" to rating(it)?.terms,
                        "size" to it.size, "rating" to rating(it)?.label(settings.english),
                        "metrics" to part?.let { component -> moduleMetrics(component,settings.english) })
                })
            }
            "erkul.component" -> {
                val item = port?.let(::selectedPart) ?: error("该挂点没有组件")
                val full = byId[item.id]?.takeIf { sameEquipmentBuild(it.sourceVersion, version) } ?: item
                val refresh = a["refresh"] == true
                val (detailed, catalog, prices) = coroutineScope {
                    val erkul = async { drafts.equipmentCatalog("LIVE", refresh) }
                    val shops = async { drafts.prices(refresh) }
                    val row = if (refresh) data.terminal.detail(full).takeIf {
                        it.id == full.id && it.category == full.category && sameEquipmentBuild(it.sourceVersion, version)
                    } ?: full else full
                    Triple(row, erkul.await(), shops.await())
                }
                val part = catalog?.referenceEquipment(detailed)
                val sections = detailed.componentWikiSections()
                return mapOf("id" to detailed.id, "category" to detailed.category.name, "name" to name(detailed),
                    "originalName" to detailed.name, "className" to detailed.className,
                    "blueprint" to (part?.has("craftingBlueprint") == true && !part.isNull("craftingBlueprint")),
                    "rating" to rating(detailed)?.label(settings.english), "size" to detailed.size, "description" to detailed.description,
                    "finderUrl" to erkulFinderUrl(detailed.className),
                    "canReplace" to terminalPortCanEdit(port), "shopSections" to equipmentPurchaseSections(
                        prices, detailed.id, "LIVE", if (part != null) catalog.version else detailed.sourceVersion, detailed.shops),
                    "sections" to if (part != null) listOf(section("Erkul", erkulComponentRows(part))) + sections else sections)
            }
            "erkul.change" -> {
                when (a.string("op")) {
                    "equip", "remove", "restoreSlot" -> {
                        require(port != null && terminalPortCanEdit(port)) { "该挂点不可替换" }
                        when (a.string("op")) {
                            "remove" -> draft.put(path, JSONObject.NULL)
                            "restoreSlot" -> draft.remove(path)
                            else -> {
                                val item = byId[a.string("item")] ?: error("组件已变更")
                                require(terminalPortAccepts(port,item,version)) { "组件与挂点不兼容" }
                                draft.put(path,item.id)
                            }
                        }
                    }
                    "reset" -> draft = JSONObject()
                    "save" -> drafts.savePlan("WIKI",version,ship.id,a.string("name"),draft)
                    "restore" -> draft = drafts.savedPlans("WIKI",version,ship.id).firstOrNull { it.first == a.string("plan") }?.second ?: error("找不到方案")
                    else -> error("此操作需要 Erkul 配装数据")
                }
                drafts.saveDraft("WIKI",version,ship.id,slot,draft)
            }
        }
        val overrides = draft.keys().asSequence().associateWith { key ->
            if (draft.isNull(key)) null else draft.getString(key)
        }
        val stats = calculateTerminalPortPerformance(ship, overrides, byId)
        val groups = mapOf(TerminalCategory.SHIP_COMPONENTS to "armament",TerminalCategory.SHIELDS to "shields",
            TerminalCategory.COOLERS to "coolers",TerminalCategory.POWER_PLANTS to "power",TerminalCategory.QUANTUM_DRIVES to "flight")
        return mapOf("source" to "Wiki", "ship" to ship.id, "className" to ship.className, "name" to name(ship), "originalName" to ship.name, "version" to version,
            "photo" to ship.imageUrl,"manufacturer" to if (chinese) data.translation.translate(ship.manufacturer) else ship.manufacturer,
            "ships" to fleet.map { selection(it) },
            "plans" to drafts.savedPlans("WIKI",version,ship.id).map { option(it.first) },
            "slots" to ship.ports.filter(::terminalPortCanEdit).map { p ->
                val item = selectedPart(p)
                val kind = terminalPortCategory(p)
                val inChinese = !settings.english
                val kindLabel = when(kind) {
                    TerminalCategory.SHIP_COMPONENTS -> if (inChinese) "武器挂点" else "Weapon mount"
                    TerminalCategory.SHIELDS -> if (inChinese) "护盾发生器" else "Shield generator"
                    TerminalCategory.POWER_PLANTS -> if (inChinese) "发电机" else "Power plant"
                    TerminalCategory.COOLERS -> if (inChinese) "冷却器" else "Cooler"
                    TerminalCategory.QUANTUM_DRIVES -> if (inChinese) "量子引擎" else "Quantum drive"
                    else -> p.name
                }
                val root = p.id.substringBefore("/")
                val mount = wikiMountPosition(root, inChinese)
                val childPosition = p.id.split('/').drop(1).mapNotNull { wikiMountPosition(it, inChinese) }.distinct().joinToString("  ")
                val label = listOfNotNull(mount, kindLabel).joinToString("  ")
                mapOf("id" to p.id, "label" to label, "mountLabel" to (mount ?: kindLabel), "location" to childPosition, "item" to item?.id, "originalName" to item?.name, "alias" to item?.let { displayName(it.name,true,data.translation,true,it.className) }, "value" to item?.let(::name),
                    "rating" to item?.let { rating(it)?.label(settings.english) },
                    "ratingTerms" to item?.let { rating(it)?.terms },
                    "size" to p.maxSize, "group" to (groups[terminalPortCategory(p)] ?: "other"))
            },
            "sections" to wikiPerformanceSections(stats, stock = false),
            "stock" to if (overrides.isEmpty()) emptyList() else wikiPerformanceSections(ship.performance ?: TerminalPerformance(), stock = true),
        )
    }
}

private fun wikiPerformanceSections(stats: TerminalPerformance, stock: Boolean) = listOf(
    section(if (stock) "原厂火力与防护" else "武器与防护", listOf(
        "驾驶员 DPS" to stats.pilotDps, "持续 DPS" to stats.sustainedDps,
        "护盾 (HP)" to stats.shieldHp, "护盾恢复" to stats.shieldRegen)),
    section(if (stock) "原厂能源与航行" else "能源与航行", listOf(
        "供电 (格)" to stats.powerGeneration, "用电" to stats.powerUsage, "散热" to stats.coolingGeneration,
        "热负荷" to stats.coolingUsage, "质量 (kg)" to stats.massTotalKg,
        "SCM 速度 (m/s)" to stats.scmSpeed, "最高速度 (m/s)" to stats.maxSpeed)),
).filter { (it["rows"] as List<*>).isNotEmpty() }
