package com.refuge.next.flutter

import com.refuge.next.BuildConfig
import org.json.JSONObject
import com.refuge.next.data.*
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.core.content.FileProvider
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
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

private val embeddedStats = mapOf(
    "电池尺寸" to "弹匣容量", "电池容量" to "弹匣容量", "Battery Size" to "弹匣容量",
    "Battery Capacity" to "弹匣容量", "有效范围" to "有效射程", "开火速率" to "射速",
    "射速" to "射速", "Rate of Fire" to "射速", "Rate of fire" to "射速",
    "有效射程" to "有效射程", "Effective Range" to "有效射程", "Effective range" to "有效射程",
    "弹匣容量" to "弹匣容量", "弹夹容量" to "弹匣容量", "Magazine Size" to "弹匣容量", "Magazine Capacity" to "弹匣容量",
)

/** The game description often starts with labelled specifications before its prose. */
internal fun terminalIntroduction(description: String): Pair<List<Pair<String, String>>, String> {
    val labels = setOf("制造商", "厂商", "物品类型", "类型", "尺寸", "等级", "分类", "类别", "附件", "可搭载附件", "Manufacturer", "Item type", "Item Type", "Type", "Size", "Grade", "Class") + embeddedStats.keys
    val lines = description.trim().lines()
    val facts = mutableListOf<Pair<String, String>>()
    // Translations may separate type, ammunition and attachments with blank lines.
    // Stop at the first prose line and preserve all subsequent paragraphs verbatim.
    for ((index, line) in lines.withIndex()) {
        if (line.isBlank()) continue
        val split = line.indexOfAny(charArrayOf(':', '：'))
        if (split <= 0 || line.substring(0, split).trim() !in labels)
            return facts to lines.drop(index).joinToString("\n").trim()
        facts += line.substring(0, split).trim() to line.substring(split + 1).trim()
    }
    return facts to ""
}

