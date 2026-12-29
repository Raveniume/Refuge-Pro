package com.refuge.next.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/** Public game references use a separate client: RSI cookies and tokens never leave RSI. */
internal class TerminalKnowledgeRepository(context: Context) {
    companion object {
        @Volatile private var instance: TerminalKnowledgeRepository? = null
        fun shared(context: Context): TerminalKnowledgeRepository = instance ?: synchronized(this) {
            instance ?: TerminalKnowledgeRepository(context.applicationContext).also { instance = it }
        }
    }
    @Volatile private var missionSnapshot: MissionCatalog? = null
    private val missionLock = Mutex()
    private val directory = File(context.filesDir, "terminal-knowledge").apply { mkdirs() }
    private val client = OkHttpClient.Builder().recordNetwork().connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS).build()

    private fun cacheKey(value: String): String = MessageDigest.getInstance("SHA-256")
        .digest(value.toByteArray()).joinToString("") { "%02x".format(it) }.take(24)

    fun currentMissionCatalog(): MissionCatalog? = missionSnapshot

    val craftDirectory by lazy { CraftDirectory(readFieldAsset(context.applicationContext, "recipes")) }
    private val assets = context.assets
    private val blueprints by lazy {
        assets.open("data/blueprints_live.json").bufferedReader().use { JSONObject(it.readText()) }
    }
    private val icons by lazy {
        assets.open("data/material_icons.json").bufferedReader().use { JSONObject(it.readText()) }
    }
    fun materialIcon(option: JSONObject, version: String): String? {
        val guid=option.opt("materialGuid") as? String ?: return null
        return if (icons.optString("version")==version) icons.obj("icons").opt(guid) as? String else null
    }
    internal val blueprintRecords by lazy { blueprints.objects("rows") }
    private val byGuid by lazy { blueprintRecords.associateBy { it.optString("recordGuid").lowercase() } }
    private val byClass by lazy { blueprintRecords.groupBy { it.optString("internalName").lowercase() } }
    private val byId by lazy { blueprintRecords.associateBy { it.getLong("id") } }
    fun blueprintByGuid(guid: String, version: String) = byGuid[guid.lowercase()]?.takeIf {
        matchingKnowledgeVersions(blueprints.getString("version"),version)
    }
    fun blueprintFor(cls: String) = byClass[cls.lowercase()].orEmpty()
    fun summary(id: Long, version: String) = byId[id]?.takeIf { blueprints.optString("version")==version }

    @Synchronized fun cachedMissionCatalog(): MissionCatalog? {
        missionSnapshot?.let { return it }
        // A matching APK already contains the full localized projection. Avoid
        // decoding a large raw snapshot again for every search / category.
        updatedMissions?.let { saved ->
            missionSnapshot = saved
            return saved
        }
        val bundled = assets.open("data/missions_live.json").bufferedReader().use { JSONObject(it.readText()) }
        val game = bundled.getJSONObject("game")
        return MissionCatalog(game.getString("version"),game,bundled.getJSONObject("language")).also { missionSnapshot = it }
    }

    private val bundledBuild by lazy {
        assets.open("data/reference_build.txt").bufferedReader().use { it.readText().trim() }
    }

    private val updatedMissions by lazy { savedMissions() }

    internal fun hasNewerMissions(): Boolean {
        val current = missionSnapshot ?: updatedMissions ?: return false
        return buildNumber(current.version) > buildNumber(bundledBuild)
    }

    private fun savedMissions(): MissionCatalog? = runCatching {
        val versionsFile = File(directory, "mission-versions.json")
        if (!versionsFile.isFile) return@runCatching null
        val versions = JSONArray(versionsFile.readText())
        val selected = versions.objects().firstOrNull { it.optString("version").contains("-live.", true) } ?: return@runCatching null
        val version = selected.optString("version")
        if (buildNumber(version) <= buildNumber(bundledBuild)) return@runCatching null
        val filename = selected.optString("file")
        if (!validMissionFilename(filename)) return@runCatching null
        val sourceFile = File(directory, filename)
        if (!sourceFile.isFile) return@runCatching null
        val source = readMissionSource(sourceFile, version)
        val language = File(directory, "mission-zh.json").takeIf { it.isFile }
            ?.let { runCatching { readMissionLanguage(it) }.getOrNull() }
        MissionCatalog(version, source, language)
    }.getOrNull()

    fun cachedBlueprintPage(query: String, category: String, page: Int, rewardOnly: Boolean): BlueprintPage {
        val saved = savedBlueprintPage(query,category,page,rewardOnly)
        val version = blueprints.getString("version")
        if (saved != null && isNewerRelease(saved.version, version)) return saved
        return packagedPage(query, category, page, rewardOnly)
    }

    private fun packagedPage(query: String, category: String, page: Int, rewardOnly: Boolean): BlueprintPage {
        val version = blueprints.getString("version")
        val terms = BilingualQuery(query)
        val rows = blueprintRecords.filter { row ->
            (category.isEmpty() || row.optString("categoryName")==category) && (!rewardOnly || row.optBoolean("isReward")) &&
                (terms.empty || terms.matches(listOf(row.optString("blueprintName"),row.optString("blueprintNameCn"),row.optString("internalName"))))
        }
        return BlueprintPage(rows.drop((page-1).coerceAtLeast(0)*40).take(40),rows.size,version,localOrder = true)
    }

    /** A page boundary must not change from server order to APK order. If the
     * first slice matches exactly, serve following pages from disk offline. */
    suspend fun blueprintListing(
        query: String, category: String, page: Int, rewardOnly: Boolean, refresh: Boolean, token: String,
    ): BlueprintPage {
        if (token.isNotEmpty()) {
            val continuation = if (token.startsWith("local/")) packagedPage(query,category,page,rewardOnly)
                else savedBlueprintPage(query,category,page,rewardOnly)?.takeIf { it.pageToken == token }
                    ?: blueprints(query,category,page,rewardOnly,refresh = true)
            check(continuation.pageToken == token) { "蓝图列表已变更，请重试" }
            return continuation
        }
        if (!refresh) return cachedBlueprintPage(query,category,page,rewardOnly)
        val updated = blueprints(query,category,page,rewardOnly,refresh = true)
        return updated.withLocalContinuation(packagedPage(query,category,page,rewardOnly))
    }

    private fun savedBlueprintPage(query: String, category: String, page: Int, rewardOnly: Boolean): BlueprintPage? = runCatching {
        val mixed = BilingualQuery(query).serviceKeyword != null
        val file = blueprintListFile(query, category, if (mixed) 0 else page, rewardOnly)
        if (!file.isFile) return@runCatching null
        val cached = JSONObject(file.readText())
        val rows = cached.objects("rows")
        BlueprintPage(if (mixed) rows.drop((page - 1) * 40).take(40) else rows,
            cached.optInt("total"), cached.optString("version"))
    }.getOrNull()

    private fun blueprintListFile(query: String, category: String, page: Int, rewardOnly: Boolean): File =
        File(directory, "blueprints-${cacheKey("$query|$category|$page|$rewardOnly")}.json")


    fun cachedBlueprint(id: Long): JSONObject? {
        val version = blueprints.getString("version")
        val stub = byId[id]
        val disk = runCatching {
            val file = File(directory, "blueprint-$id.json")
            if (!file.isFile || file.length() !in 1L..2_000_000L) return@runCatching null
            val saved = JSONObject(file.readText())
            val revision = saved.getString("_cacheVersion")
            if (isNewerRelease(version, revision)) return@runCatching null
            checkedBlueprint(saved, id, revision, stub)
        }.getOrNull()
        return disk ?: stub?.let { craftDirectory.detail(it, version) }
    }

    private fun readFresh(url: String): String = client.newCall(Request.Builder().url(url).build()).execute().use {
        check(it.isSuccessful) { "资料服务暂时不可用（${it.code}）" }
        it.body?.string() ?: error("资料响应为空")
    }

    private fun validMissionFilename(filename: String) = Regex("[A-Za-z0-9_.-]+[.]json").matches(filename)

    private fun <T : Any> downloadMissionFile(url: String, target: File, parse: (File) -> T?): T? {
        val pending = File.createTempFile("mission-", ".pending", directory)
        try {
            client.newCall(Request.Builder().url(url).build()).execute().use { response ->
                check(response.isSuccessful) { "任务资料暂时不可用（${response.code}）" }
                val body = response.body ?: error("任务资料为空")
                pending.outputStream().use { output -> body.byteStream().copyTo(output) }
            }
            val parsed = parse(pending) ?: return null
            check(pending.renameTo(target)) { "任务缓存保存失败" }
            return parsed
        } finally {
            pending.delete()
        }
    }

    suspend fun missions(): MissionCatalog = withContext(Dispatchers.IO) {
        missionLock.withLock {
            val cached = cachedMissionCatalog()
            val versions = JSONArray(readFresh("https://scmdb.net/data/versions.json"))
            val selected = versions.objects().firstOrNull { it.optString("version").contains("-live.", true) }
                ?: error("暂无 LIVE 任务")
            val version = selected.getString("version")
            check(buildNumber(version) >= buildNumber(cached?.version)) { "任务服务版本较旧" }
            val filename = selected.getString("file")
            require(validMissionFilename(filename))
            val matching = cached?.takeIf { it.version.equals(version, true) }
            if (matching?.language?.optString("version").equals(version, true)) return@withLock matching!!
            val source = matching?.source ?: checkNotNull(
                downloadMissionFile("https://scmdb.net/data/$filename", File(directory, filename)) { readMissionSource(it, version) }
            )
            val languageUrl = "https://raw.githubusercontent.com/Walkersifolia/SCMDB_zh_cn/main/lang-zh_CN-live.json"
            val language = runCatching {
                downloadMissionFile(languageUrl, File(directory, "mission-zh.json")) { readMissionLanguage(it) }
            }.getOrNull() ?: matching?.language
            File(directory, "mission-versions.json").replaceReferenceSnapshot(versions.toString())
            MissionCatalog(version, source, language).also { missionSnapshot = it }
        }
    }

    private fun scm(path: String, params: Map<String, String> = emptyMap()): JSONObject {
        val url = "https://scm.flowcld.com/app-api/$path".toHttpUrl().newBuilder()
        params.forEach { (key, value) -> url.addQueryParameter(key, value) }
        val request = Request.Builder().url(url.build()).header("Accept", "application/json").build()
        return client.newCall(request).execute().use { response ->
            check(response.isSuccessful) { "蓝图服务暂时不可用（${response.code}）" }
            check(response.request.url.host == request.url.host && response.request.url.isHttps &&
                response.header("cf-mitigated") != "challenge") { "蓝图服务未返回资料" }
            parseBlueprintResponse(response.body?.contentType()?.subtype, response.body?.string().orEmpty())
        }
    }

    private fun blueprintVersion(): String {
        val version = scm("system/website/config").optString("gameVersion")
        check(version.isNotBlank() && !version.equals("null", true)) { "蓝图版本号为空" }
        return version
    }

    suspend fun blueprints(query: String, category: String, page: Int, rewardOnly: Boolean, refresh: Boolean = false): BlueprintPage = withContext(Dispatchers.IO) {
        val params = mutableMapOf("pageNo" to "$page", "pageSize" to "40", "usageMode" to "fabricate")
        if (query.isNotBlank()) params["keyword"] = query.trim()
        if (category.isNotBlank()) params["categoryName"] = category
        if (rewardOnly) params["isReward"] = "true"
        val version = blueprintVersion()
        check(!isNewerRelease(blueprints.getString("version"),version)) { "蓝图服务版本较旧" }
        if (!refresh) cachedBlueprintPage(query, category, page, rewardOnly).takeIf { it.version == version }
            ?.let { return@withContext it }
        val terms = BilingualQuery(query)
        val keyword = terms.serviceKeyword
        if (keyword != null) {
            params["keyword"] = keyword
            val matches = mutableListOf<JSONObject>()
            var scanned = 0
            var candidatePage = 1
            do {
                params["pageNo"] = candidatePage.toString()
                val candidates = scm("product/blueprint/page", params)
                val chunk = candidates.getJSONArray("list").objects()
                val expected = candidates.getInt("total")
                check(chunk.isNotEmpty() || scanned >= expected) { "蓝图列表已变更，请重试" }
                matches += chunk.filter { row -> terms.matches(listOf(
                    row.optString("blueprintName"), row.optString("blueprintNameCn"), row.optString("internalName")
                )) }
                scanned += chunk.size
                candidatePage++
            } while (scanned < expected)
            val unique = matches.distinctBy { it.getLong("id") }
            blueprintListFile(query, category, 0, rewardOnly).replaceReferenceSnapshot(
                JSONObject().put("version", version).put("total", unique.size).put("rows", JSONArray(unique)).toString()
            )
            return@withContext BlueprintPage(unique.drop((page - 1) * 40).take(40), unique.size, version)
        }
        val data = scm("product/blueprint/page", params)
        val rows = data.getJSONArray("list")
        val total = data.getInt("total")
        check(total >= 0 && rows.length() == (total - (page-1)*40).coerceIn(0,40) &&
            rows.objects().map { it.getLong("id") }.distinct().size == rows.length()) {
            "蓝图列表已变更，请重试"
        }
        blueprintListFile(query, category, page, rewardOnly).replaceReferenceSnapshot(
            JSONObject().put("version", version).put("total", total).put("rows", rows).toString()
        )
        BlueprintPage(rows.objects(), total, version)
    }

    suspend fun blueprint(id: Long, refresh: Boolean = false): JSONObject = withContext(Dispatchers.IO) {
        val version = blueprintVersion()
        check(!isNewerRelease(blueprints.getString("version"),version)) { "蓝图服务版本较旧" }
        if (!refresh) cachedBlueprint(id)?.takeIf { it.optString("_cacheVersion") == version }?.let { return@withContext it }
        val data = scm("product/blueprint/get-detail", mapOf("id" to "$id"))
        checkedBlueprint(data, id, version, byId[id])
        File(directory, "blueprint-$id.json").replaceReferenceSnapshot(data.toString())
        data
    }
}

