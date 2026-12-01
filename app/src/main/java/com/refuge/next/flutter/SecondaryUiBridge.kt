package com.refuge.next.flutter

import com.refuge.next.BuildConfig
import com.refuge.next.data.*
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal typealias Args = Map<String, Any?>
internal fun Args.string(key: String) = this[key]?.toString().orEmpty()
internal fun Args.int(key: String, fallback: Int = 0) = string(key).toIntOrNull() ?: fallback
internal fun option(id: String, name: String = id) = mapOf("id" to id, "name" to name)
internal fun facet(id: String, label: String, values: Iterable<String>) = mapOf(
    "id" to id, "label" to label, "values" to values.filter(String::isNotBlank).distinct().sorted().map { option(it) })
internal fun section(title: String, rows: List<Pair<String, Any?>>) = mapOf("title" to title,
    "rows" to rows.filter { it.second != null && it.second.toString().isNotBlank() }.map { mapOf("label" to it.first, "value" to it.second.toString()) })
internal fun <T> List<T>.page(a: Args) = drop(a.int("offset").coerceAtLeast(0)).take(a.int("limit", 40).coerceIn(1, 120))

internal class SecondaryUiBridge(private val data: RefugeData) {
    private val knowledge by lazy { KnowledgeUiBridge(data) }
    private val erkul by lazy { ErkulUiBridge(data) }
    private val updater by lazy { GitHubUpdateRepository(data.context) }
    suspend fun call(method: String, a: Args): Any? = when (method) {
        "terminal.list", "terminal.detail" -> terminal(method, a)
        "knowledge.list", "knowledge.detail" -> knowledge.call(method, a)
        "erkul.get", "erkul.options", "erkul.change", "erkul.component" -> erkul.call(method, a)
        "profile.get" -> {
            val p = when {
                a["cacheOnly"] == true -> data.profile.awaitCachedProfile()
                a["refresh"] == true -> data.profile.refreshProfile()
                else -> data.profile.profile()
            }
            val presence = data.presence.cached(data.auth.currentAccountSnapshotKey())
            mapOf("handle" to p.handle, "displayName" to p.displayName, "avatarUrl" to p.avatarUrl, "city" to p.city,
                "rank" to p.rank, "level" to p.level, "email" to p.email, "username" to p.username,
                "isAuthenticated" to p.isAuthenticated, "presence" to presence.value.name, "presenceRevision" to presence.revision, "totalSpent" to p.totalSpent,
                "hangarValue" to p.hangarValue, "credit" to p.credit, "registerDate" to p.registerDate, "uec" to p.uec,
                "rec" to p.rec, "referralCode" to p.referralCode, "currentValue" to p.currentValue, "organizationId" to p.organizationId,
                "organizationName" to p.organizationName, "organizationRank" to p.organizationRank, "organizationLevel" to p.organizationLevel,
                "organizationImage" to p.organizationImage, "hasGamePackage" to p.hasGamePackage)
        }
        "profile.presence", "profile.readPresence" -> {
            val selected = if (method == "profile.presence") UserPresence.valueOf(a.string("value")) else null
            val result = data.presence.refresh(data.auth, selected)
            buildMap<String, Any> {
                put("presence", result.value.name); put("presenceRevision", result.revision)
                if (selected != null) put("synced", !result.pending)
            }
        }
        "tools.groups" -> mapOf("groups" to data.tools.groups().map { (title, items) -> mapOf("title" to title,
            "items" to items.map { mapOf("id" to it.id, "title" to it.title, "subtitle" to it.subtitle, "shortcutUrl" to it.shortcutUrl) }) })
        "tools.detail" -> {
            val id = a.string("id")
            val detail = if (a.string("input").isBlank()) data.tools.detail(id) else data.tools.query(id, a.string("input"))
            mapOf("title" to data.tools.groups().flatMap { it.second }.firstOrNull { it.id == id }?.title,
                "sections" to listOf(section("", detail.rows)), "externalUrl" to detail.externalUrl)
        }
        "settings.checkUpdate" -> {
            val release = updater.latestRelease()
            val newer = isNewerRelease(release.version, BuildConfig.VERSION_NAME)
            mapOf("message" to if (newer) "有新版本 " + release.version else "已是最新版本",
                "url" to release.pageUrl.takeIf { newer }, "version" to release.version, "notes" to release.notes, "hasApk" to (release.apkUrl != null))
        }
        "settings.install" -> installUpdate(a.string("version"))
        else -> error("不支持的操作")
    }

