package com.refuge.next.flutter

import android.accessibilityservice.AccessibilityServiceInfo
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.refuge.next.MainActivity
import io.flutter.view.TextureRegistry
import com.refuge.next.data.PreferencesSettingsRepository
import com.refuge.next.data.RsiAuthDataSource
import com.refuge.next.data.accountSnapshotFile
import com.refuge.next.data.currentAccountSnapshotKey
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.After
import org.junit.Before
import org.junit.Test
import java.io.File
import android.os.ParcelFileDescriptor
import kotlin.math.abs

/** Uses Android's accessibility and input dispatch against the production Flutter surface. */
class FlutterMobileUiTest {
    private var originalServiceFlags: Int? = null

    @Before fun includeFlutterSemantics() {
        val service = ui.serviceInfo
        originalServiceFlags = service.flags
        service.flags = service.flags or AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS or
            AccessibilityServiceInfo.FLAG_INCLUDE_NOT_IMPORTANT_VIEWS
        ui.serviceInfo = service
    }

    @After fun restoreAccessibilityWindowFlags() {
        val service = ui.serviceInfo
        originalServiceFlags?.let { service.flags = it }
        ui.serviceInfo = service
    }
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val ui get() = instrumentation.uiAutomation
    private val settings = PreferencesSettingsRepository(context)
    private val tabs = listOf("机库", "商店", "终端", "我的")