internal fun parseBlueprintResponse(subtype: String?, body: String): JSONObject {
    check(subtype.equals("json", true) || subtype?.endsWith("+json", true) == true) { "蓝图服务未返回资料" }
    val result = JSONObject(body)
    check(result.opt("code") == 0) { "蓝图服务未能返回资料，请重试" }
    return result.getJSONObject("data")
}

/** Write in the destination directory so readers see only complete JSON snapshots. */
internal fun File.replaceReferenceSnapshot(json: String) {
    val pending = File.createTempFile("snapshot-", ".pending", parentFile)
    try {
        pending.writeText(json)
        check(pending.renameTo(this)) { "资料缓存保存失败" }
    } finally {
        pending.delete()
    }
}

// SCM publishes a release number, SCMDB also identifies the LIVE build.
internal fun matchingKnowledgeVersions(scm: String, db: String): Boolean {
    if (!db.contains("-live.",true)) return false
    return if ('-' in scm) sameEquipmentBuild(scm,db) else scm.isNotBlank() && scm == db.lowercase().substringBefore("-live.")
}

internal data class BlueprintPage(
    val rows: List<JSONObject>, val total: Int, val version: String = "", val localOrder: Boolean = false,
) {
    val pageToken get() = (if (localOrder) "local/" else "online/") + "$version/$total"
    fun withLocalContinuation(packaged: BlueprintPage) = copy(localOrder =
        version == packaged.version && total == packaged.total &&
            rows.map { it.getLong("id") } == packaged.rows.map { it.getLong("id") })
}

