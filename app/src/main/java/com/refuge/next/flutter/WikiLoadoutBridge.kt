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
        val rows = available.takeIf { list -> list.any { it.category == TerminalCategory.VEHICLES && it.sourceVersion != null } }
            ?: starter
        val fleet = rows.filter { it.category == TerminalCategory.VEHICLES && it.className?.endsWith("_Display", true) != true }
        val key = a.string("ship")
        val selected = (if (key.isBlank()) fleet.firstOrNull() else fleet.firstOrNull {
            it.id == key || it.className.equals(key, true) || it.name.equals(key, true)
        }) ?: fleet.firstOrNull()?.takeIf { a["allowDefaultShip"] == true } ?: error("Wiki 未收录这艘船")
        val cached = lastShip?.takeIf { it.id == selected.id && it.sourceVersion == selected.sourceVersion }
            ?: selected.takeIf { it.ports.isNotEmpty() }
            ?: starter.firstOrNull { it.id == selected.id && it.sourceVersion == selected.sourceVersion }
        val ship = if (cached != null && (!refreshShip || rows === starter)) cached else {
            val detail = data.terminal.detail(selected)
            if (detail.ports.isEmpty() && cached != null && detail.sourceVersion == cached.sourceVersion) cached else detail
        }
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
        val chinese = data.settings.load().let { it.translationEnabled && !it.english }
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
                return mapOf("rows" to rows.filter { terminalPortAccepts(port,it,version) }.map { selection(it) })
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
                    "maker" to detailed.manufacturer, "size" to detailed.size, "description" to detailed.description,
                    "finderUrl" to erkulFinderUrl(detailed.className),
                    "canReplace" to terminalPortCanEdit(port), "shopSections" to equipmentPurchaseSections(
                        prices, detailed.id, "LIVE", if (part != null) catalog.version else detailed.sourceVersion, detailed.shops),
                    "sections" to if (part != null) listOf(section("Erkul  ${catalog.version}", erkulComponentRows(part))) + sections else sections)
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
        val stats = calculateTerminalPortPerformance(ship, draft.keys().asSequence().associateWith { key ->
            if (draft.isNull(key)) null else draft.getString(key)
        }, byId)
        val groups = mapOf(TerminalCategory.SHIP_COMPONENTS to "armament",TerminalCategory.SHIELDS to "shields",
            TerminalCategory.COOLERS to "coolers",TerminalCategory.POWER_PLANTS to "power",TerminalCategory.QUANTUM_DRIVES to "flight")
        return mapOf("source" to "Wiki", "ship" to ship.id, "className" to ship.className, "name" to name(ship), "version" to version,
            "photo" to ship.imageUrl,"manufacturer" to if (chinese) data.translation.translate(ship.manufacturer) else ship.manufacturer,
            "ships" to fleet.map { selection(it) },
            "plans" to drafts.savedPlans("WIKI",version,ship.id).map { option(it.first) },
            "slots" to ship.ports.filter(::terminalPortCanEdit).map { p ->
                val item = selectedPart(p)
                val kind = terminalPortCategory(p)
                val label = if (!chinese) p.name else listOfNotNull(
                    when { p.name.contains("left",true) -> "左侧"; p.name.contains("right",true) -> "右侧"; else -> null },
                    when(kind) {
                        TerminalCategory.SHIP_COMPONENTS -> "武器挂点"
                        TerminalCategory.SHIELDS -> "护盾发生器"
                        TerminalCategory.POWER_PLANTS -> "发电机"
                        TerminalCategory.COOLERS -> "冷却器"
                        TerminalCategory.QUANTUM_DRIVES -> "量子引擎"
                        else -> p.name
                    }).joinToString("  ")
                mapOf("id" to p.id, "label" to label, "item" to item?.id, "originalName" to item?.name, "alias" to item?.let { displayName(it.name,true,data.translation,true,it.className) }, "value" to item?.let(::name),
                    "size" to p.maxSize, "group" to (groups[terminalPortCategory(p)] ?: "other"))
            },
            "sections" to listOf(section("舰船性能", listOf("护盾 (HP)" to stats.shieldHp, "护盾恢复" to stats.shieldRegen,
                "驾驶员 DPS" to stats.pilotDps, "持续 DPS" to stats.sustainedDps,"质量 (kg)" to stats.massTotalKg,
                "SCM 速度 (m/s)" to stats.scmSpeed,"最高速度 (m/s)" to stats.maxSpeed,
                "供电" to stats.powerGeneration,"用电" to stats.powerUsage,"散热" to stats.coolingGeneration,
                "热负荷" to stats.coolingUsage).filter { it.second != null })))
    }
}