internal class SecondaryUiBridge(private val data: RefugeData) {
    private val illustrations by lazy { ShipGallery.read(data.context) }
    private val guide by lazy { StarGuide(data.context) }
    private val acquisition by lazy { Acquisition(data.context) }
    private val defenses by lazy {
        data.context.assets.open("data/defense_turrets.json").bufferedReader().use { JSONObject(it.readText()) }
    }
    private val armory by lazy { WeaponViews(data.context) }
    private val charts by lazy { ShipCharts(data.context) }
    private val field by lazy { FieldUiBridge(data, armory, charts, illustrations) }
    private val knowledge by lazy { KnowledgeUiBridge(data) }
    private val references by lazy { ReferenceUiBridge(data, guide, armory, illustrations) }
    private val erkul by lazy { ErkulUiBridge(data) }
    private val updater by lazy { GitHubUpdateRepository(data.context) }
    suspend fun call(method: String, a: Args): Any? = when (method) {
        "terminal.imageProxy" -> withContext(Dispatchers.IO) {
            // Dart IO does not inherit the Android network's proxy selector.
            val host = a.string("host")
            require(host in setOf("preview.redd.it", "cdn1.fleetviewer.link", "scorg.tools", "storage.ko-fi.com", "media.starcitizen.tools",
                "cdn2.flowcld.com","img.flowcld.com","star.lglrxg.com","loot-verse.com"))
            val route = java.net.ProxySelector.getDefault()?.select(java.net.URI("https://$host/"))?.firstOrNull()
            val address = route?.address() as? java.net.InetSocketAddress
            if (route?.type() == java.net.Proxy.Type.HTTP && address != null)
                "PROXY ${address.hostString}:${address.port}" else null
        }
        "terminal.shipPlate" -> withContext(Dispatchers.IO) {
            val id = a.int("id")
            val angle = a.string("angle")
            require(id > 0 && angle in setOf("top", "side"))
            try {
                val directory = HoloMesh.plateDirectory(id)
                data.context.assets.open("$directory/$id-$angle.webp").use { it.readBytes() }
            } catch (_: java.io.FileNotFoundException) { null }
        }
        "terminal.vehicleLinks" -> {
            val names = (a["names"] as? List<*>).orEmpty().filterIsInstance<String>()
                .filter(String::isNotBlank).distinct().take(160)
            val index = if (names.isEmpty()) emptyMap() else storeVehicleIndex(
                data.terminal.awaitCategory(TerminalCategory.VEHICLES),
                ErkulLoadoutRepository.shared(data.context)::hasLoadout,
            )
            names.mapNotNull { key -> index[key.storeVehicleKey()]?.let { id -> key to id } }.toMap()
        }
        // Resolve the same vehicle record used by the full article, before
        // indexing weapons, shops and factory loadouts. Never open a surface
        // on the bridge side. Its lifetime belongs to the visible Flutter card.
        "terminal.shipCard" -> withContext(Dispatchers.IO) {
            val key = a.string("id")
            val vehicles = data.terminal.awaitCategory(TerminalCategory.VEHICLES)
            val record = vehicles.firstOrNull { it.id == key }
                ?: vehicles.singleOrNull { it.className?.equals(key, true) == true }
                ?: return@withContext emptyMap<String, Any?>()
            val chinese = a["chinese"] as? Boolean ?: false
            val offers = data.market.offers()[record.id]
            mapOf(
                "id" to record.id, "className" to record.className,
                "category" to record.category.name, "originalName" to record.wikiName(false),
                "title" to record.localizedNames(chinese, data.translation).wikiName(chinese),
                "imageUrl" to illustrations.hero(record),
                "visuals" to illustrations.forShip(record),
                "hasShopTab" to offers.isNotEmpty(), "gameOffers" to offers.map { it.card(chinese) },
                "cargoCapacity" to StockFittings.shared(data.context).summary(record)?.number("cargo")?.toInt()?.takeIf { it > 0 },
            )
        }
        "terminal.gallery" -> illustrations.gallery(data.translation::translate)
        "terminal.region" -> withContext(Dispatchers.IO) {
            GalleryRegion.read(data.context.cacheDir, a.string("file"), a["area"] as? List<*> ?: emptyList<Any>())
        }
        "terminal.list", "terminal.detail" -> terminal(method, a)
        "terminal.search", "terminal.library", "terminal.bookmark", "terminal.visit", "terminal.clearRecent" -> references.call(method, a)
        "knowledge.list", "knowledge.detail", "knowledge.calculate" -> knowledge.call(method, a)
        "market.supply" -> {
            val fitting = a["fitting"] as? Map<*,*>
            if (fitting == null) field.call(method,a)
            else {
                val args = fitting.entries.associate { it.key.toString() to it.value }
                val needs = erkul.call("erkul.shopping",args)
                field.call(method, a + ("needs" to needs))
            }
        }
        "market.routes", "market.options", "market.goods", "market.retail", "market.article", "market.cargo", "market.refresh", "market.offers",
        "mining.list", "mining.ore", "mining.refineries", "mining.equipment", "mining.recipes" -> field.call(method, a)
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
                "sections" to listOf(section("", detail.rows.filterNot { it.first == "账户变更" || it.first == "外部跳转" })), "externalUrl" to detail.externalUrl)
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
        val chinese = a["chinese"] as? Boolean ?: data.settings.load().let { it.translationEnabled && !it.english }
        val detail = method == "terminal.detail"
        val refresh = a["refresh"] == true
        val cat = TerminalCategory.entries.firstOrNull { it.name == a.string("category") || it.label == a.string("category") }
        val equipment = cat !in setOf(TerminalCategory.VEHICLES, TerminalCategory.PERSONAL, TerminalCategory.ATTACHMENTS)
        val repo = ErkulLoadoutRepository.shared(data.context)
        val (wiki, catalog) = coroutineScope {
            val erkulIndex = async { if (equipment) repo.equipmentCatalog("LIVE", refresh) else null }
            val wikiRows = when {
                !detail && cat != null && refresh -> data.terminal.refreshCategory(cat,a["automatic"] == true)
                // Ship details resolve their installed equipment across categories.
                // A weapon or component and its variants all live in its own category.
                cat != null && (!detail || cat != TerminalCategory.VEHICLES) -> data.terminal.awaitCategory(cat)
                !detail && refresh -> data.terminal.refreshItems()
                else -> data.terminal.awaitCachedItems().ifEmpty { data.terminal.items() }
            }
            wikiRows.filterNot { it.isWikeloEdition() } to erkulIndex.await()
        }
        val directory = canonicalDirectory(wiki, repo::hasLoadout)
        val rows = if (catalog == null) directory else directory.map(catalog::currentEquipment) + additionalErkulEquipment(directory, catalog)
        if (detail) {
            val key = a.string("id")
            val source = rows.firstOrNull { it.id == key } ?: wiki.firstOrNull { it.id == key } ?: rows.singleOrNull { it.className?.equals(key, true) == true }
                ?: error("百科暂无此组件")
            val gameOffers = data.market.offers()[source.id]
            val hasPrices = gameOffers.any { it.type != "rent" }
            val canHaveShops = !hasPrices && source.category !in setOf(TerminalCategory.VEHICLES, TerminalCategory.PERSONAL, TerminalCategory.ATTACHMENTS)
            val (record, shops) = coroutineScope {
                val snapshot = async { if (canHaveShops) repo.prices(refresh) else null }
                val raw = wiki.firstOrNull { it.id == source.id }
                val remote = if (a["cacheOnly"] == true || raw == null) source else data.terminal.detail(raw)
                val record = catalog?.currentEquipment(remote) ?: remote
                record to snapshot.await()
            }
            val item = record.localizedNames(chinese, data.translation)
            val part = catalog?.referenceEquipment(record)
            val rating = if (equipment) EquipmentRating.read(part,record) else null
            val quotes = if (hasPrices) emptyList() else equipmentPurchaseSections(shops, record.id, "LIVE", if (part != null) catalog.version else record.sourceVersion, item.shops)
            val description = if (data.settings.load().english) item.englishDescription ?: item.description else item.description
            val (facts, prose) = terminalIntroduction(description)
            val overview = buildList {
                addAll(facts)
                if (facts.none { it.first in setOf("制造商", "厂商", "Manufacturer") }) add("厂商" to item.manufacturer)
                if (facts.none { it.first in setOf("物品类型", "类型", "Item type", "Type") }) add("类型" to item.category.label)
                if (item.usd != "—") add("价格" to item.usd)
                val cheapest = gameOffers.firstOrNull { it.type != "rent" }?.price ?: item.shops.minOfOrNull { it.price }
                if (cheapest != null)
                    add("游戏内最低价" to (java.text.NumberFormat.getNumberInstance(java.util.Locale.US).format(cheapest) + " aUEC"))
                else if (item.value != "—") add("游戏内价格" to item.value)
            }
            val visuals = if (record.category == TerminalCategory.VEHICLES) {
                illustrations.forShip(record, shipDimensionsFor(record, data.context))
            } else null
            val variants = if (visuals != null) wiki.filter {
                it.wikiFamilyKey() == record.wikiFamilyKey() && !it.className.orEmpty().endsWith("_Display", true)
            }.distinctBy { it.className ?: it.id } else emptyList()
            val chartData = if (visuals == null) null else charts.forShip(record, repo)
            val defaults = factoryStatsFor(record, data.context).toMutableMap()
            (chartData?.get("capacity") as? Int)?.let { defaults["货舱容量"] = "$it SCU" }
            val specs = wikiReferenceSections(item, overview, part?.let(::erkulComponentRows).orEmpty(), defaults)
            val equipmentRows = factoryEquipmentFor(record, directory, catalog, chinese, data.translation, data.context)
            val loot = if (visuals == null) acquisition.record(record) else null
            val falloff = loot?.optJSONArray("falloff")?.let { curve ->
                (0 until curve.length()).map { curve.getDouble(it) }
            }
            val weapon = if (visuals == null) armory.view(record) else null
            fun family(v: TerminalItem) = armory.family(v) ?: gunFamily(v)
            val group = if (visuals == null) family(record) else null
            fun recipes(v: TerminalItem) =
                TerminalKnowledgeRepository.shared(data.context).blueprintFor(v.className.orEmpty()).map {
                    mapOf("id" to it.getLong("id").toString(), "name" to armory.blueprintName(it,chinese),
                        "photo" to armory.blueprintPhoto(it), "imageUrl" to it.optString("thumbnailUrl"))
                }
            val skins = if (group == null) emptyList() else directory.filter { family(it)==group && !it.className.orEmpty().endsWith("_test_inf_ammo") }
                .sortedBy { it.className?.lowercase()!=group }.distinctBy {
                    armory.photo(it) ?: it.imageUrl ?: it.id
                }.map { skin ->
                    val named = skin.localizedNames(chinese,data.translation)
                    mapOf("id" to skin.id,"name" to named.name,"selected" to (skin.id==record.id),
                        "photo" to armory.photo(skin), "plans" to recipes(skin),
                        "imageUrl" to (guide.image(skin) ?: skin.imageUrl ?: "https://cdn2.flowcld.com/uifimages/${skin.id}.png?size=preview"))
                }
            val plans = if (visuals == null) recipes(item) else emptyList()
            val baseGroups = if (loot == null) emptyList() else acquisition.groups(loot,chinese,data.translation::translate,quotes.isEmpty() && !hasPrices)
            val places = (if (chinese && visuals == null) guide.supplement(record,baseGroups,quotes.isEmpty() && !hasPrices) else baseGroups)
                .map { group -> mapOf("title" to group.name,"rows" to group.rows.map {
                    mapOf("label" to it.first, "value" to it.second)
                }) }
            return mapOf("id" to item.id, "originalName" to source.wikiName(false), "title" to item.wikiName(chinese), "description" to prose,
                "rating" to (rating?.label(data.settings.load().english) ?: armamentMark(part, data.settings.load().english)), "size" to (item.size ?: part?.number("size")?.toInt()),
                "imageUrl" to if (record.category == TerminalCategory.VEHICLES) illustrations.hero(record) else guide.image(record) ?: item.imageUrl,
                "fallbackImage" to item.imageUrl,
                "category" to item.category.name, "photo" to if (visuals == null) armory.photo(item) else null, "images" to item.imageUrls,
                "visuals" to visuals, "weaponView" to weapon,
                "lowestPrice" to overview.firstOrNull { it.first == "游戏内最低价" || it.first == "游戏内价格" }?.second,
                "charts" to chartData,
                "gameOffers" to gameOffers.map { it.card(chinese) },
                "cargoCapacity" to StockFittings.shared(data.context).summary(record)?.number("cargo")?.toInt()?.takeIf { it > 0 },
                "maxBox" to (chartData?.get("capacity") as? Int)?.let { charts.largestBox(record,it) },
                "variants" to if (variants.size <= 1) emptyList() else variants.map {
                    mapOf("id" to it.id, "name" to it.variantLabel(!data.settings.load().english),
                        "imageUrl" to illustrations.hero(it, preview = true), "selected" to (it.id == record.id))
                },
                "stockShips" to stockShipsFor(record, directory, catalog, chinese, data.translation, data.context),
                "factoryEquipment" to equipmentRows,
                "armor" to if (record.category != TerminalCategory.VEHICLES) null else {
                    val live = catalog?.takeIf { it.branch == "LIVE" }
                        ?: ErkulLoadoutRepository.shared(data.context).cachedCatalog("LIVE")
                    val hull = live?.ships?.singleOrNull { it.optString("ref").equals(record.id, true) }
                    val current = if (live == null || hull == null) null
                        else armorProfile(hull, live.version, live.components.values, chinese, data.translation, defenses)
                    current ?: StockFittings.shared(data.context).let { stock ->
                        stock.summary(record)?.let { armorProfile(it, stock.version, stock.weapons, chinese, data.translation, defenses) }
                    }
                },
                "offers" to if (visuals == null) emptyList() else data.store.awaitCachedProducts().filter {
                    it.relatedTo(record)
                }.map { mapOf("id" to it.id, "name" to if (chinese) data.translation.translate(it.title) else it.title,
                    "imageUrl" to it.imageUrl, "price" to formatHangarCents(it.priceCents),
                    "paint" to (it.category == StoreCategory.PAINTS)) },
                "className" to item.className, "source" to if (part == null) "Star Citizen Wiki" else "Erkul",
                "version" to item.sourceVersion,
                "hasShopTab" to (gameOffers.isNotEmpty() || canHaveShops || quotes.isNotEmpty() || places.isNotEmpty() || plans.isNotEmpty()),
                "skins" to skins, "plans" to plans, "falloff" to falloff,
                "acquisition" to places, "lootVersion" to loot?.let { acquisition.version },
                "finderUrl" to if (canHaveShops) erkulFinderUrl(part?.optString("className") ?: item.className) else null,
                "shopSections" to quotes,
                "sections" to specs.mapNotNull { group ->
                    val fields = (group["rows"] as List<*>).filterNot { row ->
                        val label = (row as Map<*, *>)["label"]
                        (gameOffers.isNotEmpty() && label in setOf("游戏内价格","游戏内最低价")) ||
                        (falloff != null && label in listOf("物理初始伤害","物理衰减起点","物理最低伤害","最低物理伤害","每米衰减","伤害衰减")) ||
                        (rating != null && (label in setOf("厂商","分类","等级","规格","类别") ||
                            label == "尺寸" && (item.size != null || part?.number("size") != null))) ||
                        (visuals?.get("dimensions") != null && label in listOf("长度","宽度","高度")) ||
                            (equipmentRows.isNotEmpty() && group["title"] == "原厂组件")
                    }
                    (group + ("rows" to fields)).takeIf { fields.isNotEmpty() }
                })
        }
        val filtered = rows.filter { cat == null || it.category == cat }.filterNot {
            it.category == TerminalCategory.PERSONAL && (it.className == "vlk_spewgun_ballistic_reference" ||
                it.className.orEmpty().endsWith("_test_inf_ammo"))
        }
        val subset = if (catalog == null) filtered else currentCatalogRows(filtered, catalog.version)
        val english = data.settings.load().english
        val ratings = if (!equipment) emptyMap() else buildMap {
            for (row in subset) {
                val rating = EquipmentRating.read(catalog?.referenceEquipment(row), row) ?: continue
                put(row.id, rating)
            }
        }
        fun facet(item: TerminalItem, key: String): String? {
            val rating = ratings[item.id] ?: return item.facetValue(key)
            return when (key) {
                "类别" -> rating.kind.name
                "等级" -> rating.grade
                else -> item.facetValue(key)
            }
        }
        val keys = (cat?.let(::terminalFacetKeys).orEmpty() +
            if (ratings.isEmpty()) emptyList() else listOf("类别", "等级")).distinct()
        val filters = a["filters"] as? Map<*, *>
        val constraint = if (equipment) RatingQuery(a.string("query")) else null
        val query = constraint?.words ?: BilingualQuery(a.string("query"))
        val matches = subset.filter { item ->
            (constraint?.rating == null || constraint.rating == ratings[item.id]) &&
            keys.all { k -> filters?.get(k).let { it == null || it == "" || facet(item,k) == it } } &&
                (query.empty || item.localizedNames(true, data.translation).let { translated ->
                    query.matches(listOf(item.wikiName(false), item.wikiName(true), item.name, item.className, guide.chineseName(item), item.filterAttributes["inventoryName"], item.manufacturer, translated.name, translated.manufacturer, ratings[item.id]?.terms, item.size?.let { "S$it" }) + item.tags + translated.tags)
                })
        }.sortedWith(if (a["descending"] == true) compareByDescending { it.name } else compareBy { it.name })
        val visible = if (cat == TerminalCategory.PERSONAL) displayWeaponRows(matches) else matches
        val money = java.text.NumberFormat.getNumberInstance(java.util.Locale.US)
        val inGame = if (cat != TerminalCategory.VEHICLES) data.market.offers() else null
        return mapOf("rows" to visible.page(a).map { original ->
            val it = original.localizedNames(chinese, data.translation)
            val part = if (equipment) catalog?.referenceEquipment(original) else null
            mapOf("id" to it.id, "category" to original.category.name,
            "name" to it.wikiName(chinese), "manufacturer" to it.manufacturer,
            "rating" to (ratings[it.id]?.label(english) ?: armamentMark(part, english)), "size" to it.size,
            "metrics" to part?.let { moduleMetrics(it, english) },
            "gun" to armory.summary(original), "photo" to armory.photo(original), "imageUrl" to if (original.category == TerminalCategory.VEHICLES) illustrations.hero(original, preview = true) else guide.image(original) ?: it.imageUrl, "fallbackImage" to it.imageUrl, "className" to it.className, "tags" to it.tags,
            "value" to (inGame?.get(it.id)?.firstOrNull { row -> row.type == "item" }?.let { price ->
                money.format(price.price) + " aUEC"
            } ?: it.value), "usd" to it.usd) }, "total" to visible.size,
            "version" to subset.firstOrNull()?.sourceVersion, "facets" to keys.map { key ->
                val values = subset.mapNotNull { facet(it,key) }.filter(String::isNotBlank).distinct().sorted()
                mapOf("id" to key, "label" to key, "values" to values.map { value ->
                    val kind = if (key == "类别") EquipmentClass.from(value) else null
                    option(value, when {
                        kind != null -> if (english) kind.name else kind.zh
                        chinese -> data.translation.translate(translatedWikiValue(value))
                        else -> value
                    })
                })
            })
    }
}