    private suspend fun installUpdate(confirmedVersion: String): Map<String,Any> {
        val activity = data.activity
        val release = updater.latestRelease()
        require(release.version == confirmedVersion && isNewerRelease(release.version,BuildConfig.VERSION_NAME)) { "版本已变更，请重新检查更新" }
        if (!activity.packageManager.canRequestPackageInstalls()) {
            withContext(Dispatchers.Main) {
                activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:"+activity.packageName)))
            }
            return mapOf("permissionRequired" to true)
        }
        val apk = updater.download(release)
        @Suppress("DEPRECATION")
        val pkg = activity.packageManager.getPackageArchiveInfo(apk.absolutePath,0)
        require(pkg?.packageName == activity.packageName && pkg.versionName == confirmedVersion) { "安装包与当前应用不匹配" }
        val uri = FileProvider.getUriForFile(activity,activity.packageName+".update-provider",apk)
        withContext(Dispatchers.Main) {
            activity.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri,"application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
        }
        return mapOf("message" to "已打开系统安装界面")
    }

    private suspend fun terminal(method: String, a: Args): Map<String, Any?> {
        val chinese = a["chinese"] as? Boolean ?: data.settings.load().translationEnabled
        val rows = when {
            a["refresh"] == true -> data.terminal.refreshItems()
            else -> data.terminal.awaitCachedItems().ifEmpty { data.terminal.items() }
        }
        if (method == "terminal.detail") {
            val key = a.string("id")
            val source = rows.firstOrNull { it.id == key } ?: rows.singleOrNull { it.className?.equals(key, true) == true }
                ?: error("百科暂无此组件")
            val item = data.terminal.detail(source)
                .localizedNames(chinese, data.translation)
            return mapOf("id" to item.id, "originalName" to source.name, "title" to item.name, "description" to item.description, "imageUrl" to item.imageUrl,
                "category" to item.category.name, "images" to item.imageUrls, "className" to item.className, "version" to item.sourceVersion,
                "sections" to listOf(section("资料", listOf("厂商" to item.manufacturer, "类型" to item.category.label,
                    "价格" to item.usd, "游戏内价格" to item.value))) + item.terminalSpecificationSections().map { section(it.title,it.rows) })
        }
        val cat = TerminalCategory.entries.firstOrNull { it.name == a.string("category") || it.label == a.string("category") }
        val subset = rows.filter { cat == null || it.category == cat }
        val keys = cat?.let(::terminalFacetKeys).orEmpty()
        val filters = a["filters"] as? Map<*, *>
        val q = a.string("query").trim()
        val visible = subset.filter { item ->
            keys.all { k -> filters?.get(k).let { it == null || it == "" || item.facetValue(k) == it } } &&
                (item.matchesTerminalQuery(q) || (chinese && item.localizedNames(true, data.translation).matchesTerminalQuery(q)))
        }.sortedWith(if (a["descending"] == true) compareByDescending { it.name } else compareBy { it.name })
        return mapOf("rows" to visible.page(a).map { it.localizedNames(chinese, data.translation) }.map { mapOf("id" to it.id, "name" to it.name, "manufacturer" to it.manufacturer,
            "imageUrl" to it.imageUrl, "className" to it.className, "tags" to it.tags, "value" to it.value, "usd" to it.usd) }, "total" to visible.size,
            "version" to subset.firstOrNull()?.sourceVersion, "facets" to keys.map { key ->
                val values = subset.mapNotNull { it.facetValue(key) }.filter(String::isNotBlank).distinct().sorted()
                mapOf("id" to key, "label" to key, "values" to values.map { value ->
                    option(value, if (chinese) data.translation.translate(translatedWikiValue(value)) else value)
                })
            })
    }
}
