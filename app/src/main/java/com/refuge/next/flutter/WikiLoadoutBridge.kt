package com.refuge.next.flutter

import com.refuge.next.data.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONObject

/** The Wiki uses UUIDs and versioned port compatibility. Its drafts stay independent of Erkul. */
internal class WikiLoadoutBridge(private val data: RefugeData) {
    private val drafts = ErkulLoadoutRepository.shared(data.context)
    private val lock = Mutex()
    private var lastShip: TerminalItem? = null

    suspend fun call(method: String, a: Args): Any = lock.withLock {
        val refreshShip = a["refresh"] == true && method != "erkul.component"
        val rows = if (refreshShip) data.terminal.refreshItems()
            else data.terminal.awaitCachedItems().ifEmpty { data.terminal.items() }
        val fleet = rows.filter { it.category == TerminalCategory.VEHICLES && it.className?.endsWith("_Display", true) != true }
        val key = a.string("ship")
        val selected = (if (key.isBlank()) fleet.firstOrNull() else fleet.firstOrNull {
            it.id == key || it.className.equals(key, true) || it.name.equals(key, true)
        }) ?: error("Wiki 未收录这艘船")
        val ship = lastShip?.takeIf { it.id == selected.id && it.sourceVersion == selected.sourceVersion && !refreshShip }
            ?: (if (selected.ports.isNotEmpty() && !refreshShip) selected else data.terminal.detail(selected)).also { lastShip = it }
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
                return@withLock mapOf("rows" to rows.filter { terminalPortAccepts(port,it,version) }.map { selection(it) })
            }
            "erkul.component" -> {
                val item = port?.let(::selectedPart) ?: error("该挂点没有组件")
                val catalog = drafts.equipmentCatalog("LIVE", a["refresh"] == true)
                val part = catalog?.part(item.id, item.className)
                val prices = drafts.prices(a["refresh"] == true)
                val sections = item.terminalSpecificationSections().map { section(it.title,it.rows) }
                return@withLock mapOf("name" to name(item), "originalName" to item.name, "className" to item.id,
                    "maker" to item.manufacturer, "size" to item.size, "description" to item.description,
                    "finderUrl" to erkulFinderUrl(part?.optString("className") ?: item.className),
                    "canReplace" to terminalPortCanEdit(port), "shopSections" to erkulPurchaseSections(
                        prices, part?.optString("ref") ?: item.id, "LIVE", catalog?.version),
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
        mapOf("source" to "Wiki", "ship" to ship.id, "name" to name(ship), "version" to version,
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
                "爆发 DPS" to stats.burstDps,"持续 DPS" to stats.sustainedDps,"质量 (kg)" to stats.massTotalKg,
                "SCM 速度 (m/s)" to stats.scmSpeed,"最高速度 (m/s)" to stats.maxSpeed,
                "供电" to stats.powerGeneration,"用电" to stats.powerUsage,"散热" to stats.coolingGeneration,
                "热负荷" to stats.coolingUsage).filter { it.second != null })))
    }
}
