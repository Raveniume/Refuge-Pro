@file:OptIn(zone.ien.hig.ExperimentalCupertinoApi::class)

package com.refuge.next.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.draw.clip
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import com.kyant.backdrop.backdrops.LayerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import com.refuge.next.data.*
import com.refuge.next.design.*
import com.refuge.next.material.*
import com.refuge.next.reference.ReferenceSearchField
import kotlinx.coroutines.CancellationException
import org.json.JSONObject
import java.util.Locale
import kotlin.math.min
import kotlin.math.roundToInt
import zone.ien.hig.MenuAction
import zone.ien.hig.MenuPickerAction

@Composable
internal fun NativeLoadoutScreen(
    backdrop: LayerBackdrop,
    palette: RefugePalette,
    isDark: Boolean,
    initialShipId: String? = null,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val repository = remember { ErkulLoadoutRepository.shared(context) }
    var branch by rememberSaveable { mutableStateOf("LIVE") }
    var catalog by remember { mutableStateOf(repository.cachedCatalog(branch)) }
    var shipId by rememberSaveable(initialShipId) {
        mutableStateOf(initialShipId ?: repository.cachedCatalog(branch)?.ships?.firstOrNull()?.optString("className").orEmpty())
    }
    var ship by remember { mutableStateOf(catalog?.let { repository.cachedShip(it, shipId) }) }
    var buildSlot by rememberSaveable { mutableIntStateOf(0) }
    var draft by remember { mutableStateOf(JSONObject()) }
    var busy by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var attempt by remember { mutableIntStateOf(0) }
    var picker by remember { mutableStateOf<String?>(null) }
    var menu by remember { mutableStateOf<String?>(null) }
    var planName by remember { mutableStateOf("") }
    var notice by remember { mutableStateOf<String?>(null) }
    var checkingVersion by remember { mutableStateOf(false) }
    var compare by rememberSaveable { mutableStateOf(false) }
    var showPerformance by rememberSaveable { mutableStateOf(false) }
    var componentInfo by remember { mutableStateOf<JSONObject?>(null) }
    var blueprintQuery by rememberSaveable { mutableStateOf<String?>(null) }
    var section by rememberSaveable { mutableIntStateOf(0) }
    var collapsedGroups by remember { mutableStateOf(setOf("other")) }
    var loadedShipId by remember { mutableStateOf(shipId) }

    fun normalizeShipIdentity(value: String?): String = value.orEmpty()
        .trim()
        .lowercase(Locale.ROOT)
        .replace('_', ' ')
        .replace('-', ' ')
        .replace(Regex("\\s+"), " ")

    fun JSONObject.matchesShipIdentity(identity: String?): Boolean {
        val key = normalizeShipIdentity(identity)
        if (key.isBlank()) return false
        val candidates = listOf(optString("className"), optString("name"), itemName())
        return candidates.map(::normalizeShipIdentity).any {
            it == key || it.replace(" ", "") == key.replace(" ", "")
        }
    }

    fun resolveShipId(value: String?, source: ErkulCatalog?): String? = source?.ships
        ?.firstOrNull { it.matchesShipIdentity(value) }
        ?.optString("className")
        ?.takeIf(String::isNotBlank)
    LaunchedEffect(branch, attempt) {
        error = null
        busy = true
        checkingVersion = true
        val previousVersion = catalog?.version
        if (catalog?.branch != branch) { catalog = repository.cachedCatalog(branch); ship = null }
        try {
            if (catalog == null) repository.restoreCatalog(branch)?.let { cached ->
                catalog = cached
                shipId = resolveShipId(shipId, cached) ?: cached.ships.firstOrNull()?.optString("className").orEmpty()
            }
            val loaded = repository.catalog(branch, refresh = attempt > 0)
            catalog = loaded
            shipId = resolveShipId(shipId, loaded)
                ?: loaded.ships.firstOrNull()?.optString("className").orEmpty()
            if (attempt > 0) notice = when {
                loaded.offline -> "暂时无法连接 Erkul，保留已保存数据"
                previousVersion == loaded.version -> "已是最新版本 · ${loaded.version}"
                else -> "已更新 · ${loaded.version}"
            }
        } catch (cancelled: CancellationException) { throw cancelled }
        catch (failure: Exception) { error = failure.message ?: "目录载入失败" }
        finally { busy = false; checkingVersion = false }
    }
    LaunchedEffect(catalog, shipId) {
        val current = catalog ?: return@LaunchedEffect
        val summary = current.ships.firstOrNull { it.optString("className") == shipId }
            ?: current.ships.firstOrNull { it.matchesShipIdentity(shipId) }
            ?: return@LaunchedEffect
        if (summary.optString("className") != shipId) shipId = summary.optString("className")
        busy = true; error = null
        if (loadedShipId != shipId) { ship = null; loadedShipId = shipId }
        repository.cachedShip(current, shipId)?.let { ship = it }
        try { ship = repository.ship(current, summary) }
        catch (cancelled: CancellationException) { throw cancelled }
        catch (failure: Exception) { error = failure.message ?: "舰船载入失败" }
        finally { busy = false }
    }
    LaunchedEffect(catalog?.version, shipId, buildSlot) {
        val current = catalog ?: return@LaunchedEffect
        // Keep the factory snapshot enabled by default, while preserving a
        // user's explicit component toggles when the draft is reopened.
        draft = JSONObject(repository.loadDraft(branch, current.version, shipId, buildSlot).toString())
    }
    fun update(next: JSONObject) {
        draft = next
        catalog?.let { repository.saveDraft(branch, it.version, shipId, buildSlot, next) }
    }
    val slots = remember(ship, catalog, draft) { if (ship != null && catalog != null) resolveErkulSlots(ship!!, catalog!!, draft.obj("overrides")) else emptyList() }
    val metrics = remember(ship, slots, draft) { ship?.let { calculateErkulMetrics(it, slots, draft) } }
    val stock = remember(ship, catalog) { if (ship != null && catalog != null) calculateErkulMetrics(ship!!, resolveErkulSlots(ship!!, catalog!!, JSONObject()), JSONObject()) else null }
    val currentCatalog = catalog
    val editorListState = rememberLazyListState()
    BackHandler {
        when {
            blueprintQuery != null -> blueprintQuery = null
            componentInfo != null -> componentInfo = null
            picker != null -> picker = null
            else -> onDismiss()
        }
    }
    val pickerMode = picker
    val page = when {
        blueprintQuery != null -> "blueprint"
        componentInfo != null -> "component"
        pickerMode != null -> "picker"
        else -> "editor"
    }
    com.refuge.next.motion.RefugeRouteTransition(page, order = { if (it == "editor") 0 else 1 }) { visiblePage ->
    when (visiblePage) {
            "blueprint" -> blueprintQuery?.let { query ->
                TerminalKnowledgeNavigator(backdrop, palette, isDark, "blueprints", query) { blueprintQuery = null }
            }
            "component" -> componentInfo?.let { component ->
                ErkulComponentDetail(backdrop, palette, component, { blueprintQuery = it }) { componentInfo = null }
            }
            "picker" -> if (pickerMode != null && currentCatalog != null) {
                val activeSlot = slots.firstOrNull { it.path == pickerMode }
                NativeLoadoutPicker(backdrop, palette, isDark, currentCatalog, activeSlot, pickerMode == "ship",
                    onDismiss = { picker = null },
                    onPick = { selected ->
                        if (pickerMode == "ship") {
                            selected?.optString("className")?.takeIf { it.isNotBlank() }?.let { shipId = it }
                        } else if (activeSlot != null) {
                            val overrides = JSONObject(draft.obj("overrides").toString())
                            overrides.keys().asSequence().filter { it.startsWith(activeSlot.path + "/") }
                                .toList().forEach { overrides.remove(it) }
                            overrides.put(activeSlot.path, selected?.optString("className") ?: "")
                            update(JSONObject(draft.toString()).put("overrides", overrides))
                        }
                        picker = null
                    })
            }
            else -> {
    val modalBackdrop = backdrop
    Box(Modifier.fillMaxSize().background(palette.background).statusBarsPadding().navigationBarsPadding()) {
            Box(Modifier.fillMaxSize().testTag("native-loadout")) {
            Column(Modifier.fillMaxSize()) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("改船", style = RefugeTypography.title(palette), modifier = Modifier.weight(1f))
                    Box {
                        RefugeHeaderActionBar(modalBackdrop, palette, listOf(
                            RefugeFloatingAction(RefugeIcons.refresh, "更新改船数据", { if (!checkingVersion || attempt == 0) attempt++ }),
                            RefugeFloatingAction(RefugeIcons.more, "更多操作", { menu = "more" }),
                        ))
                        zone.ien.hig.CupertinoDropdownMenu(expanded = menu == "more", onDismissRequest = { menu = null },
                            backdrop = backdrop, containerColor = palette.contentSurfaceStrong, width = 220.dp,
                            modifier = Modifier.widthIn(max = 284.dp),
                            offset = androidx.compose.ui.unit.DpOffset(0.dp, 52.dp)) {
                            MenuAction({ if (!checkingVersion || attempt == 0) attempt++; menu = null }, onClickLabel = "更新数据") { Text("更新数据", color = palette.text) }
                            MenuAction({ menu = "reset" }, onClickLabel = "恢复原厂配装") { Text("恢复原厂配装", color = palette.text) }
                            MenuAction({ showPerformance = true; menu = null }, onClickLabel = "性能总览") { Text("性能总览", color = palette.text) }
                            MenuAction({ planName = ""; menu = "save" }, onClickLabel = "保存方案") { Text("保存方案", color = palette.text) }
                            MenuAction({ menu = "load" }, onClickLabel = "调用方案") { Text("调用方案", color = palette.text) }
                            MenuAction({ menu = "settings" }, onClickLabel = "配装设置") { Text("配装设置", color = palette.text) }
                        }
                    }
                }
                LazyColumn(
                    Modifier.fillMaxWidth().weight(1f).testTag("loadout-list"),
                    state = editorListState,
                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    if (checkingVersion && attempt > 0) item {
                        Text("正在检查 Erkul 版本…", style = RefugeTypography.caption(palette))
                    }
                    item {
                        val reference = rememberShipReference(ship?.itemName().orEmpty())
                        RefugeLightweightGlassSurface(palette, Modifier.fillMaxWidth(), onClick = { picker = "ship" }, contentDescription = "选择舰船", padding = PaddingValues(10.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                reference?.images?.firstOrNull()?.let { url ->
                                    coil3.compose.AsyncImage(url, "舰船图片", contentScale = androidx.compose.ui.layout.ContentScale.Crop,
                                        modifier = Modifier.size(68.dp).clip(refugeContinuousShape(10.dp)))
                                }
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                    Text(translatedShipName(ship?.itemName() ?: "选择舰船"), style = RefugeTypography.title(palette), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    reference?.manufacturer?.takeIf { it.isNotBlank() }?.let {
                                        Text(translatedShipName(it), style = RefugeTypography.caption(palette), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    }
                                ship?.let { vessel ->
                                    Text("S${vessel.optInt("size")} · ${vessel.obj("vehicle").optInt("crewSize")} 人 · ${vessel.obj("precomputed").optInt("cargo")} SCU", style = RefugeTypography.caption(palette))
                                }
                                    Text("Erkul ${catalog?.branch ?: branch} · ${catalog?.version.orEmpty()}${if (catalog?.offline == true) " · 缓存" else ""}", style = RefugeTypography.caption(palette), color = palette.textMuted)
                                }
                                Icon(RefugeIcons.chevron, null, tint = palette.textMuted)
                            }
                        }
                    }
                    // Keep the mode control in the first viewport even while
                    // the live ship payload is being refreshed. This makes
                    // the page immediately interactive against the cached
                    // snapshot instead of hiding the switch behind a loading
                    // row.
                    item {
                        RefugeLiquidModeSelector(backdrop, palette, listOf("配装定制", "性能数据"), section,
                            { section = it }, modifier = Modifier.fillMaxWidth(), fixedWidth = true)
                    }
                    if (busy && ship == null) item { ProductionLoadingState(backdrop, palette, "载入舰船") }
                    // Keep the last usable ship visible during a transient
                    // catalog refresh failure. An error card is useful only
                    // when there is no ship to interact with at all.
                    error?.let { message ->
                        item { ProductionErrorState(backdrop, palette, message, { attempt++ }) }
                    }
                    if (ship != null && metrics != null && section == 1) {
                        item { ErkulDashboard(backdrop, palette, ship!!, slots, catalog!!, draft, metrics!!, ::update) }
                        item { ErkulPowerCard(backdrop, palette, ship!!, slots, draft, metrics!!, ::update, showTelemetry = true) }
                    }
                    if (ship != null && section == 0) {
                        val groups = slots.filter { it.item != null || it.port.objects("accepts").isNotEmpty() }
                            .groupBy(::equipmentGroup)
                        val order = listOf("armament", "ordnance", "shields", "power", "coolers", "flight", "radar", "life", "other")
                        groups.entries.sortedBy { order.indexOf(it.key.key) }.forEach { (group, members) ->
                            item(key = group.key) {
                                RefugeQuietControl(
                                    backdrop = backdrop,
                                    palette = palette,
                                    onClick = { collapsedGroups = if (group.key in collapsedGroups) collapsedGroups - group.key else collapsedGroups + group.key },
                                    contentDescription = if (group.key in collapsedGroups) "展开${group.chinese}" else "收起${group.chinese}",
                                    modifier = Modifier.fillMaxWidth(),
                                    padding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                                    optical = false,
                                ) {
                                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                        Icon(painterResource(equipmentIcon(members.first())), null, tint = palette.accent, modifier = Modifier.size(22.dp))
                                        Spacer(Modifier.width(8.dp))
                                        Column(Modifier.weight(1f)) {
                                            Text(group.chinese, style = RefugeTypography.headline(palette))
                                            Text("${group.english} / ${members.size} 个栏位", style = RefugeTypography.caption(palette))
                                        }
                                        Text(if (group.key in collapsedGroups) "展开" else "收起", color = palette.accent,
                                            style = RefugeTypography.caption(palette))
                                        Icon(RefugeIcons.chevron, null, tint = palette.textMuted,
                                            modifier = Modifier.size(18.dp).then(if (group.key in collapsedGroups) Modifier.rotate(90f) else Modifier.rotate(-90f)))
                                    }
                                }
                            }
                            if (group.key !in collapsedGroups) {
                                val clusters = members.groupBy { it.path.substringBefore('/') }
                                    .values.toList()
                                fun replace(slot: ErkulSlot, restore: Boolean) {
                                    val overrides = JSONObject(draft.obj("overrides").toString())
                                    overrides.keys().asSequence().filter { it == slot.path || it.startsWith(slot.path + "/") }
                                        .toList().forEach { overrides.remove(it) }
                                    if (!restore) overrides.put(slot.path, "")
                                    update(JSONObject(draft.toString()).put("overrides", overrides))
                                }
                                fun isEnabled(slot: ErkulSlot) = draft.strings("disabled").none { disabled ->
                                    slot.path == disabled || slot.path.startsWith("$disabled/")
                                }
                                items(clusters, key = { cluster -> "cluster:${cluster.first().path.substringBefore('/')}" }) { cluster ->
                                    if (cluster.size > 1 && group.key == "armament") {
                                        ErkulEquipmentCluster(
                                            backdrop = backdrop,
                                            palette = palette,
                                            slots = cluster,
                                            enabled = ::isEnabled,
                                            onChoose = { picker = it.path },
                                            onDetail = { componentInfo = it.item },
                                            onToggle = { update(togglePowerSlot(draft, it.path, isEnabled(it))) },
                                            onRemove = { replace(it, false) },
                                            onRestore = { replace(it, true) },
                                        )
                                    } else {
                                        val slot = cluster.first()
                                        ErkulEquipmentCard(
                                            backdrop = backdrop,
                                            palette = palette,
                                            slot = slot,
                                            enabled = isEnabled(slot),
                                            onChoose = { picker = slot.path },
                                            onDetail = { componentInfo = slot.item },
                                            onToggle = { update(togglePowerSlot(draft, slot.path, isEnabled(slot))) },
                                            onRemove = { replace(slot, false) },
                                            onRestore = { replace(slot, true) },
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
            }
    }
            // Secondary sheets are full-screen siblings of the editor. Keeping
            // them inside its scroll viewport clipped their scrim and corners.
            if (menu == "settings") {
                RefugeLiquidSheet(backdrop, palette, "配装设置", { menu = null }, sheetHeight = 320.dp) { local ->
                    Text("游戏版本", style = RefugeTypography.headline(palette))
                    RefugeLiquidModeSelector(local, palette, listOf("LIVE", "PTU"), if (branch == "LIVE") 0 else 1, {
                        branch = if (it == 0) "LIVE" else "PTU"; menu = null
                    })
                }
            }
            if (showPerformance && ship != null && metrics != null) {
                LoadoutPerformanceSheet(
                    backdrop = backdrop,
                    palette = palette,
                    metrics = metrics!!,
                    stock = stock,
                    ship = ship!!,
                    compare = compare,
                    onCompareChanged = { compare = it },
                    onDismiss = { showPerformance = false },
                )
            }
            if (menu == "save") {
                zone.ien.hig.CupertinoAlertDialog(onDismissRequest = { menu = null }, title = { Text("保存方案", color = palette.text) },
                    containerColor = palette.contentSurfaceStrong,
                    message = { zone.ien.hig.CupertinoTextField(planName, { planName = it },
                        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
                        placeholder = { Text("方案名称", color = palette.textMuted) }, singleLine = true) },
                    buttons = {
                        action(onClick = { menu = null }, style = zone.ien.hig.AlertActionStyle.Cancel) { Text("取消", color = palette.accent) }
                        action(enabled = planName.isNotBlank() && catalog != null, onClick = {
                        catalog?.let { repository.savePlan(branch, it.version, shipId, planName, draft) }
                        menu = null; notice = "已保存"
                    }) { Text("保存", color = if (planName.isNotBlank()) palette.accent else palette.textMuted) }
                    })
            }
            if (menu == "reset") {
                zone.ien.hig.CupertinoAlertDialog(onDismissRequest = { menu = null },
                    title = { Text("恢复原厂配装？", color = palette.text) },
                    message = { Text("当前编辑中的组件和电力设置将恢复原厂，已命名保存的方案不受影响。", color = palette.textSecondary) },
                    containerColor = palette.contentSurfaceStrong, buttons = {
                        action(onClick = { menu = null }, style = zone.ien.hig.AlertActionStyle.Cancel) { Text("取消", color = palette.accent) }
                        action(onClick = { update(JSONObject()); menu = null; notice = "已恢复原厂配装" }) { Text("恢复原厂", color = palette.accent) }
                    })
            }
            if (menu == "load") {
                val saved = catalog?.let { repository.savedPlans(branch, it.version, shipId) }.orEmpty()
                RefugeLiquidSheet(backdrop, palette, "调用方案", { menu = null }, sheetHeight = 520.dp) { _ ->
                    if (saved.isEmpty()) Text("暂无保存方案", style = RefugeTypography.body(palette))
                    saved.forEach { (name, value) -> LoadoutCard(backdrop, palette, name, "", onClick = { update(value); menu = null }) }
                }
            }
            notice?.let { message ->
                LaunchedEffect(message) { kotlinx.coroutines.delay(1600); notice = null }
                Box(Modifier.fillMaxSize().padding(bottom = 32.dp), contentAlignment = Alignment.BottomCenter) {
                    Text(message, style = RefugeTypography.body(palette), modifier = Modifier.background(palette.contentSurface).padding(12.dp))
                }
            }
            }
    }
}

}

/** Compatibility entry retained for isolated rendering fixtures. */
@Composable
internal fun NativeLoadoutScreen(palette: RefugePalette, isDark: Boolean, onDismiss: () -> Unit) {
    NativeLoadoutScreen(
        backdrop = rememberLayerBackdrop(),
        palette = palette,
        isDark = isDark,
        onDismiss = onDismiss,
    )
}

private fun loadoutSlotIcon(slot: ErkulSlot): androidx.compose.ui.graphics.vector.ImageVector =
    when (slot.item?.optString("type") ?: slot.port.objects("accepts").firstOrNull()?.optString("type")) {
        "WeaponGun", "Turret", "Missile", "MissileLauncher", "BombLauncher", "Bomb" -> ShipSymbols.weapons
        "Shield", "ShieldController" -> ShipSymbols.shield
        "PowerPlant" -> ShipSymbols.power
        "Cooler" -> ShipSymbols.cooler
        "QuantumDrive", "JumpDrive", "FlightController" -> ShipSymbols.quantum
        "Radar" -> ShipSymbols.radar
        "LifeSupport" -> ShipSymbols.life
        "Engine" -> ShipSymbols.engine
        else -> ShipSymbols.loadout
    }

@Composable
private fun LoadoutCard(backdrop: com.kyant.backdrop.backdrops.LayerBackdrop, palette: RefugePalette, title: String, subtitle: String, imageUrl: String? = null, onClick: () -> Unit) {
    // Catalog rows are reading surfaces. Keep optical passes on the toolbar
    // and controls rather than allocating blur/lens shaders for every row.
    RefugeLightweightGlassSurface(palette, onClick = onClick, modifier = Modifier.fillMaxWidth(), contentDescription = title, padding = PaddingValues(16.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            if (imageUrl != null) coil3.compose.AsyncImage(imageUrl, null,
                contentScale = androidx.compose.ui.layout.ContentScale.Crop,
                modifier = Modifier.size(52.dp).clip(refugeContinuousShape(10.dp)))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(translatedShipName(title), style = RefugeTypography.headline(palette))
                if (subtitle.isNotBlank()) Text(translatedShipName(subtitle), style = RefugeTypography.caption(palette))
            }
            Icon(RefugeIcons.chevron, null, tint = palette.textMuted, modifier = Modifier.size(18.dp))
        }
    }
}

private fun Double?.metric(unit: String = ""): String = if (this == null) "—" else String.format(Locale.US, if (this % 1.0 == 0.0) "%,.0f" else "%,.1f", this) + unit

private fun coolingLoadLabel(metrics: ErkulMetrics): String {
    if (metrics.cooling <= 0.0) return "0%"
    return "${((metrics.coolingUsed / metrics.cooling).coerceAtLeast(0.0) * 100.0).roundToInt()}%"
}

@Composable
private fun LoadoutPerformanceSheet(
    backdrop: com.kyant.backdrop.backdrops.LayerBackdrop,
    palette: RefugePalette,
    metrics: ErkulMetrics,
    stock: ErkulMetrics?,
    ship: JSONObject,
    compare: Boolean,
    onCompareChanged: (Boolean) -> Unit,
    onDismiss: () -> Unit,
) {
    RefugeLiquidSheet(backdrop, palette, "性能总览", onDismiss, sheetHeight = 780.dp) { modalBackdrop ->
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text("当前配装", style = RefugeTypography.headline(palette))
            }
            Text("对比原厂", style = RefugeTypography.body(palette))
            Spacer(Modifier.width(8.dp))
            RefugeLiquidToggle(modalBackdrop, palette, compare, { onCompareChanged(!compare) }, "对比原厂")
        }
        listOf("火力", "防御", "电力与散热", "航行").forEachIndexed { section, title ->
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(title, style = RefugeTypography.headline(palette))
                LoadoutMetricsCard(palette, metrics, if (compare) stock else null, ship, section)
            }
        }
        val coolingRatio = if (metrics.cooling > 0.0) (metrics.coolingUsed / metrics.cooling).coerceAtLeast(0.0).toFloat() else 0f
        RefugeLightweightGlassSurface(palette, Modifier.fillMaxWidth(), padding = PaddingValues(14.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("散热负载", style = RefugeTypography.body(palette), modifier = Modifier.weight(1f))
                    Text(coolingLoadLabel(metrics), style = RefugeTypography.detailValue(palette).copy(color = if (coolingRatio > 1f) palette.error else palette.accent))
                }
                LinearProgressIndicator(coolingRatio.coerceAtMost(1f), Modifier.fillMaxWidth().height(5.dp), if (coolingRatio > 1f) palette.error else palette.accent, palette.glassStrong)
                Text("${metrics.coolingUsed.metric(" /s")} / ${metrics.cooling.metric(" /s")}", style = RefugeTypography.caption(palette))
            }
    }
}

}

@Composable
private fun LoadoutMetricsCard(palette: RefugePalette, m: ErkulMetrics, stock: ErkulMetrics?, ship: JSONObject, section: Int) {
    val rows: List<Triple<String, String, String?>> = when(section) {
        0 -> listOf(Triple("总爆发 DPS", m.burst.metric(), stock?.burst?.metric()), Triple("驾驶员 DPS", m.pilotBurst.metric(), stock?.pilotBurst?.metric()), Triple("持续 DPS（电容／热循环）", m.sustained.metric(), stock?.sustained?.metric()))
        1 -> listOf(Triple("护盾容量", m.shield.metric(" HP"), stock?.shield?.metric(" HP")), Triple("护盾回复", m.shieldRegen.metric(" HP/s"), stock?.shieldRegen?.metric(" HP/s")), Triple("船体生命值", ship.obj("precomputed").obj("hp").number("total").metric(" HP"), null))
        2 -> listOf(Triple("发电量", m.power.metric(" 格"), stock?.power?.metric(" 格")), Triple("满载电力需求", m.powerUsed.metric(" 格"), stock?.powerUsed?.metric(" 格")), Triple("额定散热", m.cooling.metric(" /s"), stock?.cooling?.metric(" /s")), Triple("热负载", m.coolingUsed.metric(" /s"), stock?.coolingUsed?.metric(" /s")))
        else -> listOf(Triple("整备质量", m.mass.metric(" kg"), stock?.mass?.metric(" kg")), Triple("SCM 速度", ship.obj("precomputed").obj("flight").number("scmSpeed").metric(" m/s"), null), Triple("最大速度", ship.obj("precomputed").obj("flight").number("maxSpeed").metric(" m/s"), null), Triple("量子速度", m.quantumSpeed?.div(1e6).metric(" Mm/s"), stock?.quantumSpeed?.div(1e6).metric(" Mm/s")), Triple("量子航程", m.quantumRange.metric(" Gm"), stock?.quantumRange?.metric(" Gm")))
    }
    RefugeLightweightGlassSurface(palette, Modifier.fillMaxWidth(), padding = PaddingValues(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            rows.forEach { (label, value, before) ->
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(label, style = RefugeTypography.caption(palette))
                    Text(value, style = RefugeTypography.detailValue(palette).copy(color = palette.accent))
                    before?.let { Text("原厂 $it", style = RefugeTypography.caption(palette)) }
                }
            }
            if (section == 2 && m.powerUsed > m.power) Text("电力不足", color = palette.error, style = RefugeTypography.body(palette))
        }
    }
}