internal fun TerminalItem.wikiName(chinese: Boolean) =
    if (category == TerminalCategory.VEHICLES && name.equals("600i", true))
        (if (chinese) "600i 探索版" else "600i Explorer") else name


internal fun wikiReferenceSections(item: TerminalItem, overview: List<Pair<String, String>>, equipment: List<Pair<String,String>>, stock: Map<String,String> = emptyMap()): List<Map<String,Any>> {
    val groups = linkedMapOf<String, MutableList<Pair<String,String>>>()
    val seen = mutableSetOf<String>()
    val provided = item.details.map { it.first }.toSet()
    val priced = overview.any { it.first == "游戏内最低价" || it.first == "游戏内价格" }
    fun collect(group: String, label: String, value: String) {
        if (label.isBlank() || value.isBlank() || value == "—" || label in setOf("Star Citizen Wiki","游戏版本","版本","Version")) return
        if (label in setOf("UUID", "内部名称", "可飞行版本", "Class name")) return
        if (label == "乘员" && "最低船员" in provided && "最大船员" in provided) return
        if (label == "可购买" && priced || label == "可租赁" && value == "—") return
        if (label == "质量" && "船体质量" in provided) return
        if (label == "工作站" && "船员席位" in provided) return
        val key = when (label) {
            "Internal cargo" -> if ("货舱容量" in provided && "外部货物" !in provided) return else "舰内货舱"
            "Weapon racks" -> "装备架"
            "Warbond 售价" -> "战争债券价"
            "可购买时间" -> "发售方式"
            "每发伤害" -> "单发伤害"
            "弹道射程" -> "射程"
            "制造商", "Manufacturer" -> "厂商"
            "Size" -> "尺寸"
            "类别" -> if (item.category == TerminalCategory.PERSONAL && overview.any { it.first == "分类" &&
                (it.second == value || (it.second == "实弹" && value == "Ballistic") || (it.second == "能量" && value == "Energy"))
            }) return else label
            "Grade" -> "等级"
            "Item type", "物品类型" -> "类型"
            "索赔时间" -> "理赔时间"
            "加快索赔" -> "加急时间"
            "货舱" -> "货舱容量"
            "标准售价" -> "价格"
            else -> label
        }
        if (key == "子类别" && item.details.any { it.first == "分类" && it.second == value }) return
        if (key == "弹匣容量" && value == "0") return
        val target = when (key) {
            "发布年份", "公布日期", "概念销售", "发售方式", "战争债券价" -> "舰船档案"
            "舰内货舱", "储物", "装备架", "床位", "货舱容量", "最大货箱" -> "船员与载运"
            else -> group
        }
        val display = when (value) {
            "Heavy Gunship" -> "重型炮艇"
            else -> value
        }
        if (seen.add(key)) groups.getOrPut(target) { mutableListOf() }.add(key.removePrefix("原厂组件／") to display)
    }
    for ((label,value) in stock) collect(when(label) {
        "船体生命", "护盾容量", "装甲生命" -> "生命与防护"
        "爆发 DPS" -> "原厂火力"
        else -> "飞行性能"
    }, label, value)
    for ((label,value) in overview) if (label !in embeddedStats) collect("资料",label,value)
    // Give matched LIVE weapon figures the same precedence as the fitting calculator.
    for ((label,value) in equipment) if (label in setOf("爆发 DPS","射程","单发伤害","射速","护盾容量","护盾回复"))
        collect("组件性能",label,value)
    for (group in item.terminalSpecificationSections()) for ((label,value) in group.rows) {
        collect(terminalGameGroup(label) ?: group.title,label,value)
    }
    for ((label,value) in equipment) collect("组件性能",label,value)
    // Localized lore often embeds older numbers before the actual description.
    for ((label,value) in overview) embeddedStats[label]?.let { collect("基本信息",it,value) }
    val order = listOf("资料", "生命与防护", "飞行性能", "姿态机动", "基本信息", "船员与载运", "燃料与量子航行", "原厂配置", "原厂组件", "信号与系统", "保险理赔", "物理属性", "舰船档案")
    val entries = if (item.category == TerminalCategory.VEHICLES)
        groups.entries.sortedBy { order.indexOf(it.key).takeIf { index -> index >= 0 } ?: order.size }
        else groups.entries
    return entries.map { (title,rows) -> section(title,rows) }
}