/**
 * Only packaged contracts have shared values. Keep the immutable arrays and
 * reputation objects shared after decoding, including for repeated missions.
 * Downloaded source records still use the original schema.
 */
private fun missionRecords(game: JSONObject, language: JSONObject?):List<JSONObject> {
    val rows = game.objects("contracts")
    val shared = game.optJSONObject("_shared") ?: return rows
    val tables = shared.keys().asSequence().associateWith { shared.getJSONArray(it) }
    for (row in rows) {
        for ((key, table) in tables) {
            val index = row.opt(key) as? Number ?: continue
            row.put(key, table.get(index.toInt()))
        }
        if (row.opt("description") == true) {
            val key = row.optString("descriptionLocKey").ifBlank { row.getString("descriptionKey") }.removePrefix("@")
            row.put("description", requireNotNull(language).getJSONObject("keys").getJSONObject(key).getString("en"))
        }
    }
    return rows
}

internal class MissionCatalog(val version: String, val source: JSONObject, val language: JSONObject?) {
    val missions = missionRecords(source,language)
    private val keys = language?.optJSONObject("keys") ?: JSONObject()
    private val targetNames by lazy {
        missions.associate { row ->
            row.optString("id") to (systems(row)+locations(row,"locations")+locations(row,"destinations")+
                locations(row,"locations",true)+locations(row,"destinations",true)+
                shipments(row).flatten().flatMap { listOf(it.name,it.translation) }+
                row.objects("itemRewards").map { it.optString("name") }).distinct()
        }
    }
    fun objectiveTerms(row:JSONObject) = targetNames[row.optString("id")].orEmpty()
    private val rewarded by lazy {
        source.obj("blueprintPools").let { pools->pools.keys().asSequence().filter { key->
            pools.obj(key).objects("blueprints").any { (it.number("weight") ?: 0.0)>0 }
        }.toSet() }
    }
    fun hasBlueprintReward(row:JSONObject) = row.objects("blueprintRewards").any {
        (it.number("chance") ?: 0.0)>0 && it.optString("blueprintPool") in rewarded
    }
    private val markup = Regex("</?[^>]+>")
    private val sameBuild = version.equals(language?.optString("version"), true)
    // Language packs can lag a LIVE release. Reuse only unchanged strings,
    // preserving the full multiset of variables even if their order changes.
    private val variable = Regex("""\[[^\]\r\n]+\]|\{[^\}\r\n]+\}""")
    private fun variables(text: String) = variable.findAll(text).map { it.value }.sorted().toList()
    private fun localized(key: String, fallback: String, chinese: Boolean): String {
        val entry = if (chinese) keys.optJSONObject(key.removePrefix("@")) else null
        val translated = entry?.optString("tr").orEmpty()
        val compatible = sameBuild || (fallback.isNotBlank() && entry?.optString("en") == fallback &&
            variables(fallback) == variables(translated))
        val value = if (compatible && translated.isNotBlank()) translated else fallback
        return value.replace("\\n", "\n")
    }
    fun markedText(row: JSONObject, field: String, chinese: Boolean): String =
        localized(row.optString("${field}LocKey").ifBlank { row.optString("${field}Key") }, row.optString(field), chinese)
    fun translated(key: String, fallback: String, chinese: Boolean = true): String =
        localized(key, fallback, chinese).replace(markup, "")
    fun text(row: JSONObject, field: String, chinese: Boolean = true) = translated(
        row.optString("${field}LocKey").ifBlank { row.optString("${field}Key") }, row.optString(field), chinese)
    private val placeNames by lazy {
        val pools=source.obj("locationPools")
        pools.keys().asSequence().associateWith { key ->
            val place=pools.optJSONObject(key)
            place?.missionLocation(false) to place?.missionLocation(true)
        }
    }
    fun locations(row: JSONObject, field: String, zh: Boolean = false): List<String> =
        row.strings(field).mapNotNull { key -> placeNames[key]?.let { if (zh) it.second else it.first } }.distinct()
    fun rewards(row: JSONObject): List<Pair<JSONObject,Double>> = row.objects("blueprintRewards").flatMap { award ->
        val pool = source.obj("blueprintPools").obj(award.optString("blueprintPool")).objects("blueprints")
        val total = pool.sumOf { it.number("weight") ?: 0.0 }
        val chance = award.number("chance") ?: return@flatMap emptyList()
        if (total <= 0 || chance !in 0.0..1.0) return@flatMap emptyList()
        pool.groupBy { it.optString("blueprintRecord") }.values.map { matches ->
            matches.first() to (chance * matches.sumOf { it.number("weight") ?: 0.0 } / total)
        }
    }
    private val rewardsByRecord by lazy {
        buildMap<String,MutableList<Pair<JSONObject,Double>>> {
            for (m in missions) for ((blueprint,chance) in rewards(m)) {
                val guid = blueprint.optString("blueprintRecord").lowercase()
                if (guid.isNotBlank()) getOrPut(guid) { mutableListOf() }.add(m to chance)
            }
        }
    }
    fun rewardMissions(guid: String) = rewardsByRecord[guid.lowercase()].orEmpty().distinctBy { it.first.optString("id") }
    fun standing(row: JSONObject, field: String, zh: Boolean): String? {
        val rank = row.optJSONObject(field) ?: return null
        val translatedName = translated(rank.optString("nameKey"),rank.optString("name"),zh).trim()
        val prefix = Regex("""^(?:lv|level)\.?\s*(-?\d+)\s*""", RegexOption.IGNORE_CASE)
        val level = Regex("Rank([0-9]+)",RegexOption.IGNORE_CASE).find(rank.optString("nameKey"))?.groupValues?.get(1)
            ?: prefix.find(translatedName)?.groupValues?.get(1)
        val name = translatedName.replaceFirst(prefix, "").trim()
        return listOfNotNull(level?.let { "Lv.$it" },name.takeIf { it.isNotBlank() },
            rank.number("minReputation")?.let { String.format(java.util.Locale.US,"%,.0f XP",it) }).joinToString("  ")
    }
    fun find(identity: String): JSONObject? = missions.firstOrNull {
        it.optString("id") == identity || identity in it.strings("contractDefinitionIds") || it.optString("debugName") == identity
    }
}

internal fun JSONObject.blueprintTitle(chinese: Boolean = true): String = if (chinese) optString("blueprintNameCn").ifBlank { optString("blueprintName") } else optString("blueprintName").ifBlank { optString("blueprintNameCn") }
internal fun blueprintModifiers(option: JSONObject, quality: Int, chinese: Boolean = true) =
    craftEffects(option, quality, chinese).map { it.name to it.delta }