    private fun appNodes(): List<AccessibilityNodeInfo> {
        // A focused search field can give the IME the active window. Inspect the
        // application's windows even when the keyboard owns accessibility focus.
        val windows = ui.windows
        val active = ui.rootInActiveWindow
        if (active != null && active.packageName?.toString() != context.packageName &&
            windows.none { it.id == active.windowId && it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }
        ) return emptyList()
        val roots = (windows.filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION }
            .mapNotNull { it.root } + listOfNotNull(active))
            .filter { it.packageName?.toString() == context.packageName }
            .distinctBy { it.windowId }
        val queue = ArrayDeque<AccessibilityNodeInfo>().apply { addAll(roots) }
        val visible = mutableListOf<AccessibilityNodeInfo>()
        while (queue.isNotEmpty()) {
            val node = queue.removeFirst()
            if (node.isVisibleToUser) visible += node
            for (i in 0 until node.childCount) node.getChild(i)?.let(queue::add)
        }
        return visible
    }

    private fun names(node: AccessibilityNodeInfo): List<String> =
        listOfNotNull(node.text, node.contentDescription, node.hintText, node.tooltipText)
            .flatMap { it.lines() }.map(String::trim)

    private fun awaitAppState(
        description: String,
        timeout: Long = 25_000,
        ready: (List<AccessibilityNodeInfo>) -> Boolean,
    ) {
        val deadline = SystemClock.uptimeMillis() + timeout
        while (SystemClock.uptimeMillis() < deadline) {
            if (ready(appNodes())) return
            SystemClock.sleep(90)
        }
        error("界面未达到预期状态 $description")
    }

    /** The visible bounds of actual data, or the explicit completed empty/error message. */
    private fun contentAreas(route: String): List<Rect> {
        val screen = context.resources.displayMetrics
        val hangarCount = Regex("""(?:机库|舰船)清单\s+[1-9]\d*\s*(?:件|项)""")
        val storeCount = Regex("""[1-9]\d*\s*项""")
        val price = Regex("""(?:[$€£¥]\s*\d|\d[\d,.]*\s*(?:USD|EUR|CNY))""")
        var areas = emptyList<Rect>()
        awaitAppState("$route 的实际数据行、明确空态或错误提示", 90_000) { nodes ->
            val entries = nodes.map { node -> Triple(node, names(node), Rect().also(node::getBoundsInScreen)) }
            val labels = entries.flatMap { it.second }
            if (entries.none { (node, names, bounds) ->
                    route in names && node.isSelected && node.isClickable && bounds.centerY() > screen.heightPixels * .75
                }) return@awaitAppState false
            if (route == "终端" && !labels.containsAll(listOf("搜索终端", "制造蓝图", "任务数据库"))) {
                return@awaitAppState false
            }
            val status = entries.firstOrNull { (_, names, bounds) ->
                !bounds.isEmpty && names.any { it in listOf("重试", "机库中没有物品", "没有符合条件的商品", "没有符合条件的结果") }
            }
            if (labels.any { it.startsWith("正在读取") } && status == null) return@awaitAppState false
            val anchor = when (route) {
                "机库" -> entries.firstOrNull { it.second.any(hangarCount::matches) }?.third
                    ?: entries.firstOrNull { (_, names, bounds) ->
                        names.any { it == "机库清单" || it == "舰船清单" } &&
                            entries.any { (_, counts, other) ->
                                counts.any(storeCount::matches) && bounds.top < other.bottom && other.top < bounds.bottom
                            }
                    }?.third
                "商店" -> entries.firstOrNull { it.second.any(storeCount::matches) }?.third
                "终端" -> entries.firstOrNull { "载具资料" in it.second }?.third
                    ?: entries.firstOrNull { "载具" in it.second }?.third
                "我的" -> entries.firstOrNull { (node, names, _) -> node.isClickable && "连接 RSI 账户" in names }?.third
                else -> null
            }
            val rows = if (route == "我的") {
                entries.filter { (node, names, bounds) ->
                    anchor != null && bounds.top >= anchor.bottom && bounds.top < screen.heightPixels * .72 &&
                        ((node.isClickable && "在线状态" in names) || names.any(price::containsMatchIn))
                }
            } else if (anchor != null) {
                entries.filter { (node, names, bounds) ->
                    node.isClickable && names.isNotEmpty() && bounds.top >= anchor.bottom &&
                        bounds.top < screen.heightPixels * .85 && bounds.width() >= screen.widthPixels * .6 &&
                        bounds.height() < screen.heightPixels * .23 &&
                        (if (route == "终端") names.filter(String::isNotBlank).distinct().size >= 2
                        else names.any(price::containsMatchIn))
                }
            } else emptyList()
            areas = rows.sortedBy { it.third.top }.take(2).map { (_, _, rect) ->
                // Inside the row's text column: exclude thumbnail, divider and disclosure glyph.
                val leftInset = when {
                    route == "我的" -> rect.width() / 32
                    // The current vehicle list uses a 92dp photo and 16dp gap inside a 10dp inset.
                    route == "终端" && "载具资料" in labels -> (118 * screen.density).toInt()
                    else -> rect.width() / 5
                }
                val textArea = Rect(rect.left + leftInset, rect.top + rect.height() / 10,
                    rect.right - rect.width() / 7, rect.bottom - rect.height() / 10)
                if (route == "终端") {
                    // Flutter merges the title and the quieter multi-line model metadata
                    // into one large accessibility row. Sample the title's leading line
                    // so a short ship name such as "100i" is not diluted by empty space.
                    textArea.right = textArea.left + textArea.width() / 2
                    textArea.bottom = textArea.top + textArea.height() * 3 / 5
                }
                textArea
            }
            if (areas.isEmpty() && status != null) areas = listOf(status.third)
            areas.isNotEmpty()
        }
        return areas
    }

    private fun routeControl(label: String, bottom: Boolean = false): Rect {
        val height = context.resources.displayMetrics.heightPixels
        var previous: Rect? = null
        awaitAppState("可点击且位置稳定的 $label") { nodes ->
            val candidates = nodes.filter { label in names(it) && it.isEnabled }
            val hits = candidates.mapNotNull { node ->
                var action: AccessibilityNodeInfo? = node
                while (action != null && !action.isClickable) action = action.parent
                // The labelled child can be an inner tooltip. Tap that child's
                // bounds within its actionable parent instead of a group center.
                if (action == null) return@mapNotNull null
                val hit = Rect().also(node::getBoundsInScreen)
                val parent = Rect().also(action::getBoundsInScreen)
                if (!hit.intersect(parent) || (bottom && hit.centerY() <= height * .75)) null else hit
            }
            val match = hits.minByOrNull { it.width().toLong() * it.height() }
            val stable = match != null && match == previous
            previous = match
            stable
        }
        return checkNotNull(previous)
    }

    private fun tapRouteControl(label: String, bottom: Boolean = false) {
        val hit = routeControl(label, bottom)
        shell("input touchscreen tap ${hit.centerX()} ${hit.centerY()}")
    }

    private fun motion(down: Long, action: Int, x: Float, y: Float) {
        val finger = MotionEvent.PointerProperties().apply { id = 0; toolType = MotionEvent.TOOL_TYPE_FINGER }
        val location = MotionEvent.PointerCoords().apply {
            this.x = x; this.y = y
            pressure = if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) 0f else 1f
            size = 1f
        }
        val e = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, 1, arrayOf(finger), arrayOf(location),
            0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0)
        try { assertTrue(ui.injectInputEvent(e, true)) } finally { e.recycle() }
    }

    private class Frame(image: Bitmap) {
        private val width = image.width / 4
        private val height = image.height / 4
        private val colors = IntArray(width * height)
        init {
            Bitmap.createScaledBitmap(image, width, height, false).let { reduced ->
                val readable = if (reduced.config == Bitmap.Config.HARDWARE)
                    checkNotNull(reduced.copy(Bitmap.Config.ARGB_8888, false)) else reduced
                try { readable.getPixels(colors, 0, width, 0, 0, width, height) }
                finally {
                    if (readable !== reduced) readable.recycle()
                    reduced.recycle()
                }
            }
        }
        private fun fraction(rect: Rect, test: (Int, Int) -> Boolean): Double {
            var count = 0
            var matches = 0
            for (y in (rect.top / 4).coerceAtLeast(0) until (rect.bottom / 4).coerceAtMost(height)) {
                for (x in (rect.left / 4).coerceAtLeast(0) until (rect.right / 4).coerceAtMost(width)) {
                    val i = y * width + x
                    if (test(i, colors[i])) matches++
                    count++
                }
            }
            return matches.toDouble() / count.coerceAtLeast(1)
        }
        fun changed(from: Frame, rect: Rect, threshold: Int = 12) = fraction(rect) { i, color ->
            val before = from.colors[i]
            abs((color and 255) - (before and 255)) > threshold ||
                abs((color shr 8 and 255) - (before shr 8 and 255)) > threshold ||
                abs((color shr 16 and 255) - (before shr 16 and 255)) > threshold
        }
        fun accent(rect: Rect) = fraction(rect) { _, color ->
            val blue = color and 255
            blue > (color shr 16 and 255) + 38 && blue > (color shr 8 and 255) + 12
        }
        fun hasText(rect: Rect, dark: Boolean) = fraction(rect) { _, color ->
            val r = color shr 16 and 255
            val g = color shr 8 and 255
            val b = color and 255
            if (dark) maxOf(r, g, b) > 145 else minOf(r, g, b) < 135
        } > .012
    }

    private fun stableFrame(name: String?, areas: List<Rect>, ready: (Frame) -> Boolean = { true }): Frame {
        // Flutter's semantics can update before SurfaceFlinger presents the
        // corresponding GPU buffer. Compare only the control, never a spinner
        // elsewhere on the page. Write the actual full-resolution display.
        val deadline = SystemClock.uptimeMillis() + 45_000
        var previous: Frame? = null
        while (SystemClock.uptimeMillis() < deadline) {
            val image = ui.takeScreenshot() ?: continue
            try {
                val current = Frame(image)
                val prior = previous
                if (ready(current)) {
                    if (prior != null && areas.all { current.changed(prior, it, 8) < .015 }) {
                        if (name != null) {
                            val dir = File(context.filesDir, "qa").apply { mkdirs() }
                            File(dir, "$name.png").outputStream().use {
                                check(image.compress(Bitmap.CompressFormat.PNG, 100, it))
                            }
                        }
                        return current
                    }
                    previous = current
                } else previous = null
            } finally { image.recycle() }
            SystemClock.sleep(80)
        }
        error("屏幕未实际呈现并稳定在预期画面 ${name ?: "过渡终点"}")
    }

    private fun iconArea(tab: Rect): Rect {
        val half = tab.width() / 6
        return Rect(tab.centerX() - half, tab.top, tab.centerX() + half, tab.top + tab.height() * 2 / 3)
    }

    private fun rootFrame(name: String, route: String, dark: Boolean, icons: List<Rect>): Frame {
        val data = contentAreas(route)
        val selected = tabs.indexOf(route)
        return stableFrame(name, data + icons) { frame ->
            val highlight = frame.accent(icons[selected])
            highlight > .06 && icons.indices.all { it == selected || frame.accent(icons[it]) < highlight / 2 } &&
                data.all { frame.hasText(it, dark) }
        }
    }

    private fun shell(command: String) = ParcelFileDescriptor.AutoCloseInputStream(ui.executeShellCommand(command))
        .bufferedReader().use { it.readText().trim() }

    private fun visibleProducts(nodes: List<AccessibilityNodeInfo>): Set<String> =
        nodes.mapNotNull { node ->
            val lines = names(node).filter { it.isNotBlank() }
            if (lines.size >= 2 && lines.any { it.startsWith('$') || it.startsWith("USD ") || it.startsWith("EUR ") }) {
                lines.joinToString("\n")
            } else null
        }.toSet()

    @Test fun pendingAndWarmTexturesReleaseBeforeEngineDetaches() {
        var released = 0
        ActivityScenario.launch(MainActivity::class.java).use { host ->
            host.onActivity { activity ->
                val hostFragment = activity.supportFragmentManager.fragments
                    .filterIsInstance<io.flutter.embedding.android.FlutterFragment>().single()
                val engine = requireNotNull(hostFragment.flutterEngine).renderer
                val registry = object : TextureRegistry by engine {
                    override fun createSurfaceTexture(): TextureRegistry.SurfaceTextureEntry {
                        val entry = engine.createSurfaceTexture()
                        return object : TextureRegistry.SurfaceTextureEntry by entry {
                            override fun release() {
                                released++
                                entry.release()
                            }
                        }
                    }
                }
                val scene = ShipSurface(activity.applicationContext, registry)
                val replies = object : io.flutter.plugin.common.MethodChannel.Result {
                    override fun success(result: Any?) = error("Disposed texture must not open")
                    override fun error(code: String, message: String?, details: Any?) {
                        assertTrue(code == "preview")
                    }
                    override fun notImplemented() = error("Missing viewer")
                }
                // A second detail route replaces the first even when a late
                // close arrives. Neither pending frame can reach detached JNI.
                scene.open(1L, 244, 0, .45f, null, 2.29f, .57f, replies)
                scene.open(2L, 301, 0, .45f, null, 2.29f, .57f, replies)
                scene.close(1L)
                scene.dispose()
                assertTrue("Both textures must unregister while attached", released == 2)
            }
        }
        instrumentation.waitForIdleSync()
        assertTrue("Late GL callbacks must not release textures twice", released == 2)
    }

    @Test fun storePullRefreshKeepsProductsOfflineAndRetriesOnline() {
        assumeTrue(RsiAuthDataSource(context).session()?.isAuthenticated == true)
        val wifi = shell("settings get global wifi_on").toIntOrNull() ?: error("无法读取 Wi-Fi 状态")
        val mobile = shell("settings get global mobile_data").toIntOrNull() ?: error("无法读取蜂窝网络状态")
        assumeTrue(wifi != 0 || mobile != 0)
        ActivityScenario.launch(MainActivity::class.java).use {
            tapRouteControl("商店", true)
            routeControl("搜索商品")
            var products: Set<String> = emptySet()
            awaitAppState("显示已定价商品", timeout = 60_000) { nodes ->
                products = visibleProducts(nodes)
                products.isNotEmpty()
            }
            try {
                shell("svc wifi disable"); shell("svc data disable"); SystemClock.sleep(1200)
                val m = context.resources.displayMetrics
                val x = m.widthPixels/2
                shell("input swipe $x " + (m.heightPixels*.38).toInt() + " $x " + (m.heightPixels*.78).toInt() + " 610")
                ui.waitForIdle(1_000, 8_000)
                assertTrue("缓存列表不显示刷新失败横幅", appNodes().none { "重试" in names(it) })
                assertTrue("刷新失败时保留原有商品",products.intersect(visibleProducts(appNodes())).isNotEmpty())
            } finally {
                if (wifi != 0) shell("svc wifi enable")
                if (mobile != 0) shell("svc data enable")
            }
            val net = context.getSystemService(android.net.ConnectivityManager::class.java)
            val connectedBy = SystemClock.uptimeMillis()+20_000
            ui.adoptShellPermissionIdentity(android.Manifest.permission.ACCESS_NETWORK_STATE)
            try {
                while (net.getNetworkCapabilities(net.activeNetwork)?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED) != true &&
                    SystemClock.uptimeMillis() < connectedBy) SystemClock.sleep(250)
            } finally { ui.dropShellPermissionIdentity() }
            val auth = RsiAuthDataSource(context)
            val store = com.refuge.next.data.RsiLiveStoreRepository(context, auth,
                com.refuge.next.data.ProductionCatalogStoreRepository(), com.refuge.next.data.ProductionTranslationRepository(context))
            val owner = requireNotNull(auth.currentAccountSnapshotKey())
            val before = listOf(owner, "public").associateWith { audience ->
                accountSnapshotFile(context.filesDir, "store_products_usd_v3", audience).lastModified()
            }
            val display = context.resources.displayMetrics
            val swipeX = display.widthPixels / 2
            shell("input swipe $swipeX " + (display.heightPixels*.38).toInt() + " $swipeX " + (display.heightPixels*.78).toInt() + " 610")
            var lastState = ""
            awaitAppState("在线重试提交新目录", timeout = 75_000) { nodes ->
                val audience = store.catalogAudience()
                val updated = accountSnapshotFile(context.filesDir, "store_products_usd_v3", audience)
                    .lastModified() > before.getValue(audience)
                val retry = nodes.any { "重试" in names(it) }
                val visible = visibleProducts(nodes).isNotEmpty()
                val state = "newSnapshot=$updated retry=$retry pricedRows=$visible " +
                    "inStore=${nodes.any { "搜索商品" in names(it) }} vehicle=${nodes.any { "载具详情" in names(it) }}"
                if (state != lastState) {
                    android.util.Log.i("RefugeStoreTest", state)
                    lastState = state
                }
                updated && !retry && visible
            }
        }
    }

    @Test fun wolfBayStaysOnScreenAcrossOrbitPinchAndReturn() {
        assumeTrue(RsiAuthDataSource(context).session()?.isAuthenticated == true)
        ActivityScenario.launch(MainActivity::class.java).use {
            tapRouteControl("终端", true)
            tapRouteControl("搜索终端")
            awaitAppState("终端输入焦点") { rows -> rows.any { it.isEditable && it.isFocused } }
            shell("input text L22")
            val tile = Rect()
            awaitAppState("L-22 载具结果") { nodes ->
                val row = nodes.firstOrNull { node ->
                    val parts = names(node)
                    parts.any { "L-22" in it } && parts.any { "载具" in it }
                } ?: return@awaitAppState false
                row.getBoundsInScreen(tile)
                !tile.isEmpty
            }
            shell("input tap ${tile.centerX()} ${tile.centerY()}")
            val display = context.resources.displayMetrics
            val w = display.widthPixels
            val h = display.heightPixels
            routeControl("3D")
            if (appNodes().none { "侧视" in names(it) }) {
                shell("input swipe ${w/2} ${h*3/4} ${w/2} ${h/2} 520")
            }
            tapRouteControl("侧视")
            val panel = Rect(w/8, routeControl("3D").bottom, w*7/8, routeControl("侧视").top)
            assertTrue(panel.height() > h/14)
            SystemClock.sleep(680)
            val side = stableFrame("wolf-side", listOf(panel))
            tapRouteControl("3D")
            awaitAppState("全屏") { nodes -> nodes.any { names(it).any { label -> "拖动旋转" in label } } }
            val centre = Rect(w/14,h/2-w/5,w*13/14,h/2+w/5)
            SystemClock.sleep(520)
            val full = stableFrame("wolf-full", listOf(centre))
            shell("input swipe ${w/2} ${h/2} ${w*46/100} ${h/2+w/14} 480")
            routeControl("复位")
            val down = SystemClock.uptimeMillis()
            val y = h*.5f
            val x = w*.47f
            val initial = w*.091f
            fun twoFingers(action: Int, radius: Float) {
                val props = Array(2) { index ->
                    MotionEvent.PointerProperties().apply { id = index; toolType = MotionEvent.TOOL_TYPE_FINGER }
                }
                val points = Array(2) { index ->
                    MotionEvent.PointerCoords().apply {
                        this.x = if (index == 0) x - radius else x + radius
                        this.y = y
                        size = 1f
                        pressure = 1f
                    }
                }
                val event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, 2, props, points,
                    0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0)
                try { assertTrue(ui.injectInputEvent(event, true)) } finally { event.recycle() }
            }
            motion(down, MotionEvent.ACTION_DOWN, x-initial, y)
            var released = false
            try {
                val second = 1 shl MotionEvent.ACTION_POINTER_INDEX_SHIFT
                twoFingers(MotionEvent.ACTION_POINTER_DOWN or second, initial)
                val finalRadius = w*.39f
                repeat(22) { i ->
                    SystemClock.sleep(20)
                    twoFingers(MotionEvent.ACTION_MOVE, initial+(finalRadius-initial)*(i+1)/22)
                }
                twoFingers(MotionEvent.ACTION_POINTER_UP or second, finalRadius)
                motion(down, MotionEvent.ACTION_UP, x-finalRadius, y)
                released = true
            } finally {
                if (!released) motion(down, MotionEvent.ACTION_CANCEL, x, y)
            }
            stableFrame("wolf-bay", listOf(centre)) { it.changed(full, centre, 18) > .28 }
            tapRouteControl("关闭")
            routeControl("侧视")
            stableFrame("wolf-return", listOf(panel)) { it.changed(side, panel, 14) < .035 }
        }
    }

    @Test fun terminalSearchCrossesVehicleTabAndReturnsToIt() {
        assumeTrue("需要已登录的共享设备", RsiAuthDataSource(context).session()?.isAuthenticated == true)
        ActivityScenario.launch(MainActivity::class.java).use {
            tapRouteControl("终端",true)
            routeControl("搜索终端")
            awaitAppState("载具分类") { nodes -> nodes.any { "载具资料" in names(it) } }
            val times = mutableListOf<Long>()
            val dark = settings.load().darkTheme
            for (term in listOf("P4AR","P4-AR")) {
                tapRouteControl("搜索终端")
                awaitAppState("终端输入焦点") { nodes -> nodes.any { it.isEditable && it.isFocused } }
                val start = SystemClock.elapsedRealtime()
                shell("input text $term")
                val tile = Rect()
                val blueprint = Rect()
                awaitAppState("同屏显示单兵结果和制造蓝图",timeout=60_000) { nodes ->
                    val weapon = nodes.firstOrNull { node ->
                        val parts = names(node)
                        parts.any { "P4-AR" in it } && parts.any { "单兵" in it }
                    } ?: return@awaitAppState false
                    val recipe = nodes.firstOrNull { node ->
                        val parts = names(node)
                        parts.any { "P4-AR" in it } && parts.any { "蓝图" in it }
                    } ?: return@awaitAppState false
                    weapon.getBoundsInScreen(tile)
                    recipe.getBoundsInScreen(blueprint)
                    !tile.isEmpty && !blueprint.isEmpty && !Rect.intersects(tile, blueprint)
                }
                // Two identical frames of the empty viewport can precede
                // the first results, even after both semantics nodes exist.
                val rows = listOf(tile, blueprint)
                var presented = 0L
                stableFrame("terminal-search-$term", rows) { frame ->
                    val visible = rows.all { frame.hasText(it, dark) }
                    if (visible && presented == 0L) presented = SystemClock.elapsedRealtime()
                    visible
                }
                times.add(presented - start)
                if (term == "P4AR") {
                    tapRouteControl("清空搜索")
                    awaitAppState("清空后恢复载具列表") { nodes -> nodes.any { "载具资料" in names(it) } }
                }
                tapRouteControl("关闭搜索")
                awaitAppState("关闭后恢复原分类") { nodes ->
                    nodes.any { "载具资料" in names(it) } && nodes.none { "搜索结果" in names(it) }
                }
            }
            val dir = File(context.filesDir, "qa").apply { mkdirs() }
            File(dir,"terminal-search-times.txt").writeText(times.joinToString(" "))
        }
    }

    @Test fun rootRoutesMenusAndDockInBothAppearances() {
        assumeTrue("需要已登录的共享设备", RsiAuthDataSource(context).session()?.isAuthenticated == true)
        val original = settings.load()
        try {
            for (dark in listOf(false,true)) for (glass in listOf(true,false)) {
                settings.save(original.copy(darkTheme=dark,opticalGlass=glass,motionEnabled=true))
                val theme = (if (dark) "dark" else "light") + (if (glass) "-glass" else "-opaque")
                ActivityScenario.launch(MainActivity::class.java).use {
                    val more = routeControl("机库更多操作")
                    val header = Rect(routeControl("搜索机库")).apply { union(more) }
                    val icons = tabs.map { iconArea(routeControl(it, true)) }
                    val homeIcon = icons.first()
                    val rest = rootFrame("$theme-hangar", "机库", dark, icons)
                    if (glass) {
                        tapRouteControl("搜索机库")
                        val editor = Rect()
                        awaitAppState("机库搜索已展开并聚焦") { nodes ->
                            val input = nodes.firstOrNull { it.isEditable && it.isFocused }
                            input?.getBoundsInScreen(editor)
                            input != null && !editor.isEmpty && nodes.any { "关闭搜索" in names(it) }
                        }
                        val cancel = routeControl("关闭搜索")
                        // Cancel replaces a similarly sized outline menu glyph. The expanding editable
                        // area replaces the title and proves that the search surface actually opened.
                        stableFrame("$theme-search", listOf(editor, cancel)) { it.changed(rest, editor) > .06 }
                        tapRouteControl("关闭搜索")
                        routeControl("机库更多操作")
                        val closed = stableFrame(null, listOf(header)) { it.changed(rest, header) < .025 }
                        tapRouteControl("机库更多操作")
                        val parentRows = listOf(routeControl("导出机库"), routeControl("游戏日志"))
                        val primary = stableFrame("$theme-menu", parentRows) { frame ->
                            frame.changed(closed, more) > .025 && parentRows.all { frame.changed(closed, it) > .035 }
                        }
                        tapRouteControl("导出机库")
                        val childRows = listOf(routeControl("完整机库"), routeControl("CCU 清单"))
                        stableFrame("$theme-submenu", childRows) { frame ->
                            childRows.all { frame.changed(primary, it) > .035 }
                        }
                        // Dismiss a two-level menu by tapping outside its bounds.
                        val time = SystemClock.uptimeMillis()
                        val screen = context.resources.displayMetrics
                        val x = screen.widthPixels * .1f
                        val y = screen.heightPixels * .74f
                        motion(time,MotionEvent.ACTION_DOWN,x,y); motion(time,MotionEvent.ACTION_UP,x,y)
                        routeControl("搜索机库")
                        val start = routeControl("机库",true); val end = routeControl("商店",true)
                        val endIcon = iconArea(end)
                        val dockAtRest = stableFrame(null, listOf(start, end)) {
                            it.accent(homeIcon) > .025 && it.changed(closed, header) < .025
                        }
                        val down = SystemClock.uptimeMillis()
                        motion(down,MotionEvent.ACTION_DOWN,start.exactCenterX(),start.exactCenterY())
                        var released = false
                        try {
                            val raised = stableFrame("$theme-dock-pressed", listOf(start)) {
                                it.changed(dockAtRest, start) > .025
                            }
                            // A held lens crosses the next glyph before release.
                            // Multiple points exercise the same slop and velocity path as a finger.
                            for (step in 1..8) {
                                val progress = step / 10f
                                motion(down, MotionEvent.ACTION_MOVE,
                                    start.exactCenterX() + (end.exactCenterX() - start.exactCenterX()) * progress,
                                    start.exactCenterY())
                                SystemClock.sleep(16)
                            }
                            stableFrame("$theme-dock-dragged", listOf(homeIcon, endIcon)) { frame ->
                                frame.accent(endIcon) > raised.accent(endIcon) + .025 &&
                                    frame.accent(homeIcon) < raised.accent(homeIcon) - .025
                            }
                            motion(down,MotionEvent.ACTION_MOVE,end.exactCenterX(),end.exactCenterY())
                            motion(down,MotionEvent.ACTION_UP,end.exactCenterX(),end.exactCenterY())
                            released = true
                        } finally {
                            if (!released) motion(down, MotionEvent.ACTION_CANCEL, start.exactCenterX(), start.exactCenterY())
                        }
                    } else tapRouteControl("商店",true)
                    routeControl("搜索商品")
                    rootFrame("$theme-store", "商店", dark, icons)
                    tapRouteControl("终端",true)
                    routeControl("制造蓝图")
                    rootFrame("$theme-terminal", "终端", dark, icons)
                    tapRouteControl("我的",true)
                    routeControl("连接 RSI 账户")
                    rootFrame("$theme-profile", "我的", dark, icons)
                }
            }
        } finally {
            settings.save(original)
        }
    }
}