@Composable
private fun NativeLoadoutPicker(backdrop: com.kyant.backdrop.backdrops.LayerBackdrop, palette: RefugePalette, isDark: Boolean,
    catalog: ErkulCatalog, slot: ErkulSlot?, ships: Boolean, onDismiss: () -> Unit, onPick: (JSONObject?) -> Unit) {
    val translation = LocalRefugeTranslation.current
    var query by rememberSaveable { mutableStateOf("") }
    var manufacturer by remember { mutableStateOf("") }
    var selectedClass by remember { mutableStateOf("") }
    var manufacturerMenu by remember { mutableStateOf(false) }
    var classMenu by remember { mutableStateOf(false) }
    var dismissSignal by remember { mutableIntStateOf(0) }
    val all = remember(catalog, slot, ships) { if (ships) catalog.ships else catalog.components.values.filter { slot != null && erkulSlotAccepts(slot, it) } }
    fun maker(item: JSONObject) = item.optString("manufacturerName").ifBlank { item.obj("manufacturer").optString("className") }
    val manufacturers = remember(all) { all.map(::maker).filter { it.isNotBlank() }.distinct().sorted() }
    val classes = remember(all) { all.map { it.obj("i18n").optString("class") }.filter { it.isNotBlank() }.distinct().sorted() }
    val visible = remember(all, query, manufacturer, selectedClass) { all.filter { (query.isBlank() || it.itemName().contains(query,true) || translation?.translateGameItem(it.itemName())?.contains(query, true) == true) &&
        (manufacturer.isBlank() || maker(it) == manufacturer) && (selectedClass.isBlank() || it.obj("i18n").optString("class") == selectedClass) }.sortedBy { it.itemName() } }
    // This is a page inside the existing loadout sheet. Keeping it in the
    // same opaque surface avoids nested backdrop captures on Android 15,
    // while preserving the sheet's handle, continuous corner and dismissal
    // animation.
    Box(
        Modifier
            .fillMaxSize()
            .zIndex(50f)
            .background(palette.background)
            .statusBarsPadding().navigationBarsPadding()
            .padding(horizontal = 16.dp),
    ) {
        Column(Modifier.fillMaxSize().padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(if (ships) "选择舰船" else "更换组件", style = RefugeTypography.title(palette))
            }
        zone.ien.hig.CupertinoSearchTextField(value = query, onValueChange = { query = it },
            modifier = Modifier.fillMaxWidth(), textStyle = RefugeTypography.body(palette),
            placeholder = { Text("搜索舰船或组件", style = RefugeTypography.caption(palette)) }, cancelButton = null)
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.weight(1f)) {
                RefugeCompactUtilityPill(
                    backdrop, palette, RefugeIcons.filter,
                    manufacturer.ifBlank { "全部厂商" },
                    onClick = { manufacturerMenu = true },
                    modifier = Modifier.fillMaxWidth(),
                )
                zone.ien.hig.CupertinoDropdownMenu(
                    expanded = manufacturerMenu,
                    onDismissRequest = { manufacturerMenu = false },
                    backdrop = backdrop,
                    containerColor = palette.contentSurfaceStrong,
                    width = 240.dp,
                ) {
                    MenuPickerAction(
                        isSelected = manufacturer.isBlank(),
                        onClick = { manufacturer = ""; manufacturerMenu = false },
                    ) { Text("全部厂商", color = palette.text) }
                    manufacturers.forEach { option ->
                        MenuPickerAction(
                            isSelected = manufacturer == option,
                            onClick = { manufacturer = option; manufacturerMenu = false },
                        ) { Text(translatedShipName(option), color = palette.text) }
                    }
                }
            }
            if (classes.isNotEmpty()) Box(Modifier.weight(1f)) {
                RefugeCompactUtilityPill(
                    backdrop, palette, RefugeIcons.filter,
                    selectedClass.ifBlank { "全部类别" },
                    onClick = { classMenu = true },
                    modifier = Modifier.fillMaxWidth(),
                )
                zone.ien.hig.CupertinoDropdownMenu(
                    expanded = classMenu,
                    onDismissRequest = { classMenu = false },
                    backdrop = backdrop,
                    containerColor = palette.contentSurfaceStrong,
                    width = 240.dp,
                ) {
                    MenuPickerAction(
                        isSelected = selectedClass.isBlank(),
                        onClick = { selectedClass = ""; classMenu = false },
                    ) { Text("全部类别", color = palette.text) }
                    classes.forEach { option ->
                        MenuPickerAction(
                            isSelected = selectedClass == option,
                            onClick = { selectedClass = option; classMenu = false },
                        ) { Text(translatedShipName(option), color = palette.text) }
                    }
                }
            }
        }
        Text("${visible.size} 个" + if (ships) "舰船" else "兼容组件", style = RefugeTypography.caption(palette))
        LazyColumn(Modifier.fillMaxWidth().weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (!ships) item { LoadoutCard(backdrop, palette, "卸下组件", "", onClick = { onPick(null); dismissSignal++ }) }
            items(visible, key = { it.getString("className") }) { item ->
                LoadoutCard(backdrop, palette, item.itemName(), listOf(maker(item), item.number("size")?.let { "S${it.toInt()}" }.orEmpty(), item.optString("grade"), item.obj("i18n").optString("class")).filter { it.isNotBlank() }.joinToString(" / "),
                    imageUrl = if (ships) rememberShipReference(item.itemName())?.images?.firstOrNull() else null) { onPick(item); dismissSignal++ }
            }
        }
        }
    }
}
