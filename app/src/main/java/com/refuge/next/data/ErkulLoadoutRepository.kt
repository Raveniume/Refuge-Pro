package com.refuge.next.data

import android.content.Context
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.zip.Inflater
import java.util.zip.InflaterInputStream
import java.util.concurrent.TimeUnit

internal fun JSONObject.objects(key: String): List<JSONObject> = optJSONArray(key).objects()
internal fun JSONArray?.objects(): List<JSONObject> = if (this == null) emptyList() else (0 until length()).mapNotNull { optJSONObject(it) }
internal fun JSONObject.strings(key: String): List<String> = optJSONArray(key)?.let { rows -> (0 until rows.length()).map { rows.optString(it) } }.orEmpty()
internal fun JSONObject.number(key: String): Double? = (opt(key) as? Number)?.toDouble()?.takeIf { it.isFinite() }
internal fun JSONObject.obj(key: String): JSONObject = optJSONObject(key) ?: JSONObject()
internal fun JSONObject.itemName(): String = obj("i18n").optString("displayName").ifBlank {
    obj("i18n").optString("name").ifBlank { optString("displayName").ifBlank { optString("name").ifBlank { optString("className") } } }
}

internal data class ErkulCatalog(
    val branch: String, val version: String, val manifest: JSONObject, val ships: List<JSONObject>,
    val components: Map<String, JSONObject>, val manufacturers: Map<String, String>, val offline: Boolean = false,
    val legacyCache: Boolean = false,
    val reverseIndex: JSONObject = JSONObject(),
    val bundled: Boolean = false,
    val vehicleFiles: Map<Pair<String, String>, ErkulFile> = emptyMap(),
) {
    val revision by lazy { erkulRevision(manifest.optJSONObject("catalogSource") ?: manifest) }
    fun manufacturerOf(part: JSONObject): String? {
        val maker = part.optJSONObject("manufacturer")
        return if (maker == null) manufacturers[part.optString("manufacturer")]
            else manufacturers[maker.optString("className")] ?: manufacturers[maker.optString("uuid")]
    }

    val byRef by lazy { components.values.filter { it.optString("ref").isNotBlank() }
        .groupBy { it.getString("ref").lowercase() }.mapNotNull { (ref, rows) ->
            rows.singleOrNull()?.let { ref to it }
        }.toMap() }
    fun part(id: String, className: String?): JSONObject? {
        val byId = byRef[id.lowercase()]
        val byClass = className?.let { components[it.lowercase()] }
        if (byId != null && byClass != null && byId !== byClass) return null
        if (byId != null && !className.isNullOrBlank() && !byId.optString("className").equals(className, true)) return null
        if (id.matches(erkulUuid)) return byId
        return byId ?: byClass
    }

    /** Read-only reference. Fitting calculations always use their own source's build. */
    fun referenceEquipment(item: TerminalItem): JSONObject? {
        if (branch != "LIVE" || !liveGameBuild.matches(version) || !sameEquipmentBuild(version,item.sourceVersion)) return null
        if (!erkulUuid.matches(item.id) || item.className.isNullOrBlank()) return null
        return part(item.id, item.className)?.takeIf { erkulEquipmentCategory(it) == item.category }
    }
}

internal fun sameEquipmentBuild(first: String?, second: String?) =
    !first.isNullOrBlank() && !second.isNullOrBlank() && first.trim().equals(second.trim(), ignoreCase = true)

private val erkulUuid = Regex("[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}")
private val liveGameBuild = Regex("""\d+(?:\.\d+)+-LIVE\.\d+""", RegexOption.IGNORE_CASE)

internal fun erkulEquipmentCategory(part: JSONObject): TerminalCategory? = when (part.optString("type")) {
    "Shield" -> TerminalCategory.SHIELDS
    "Cooler" -> TerminalCategory.COOLERS
    "PowerPlant" -> TerminalCategory.POWER_PLANTS
    "QuantumDrive" -> TerminalCategory.QUANTUM_DRIVES
    "WeaponGun", "Turret", "Missile", "MissileLauncher", "Radar", "JumpDrive",
    "MiningLaser", "MiningArm", "TractorBeam", "SalvageHead", "EMP", "QuantumInterdictionGenerator" -> TerminalCategory.SHIP_COMPONENTS
    else -> null
}

/** Replace older component stats with the current LIVE record. Stable names,
 * artwork and descriptions are display metadata, never imported combat figures. */
internal fun ErkulCatalog.currentEquipment(item: TerminalItem): TerminalItem {
    if (branch != "LIVE" || !liveGameBuild.matches(version) || buildNumber(version) < buildNumber(item.sourceVersion)) return item
    val row = part(item.id,item.className) ?: return item
    if (erkulEquipmentCategory(row) != item.category) return item
    val same = sameEquipmentBuild(version,item.sourceVersion)
    val maker = manufacturerOf(row)
    return item.copy(sourceVersion = version, size = row.number("size")?.toInt() ?: item.size,
        manufacturer = item.manufacturer.takeUnless { it.isBlank() || it=="—" } ?: maker ?: "—",
        className = row.getString("className"), sourceType = row.optString("type"),
        description = item.description.ifBlank { row.obj("i18n").optString("description") },
        details = if (same) item.details else emptyList(), performance=if (same) item.performance else null,
        value=if (same) item.value else "—", filterAttributes=if (same) item.filterAttributes else emptyMap(),
        shops=item.shops.filter { sameEquipmentBuild(it.version,version) },
        ports=if (same) item.ports else emptyList())
}

internal fun additionalErkulEquipment(wiki: List<TerminalItem>, catalog: ErkulCatalog): List<TerminalItem> {
    val ids = wiki.mapTo(mutableSetOf()) { it.id.lowercase() }
    val classesWithoutUuid = wiki.filterNot { it.id.matches(erkulUuid) }
        .mapNotNullTo(mutableSetOf()) { it.className?.lowercase() }
    return buildList {
        for ((key, part) in catalog.components) {
            val ref = part.optString("ref")
            val category = erkulEquipmentCategory(part) ?: continue
            if (ref.isBlank() || catalog.byRef[ref.lowercase()] !== part || key in classesWithoutUuid || !ids.add(ref.lowercase())) continue
            add(TerminalItem(id = ref, name = part.itemName(), className = part.getString("className"),
                manufacturer = catalog.manufacturerOf(part) ?: "—",
                category = category, tags = listOfNotNull(part.optString("type").takeIf(String::isNotBlank)),
                description = part.obj("i18n").optString("description"), value = "—", usd = "—",
                size = part.number("size")?.toInt(), sourceType = part.optString("type"), sourceVersion = catalog.version))
        }
    }
}


internal fun erkulBlobMatches(expectedDigest: String, compressed: ByteArray, json: String): Boolean {
    val digest = java.security.MessageDigest.getInstance("SHA-256")
    val expected = expectedDigest.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
    fun matches(bytes: ByteArray) = java.security.MessageDigest.isEqual(expected, digest.digest(bytes))
    return matches(compressed) || matches(json.toByteArray(Charsets.UTF_8))
}

internal fun erkulBlobFile(dir: File, branch: String, path: String, digest: String, legacy: Boolean): File {
    require(branch in setOf("LIVE", "PTU") && !path.contains("..") && Regex("[A-Za-z0-9_/.-]+\\.bin").matches(path))
    require(Regex("[a-fA-F0-9]{64}").matches(digest))
    return if (legacy) File(dir, "$branch/${path.replace('/', '_')}") else File(dir, "$branch/blobs/${digest.lowercase()}.json")
}

internal fun ErkulCatalog.hasLoadout(item: TerminalItem): Boolean =
    sameEquipmentBuild(version, item.sourceVersion) && ships.any {
        it.optString("ref").equals(item.id, true) &&
            it.optString("className").equals(item.className, true)
    }

/** Read-only public catalogue. Filenames and versions always come from the live manifest. */
internal class ErkulLoadoutRepository(private val context: Context) {
    companion object {
        @Volatile private var instance: ErkulLoadoutRepository? = null
        fun shared(context: Context): ErkulLoadoutRepository = instance ?: synchronized(this) {
            instance ?: ErkulLoadoutRepository(context.applicationContext).also { instance = it }
        }
    }
    private val stock by lazy { StockFittings.shared(context) }
    private val client = OkHttpClient.Builder().recordNetwork().connectTimeout(15, TimeUnit.SECONDS).readTimeout(40, TimeUnit.SECONDS).build()
    private val dir = File(context.filesDir, "erkul-v8").apply { mkdirs() }
    private val lock = Mutex()
    private val cache = java.util.concurrent.ConcurrentHashMap<String, ErkulCatalog>()
    private val ships = android.util.LruCache<String, JSONObject>(3)
    private val shipLock = Mutex()
    fun cachedCatalog(branch: String): ErkulCatalog? = cache[branch]
    private fun shipKey(catalog: ErkulCatalog, id: String) =
        "${catalog.branch}:${catalog.revision}:$id"
    fun cachedShip(catalog: ErkulCatalog, id: String): JSONObject? = ships[shipKey(catalog, id)]
    fun hasLoadout(item: TerminalItem): Boolean {
        val current = cachedCatalog("LIVE")
        if (current != null && sameEquipmentBuild(current.version, item.sourceVersion)) {
            return current.hasLoadout(item)
        }
        return sameEquipmentBuild(stock.version, item.sourceVersion) &&
            stock.summary(item)?.optString("ref").equals(item.id, true)
    }

    fun stockShip(item: TerminalItem): JSONObject? {
        val summary = stock.summary(item) ?: return null
        val key = "stock:" + summary.getString("className")
        return ships[key] ?: stock.vessel(summary.getString("className")).also { ships.put(key, it) }
    }
    private fun manifestFile(branch: String) = File(dir, "$branch/catalog-current.bin")
    private fun savedManifest(branch: String) = manifestFile(branch).takeIf(File::isFile)
        ?: File(dir, "$branch/catalog.bin").takeIf(File::isFile)

    suspend fun restoreCatalog(branch: String): ErkulCatalog? {
        cachedCatalog(branch)?.let { return it }
        if (branch != "LIVE" && savedManifest(branch) == null) return null
        return try { catalog(branch, checkRemote = false) }
        catch (cancelled: CancellationException) { throw cancelled }
        catch (_: Exception) { null }
    }

    private val catalogChecks = RepositoryRefresh<ErkulCatalog?>(60_000)
    suspend fun equipmentCatalog(branch: String, refresh: Boolean): ErkulCatalog? =
        if (!refresh) restoreCatalog(branch) else catalogChecks.await(branch) {
            try { catalog(branch) }
            catch (cancelled: CancellationException) { throw cancelled }
            catch (_: Exception) { restoreCatalog(branch) }
        }

    private val priceChecks = RepositoryRefresh<JSONObject?>(60_000)
    private val bundledPrices by lazy {
        JSONObject(decode(context.assets.open("data/finder.bin").use { it.readBytes() }))
    }
    @Volatile private var priceSnapshot: JSONObject? = null
    suspend fun prices(refresh: Boolean): JSONObject? = withContext(Dispatchers.IO) {
        val file = File(dir, "finder-prices-v2.json")
        fun disk() = priceSnapshot ?: (runCatching { JSONObject(file.readText()) }.getOrNull()
            ?.takeIf { buildNumber(it.obj("catalog").optString("LIVE")) >= buildNumber(bundledPrices.obj("catalog").optString("LIVE")) }
            ?: bundledPrices).also { priceSnapshot = it }
        if (!refresh) return@withContext disk()
        priceChecks.await("finder") {
            try {
                val request = Request.Builder().url("https://cdn.erkul.games/prices.bin").build()
                val value = client.newCall(request).execute().use {
                    check(it.isSuccessful) { "Erkul Finder HTTP ${it.code}" }
                    JSONObject(decode(it.body!!.bytes()))
                }
                check(value.optInt("schemaVersion") == 2 && value.has("catalog") &&
                    value.has("items") && value.has("terminals") && value.optString("generatedAt").isNotBlank())
                file.replaceReferenceSnapshot(value.toString())
                priceSnapshot = value
                value
            } catch (cancelled: CancellationException) { throw cancelled }
            catch (_: Exception) { disk() }
        }
    }

    suspend fun preload(branch: String) {
        val catalog = catalog(branch)
        catalog.ships.firstOrNull()?.let { ship(catalog, it) }
    }

    private fun decode(bytes: ByteArray): String {
        val inflater = Inflater(true)
        return try { InflaterInputStream(bytes.inputStream(), inflater).bufferedReader().use { it.readText() } }
        finally { inflater.end() }
    }
    private fun download(branch: String, path: String, expectedDigest: String? = null): String {
        require(branch in setOf("LIVE", "PTU") && !path.contains("..") && Regex("[A-Za-z0-9_/.-]+\\.bin").matches(path))
        val url = "https://cdn.erkul.games/$branch/$path"
        return client.newCall(Request.Builder().url(url).build()).execute().use { response ->
            check(response.isSuccessful && response.header("cf-mitigated") != "challenge" &&
                response.body?.contentType()?.subtype != "html") { "Erkul 目录暂时不可用（${response.code}）" }
            val bytes = response.body?.bytes() ?: error("目录响应为空")
            val json = decode(bytes)
            if (expectedDigest != null) check(erkulBlobMatches(expectedDigest, bytes, json)) { "Erkul 目录版本已变更，请刷新" }
            json
        }
    }

    /** Use the digest the manifest assigns to a blob as its cache identity. A logical
     * URL may be reused across builds. Old path-only caches remain usable offline.
     */
    private fun blob(branch: String, path: String, digest: String, legacy: Boolean, localOnly: Boolean = false): String {
        val file = erkulBlobFile(dir, branch, path, digest, legacy)
        if (file.isFile) {
            val content = file.readText().trim()
            if (content.startsWith('[') && content.endsWith(']') ||
                content.startsWith('{') && content.endsWith('}')) return content
        }
        check(!localOnly) { "Erkul 本地目录为空" }
        val raw = download(branch, path, digest)
        if (raw.trimStart().startsWith("[")) JSONArray(raw) else JSONObject(raw)
        file.parentFile?.mkdirs()
        file.replaceReferenceSnapshot(raw)
        return raw
    }

    suspend fun catalog(
        branch: String, refresh: Boolean = false, checkRemote: Boolean = true, currentShip: String = "",
    ): ErkulCatalog = withContext(Dispatchers.IO) {
        require(branch in setOf("LIVE", "PTU"))
        lock.withLock {
            cache.keys.filter { it != branch }.forEach { cache.remove(it) }
            val result = if (checkRemote) try {
                val manifest = JSONObject(download(branch, "catalog.bin"))
                assemble(branch, manifest, offline = false, legacy = false).also { next ->
                    // Stage the open ship before publishing the new catalog. A
                    // failed payload must not disconnect the editor from its draft.
                    if (currentShip.isNotBlank()) next.ships.firstOrNull {
                        it.optString("className").equals(currentShip, true) || it.optString("ref").equals(currentShip,true)
                    }?.let { ship(next, it) }
                    val file = manifestFile(branch)
                    file.parentFile?.mkdirs()
                    file.replaceReferenceSnapshot(manifest.toString())
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                if (refresh || (branch != "LIVE" && savedManifest(branch) == null)) throw failure
                loadSaved(branch)
            } else loadSaved(branch)
            result.also { cache[branch] = it }
        }
    }

    private suspend fun loadSaved(branch: String): ErkulCatalog {
        val file = savedManifest(branch)
        val local = if (branch == "LIVE") stock else null
        if (file == null) return local?.catalog ?: error("Erkul 本地目录为空")
        return try {
            val manifest = JSONObject(file.readText())
            val saved = manifest.optString("dataVersion").substringAfterLast('.').toLongOrNull()
            if (local != null && (saved ?: 0L) < local.version.substringAfterLast('.').toLong()) local.catalog
            else assemble(branch, manifest, offline = true, legacy = file != manifestFile(branch))
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            local?.catalog ?: throw failure
        }
    }

    private suspend fun assemble(branch: String, manifest: JSONObject, offline: Boolean, legacy: Boolean): ErkulCatalog {
        val revision = erkulRevision(manifest)
        if (branch == "LIVE" && stock.revision == revision) return stock.catalog.copy(offline = offline)
        cache[branch]?.takeIf { !it.bundled && it.legacyCache == legacy && it.revision == revision &&
            (offline || it.vehicleFiles.isNotEmpty()) }
            ?.let { return it.copy(offline = offline) }
        return readErkulFeed(branch,manifest,offline,legacy) { path, digest ->
            blob(branch,path,digest,legacy,localOnly = offline)
        }
    }

    private fun vehicleRecord(catalog: ErkulCatalog, summary: JSONObject): ErkulFile {
        val id = summary.getString("className")
        val ref = summary.getString("ref")
        catalog.vehicleFiles[id to ref]?.let { return it }
        val kind = if (summary.optString("category") == "AssembledGroundVehicle") "groundvehicles" else "ships"
        val group = catalog.manifest.objects("groups").firstOrNull { it.getString("kind") == kind }
            ?: error("当前版本没有对应舰船数据，请更新目录")
        val index = JSONObject(blob(catalog.branch, group.getString("indexPath"), group.getString("indexSha256"), catalog.legacyCache))
        val entry = index.objects("blobs").singleOrNull { it.getString("id") == id && it.optString("ref",ref) == ref }
            ?: error("当前版本尚未收录该舰船")
        return ErkulFile(entry.getString("path"), entry.getString("sha256"))
    }

    suspend fun ship(catalog: ErkulCatalog, summary: JSONObject): JSONObject {
        val key = shipKey(catalog, summary.getString("className"))
        ships[key]?.let { return it }
        return withContext(Dispatchers.IO) { shipLock.withLock {
            ships[key]?.let { return@withLock it }
            val id = summary.getString("className")
            if (catalog.bundled) return@withLock stock.vessel(id).also { ships.put(key, it) }
            val entry = vehicleRecord(catalog, summary)
            verifiedErkulShip(summary, blob(catalog.branch, entry.path, entry.digest, catalog.legacyCache))
                .also { ships.put(key, it) }
        } }
    }

    // The public build number is the numeric suffix in e.g. 4.10.3-LIVE.13220821.
    // A new live build can reuse the last save for this branch, ship and slot.
    private fun savesForShip(preferences: String, branch: String, version: String, ship: String): List<Pair<String, String>> =
        context.getSharedPreferences(preferences, Context.MODE_PRIVATE).all.entries
            .mapNotNull { entry ->
                val fields = entry.key.split(':', limit = 4)
                val value = entry.value as? String
                if (fields.size == 4 && fields[0] == branch && fields[2] == ship && value != null)
                    Triple(fields[1], fields[3], value) else null
            }
            .sortedWith(compareByDescending<Triple<String, String, String>> { it.first == version }
                .thenByDescending { it.first.substringAfterLast('.').toLongOrNull() ?: 0L })
            .map { (_, name, value) -> name to value }

    fun savedPlans(branch: String, version: String, ship: String): List<Pair<String, JSONObject>> =
        savesForShip("named-loadouts", branch, version, ship)
            .mapNotNull { (name, raw) -> runCatching { name to JSONObject(raw) }.getOrNull() }
            .distinctBy { it.first }.sortedBy { it.first }

    fun savePlan(branch: String, version: String, ship: String, name: String, draft: JSONObject) {
        context.getSharedPreferences("named-loadouts", Context.MODE_PRIVATE).edit()
            .putString("$branch:$version:$ship:${name.trim()}", draft.toString()).apply()
    }

    fun loadDraft(branch: String, version: String, ship: String, slot: Int): JSONObject =
        savesForShip("native-loadouts", branch, version, ship).asSequence()
            .filter { it.first == slot.toString() }
            .firstNotNullOfOrNull { runCatching { JSONObject(it.second) }.getOrNull() } ?: JSONObject()
    fun saveDraft(branch: String, version: String, ship: String, slot: Int, draft: JSONObject) {
        context.getSharedPreferences("native-loadouts", Context.MODE_PRIVATE).edit().putString("$branch:$version:$ship:$slot", draft.toString()).apply()
    }
}

/** A resolved slot keeps its immediate assembled parent so the dashboard can
 * use Erkul's real pilot/turret/PDS classification instead of guessing from
 * a translated label or path fragment. */
internal data class ErkulSlot(
    val path: String,
    val port: JSONObject,
    val item: JSONObject?,
    val original: JSONObject?,
    val pilot: Boolean,
    val depth: Int,
    val container: JSONObject? = null,
    val rootItem: JSONObject? = null,
    val rootPort: JSONObject? = null,
    val fixed: Boolean = false,
    val swappable: Boolean = false,
)

/** Mirrors Erkul's by-location weapon aggregation using the assembled top
 * component, control seats and hardpoint metadata. */
internal fun erkulWeaponLocation(slot: ErkulSlot): String {
    val root = slot.rootItem ?: slot.container ?: slot.item ?: return "pilot"
    val subtype = root.optString("subType").lowercase().filter(Char::isLetterOrDigit)
    val type = root.optString("type").lowercase().filter(Char::isLetterOrDigit)
    if (subtype == "pdcturret" || root.strings("tags").any { it.equals("pdc", true) } ||
        slot.item?.optString("subType")?.equals("PDCTurret",true) == true ||
        slot.container?.optString("subType")?.equals("PDCTurret",true) == true) return "pdc"
    if (subtype == "mannedturret" || type == "turretbase") return "mannedTurret"
    val control = slot.rootPort?.optJSONObject("control")
    // An unassigned control tag still belongs to the pilot. A station
    // with only a copilot or gunner seat is remote, unless explicitly shared.
    val seats = control?.strings("seats").orEmpty() + root.strings("seats")
    if (control?.optBoolean("pilot") == true || seats.isEmpty()) return "pilot"
    return if (seats.any { seat ->
        seat.lowercase().replace("co-pilot", "copilot").replace("co_pilot", "copilot")
            .split('_').any { it == "pilot" || it == "driver" }
    }) "pilot" else "remoteOperator"
}

/** Resolve the whole tree after parent replacement; old turret/missile children never survive a swap. */
internal fun resolveErkulSlots(ship: JSONObject, catalog: ErkulCatalog?, overrides: JSONObject): List<ErkulSlot> {
    val all = mutableListOf<ErkulSlot>()
    fun visit(
        nodes: List<JSONObject>, ports: List<JSONObject>, prefix: String, pilot: Boolean, depth: Int,
        container: JSONObject? = null, rootItem: JSONObject? = null, rootPort: JSONObject? = null,
    ) {
        if (depth > 20) return
        for (node in nodes) {
            val name = node.optString("portName")
            val path = if (prefix.isBlank()) name else "$prefix/$name"
            val port = node.optJSONObject("hardpoint") ?: ports.firstOrNull { it.optString("name") == name } ?: JSONObject()
            val original = node.optJSONObject("item")
            val isPilot = port.obj("control").optBoolean("pilot", pilot)
            val stock = ErkulSlot(path, port, original, original, isPilot, depth, container,
                rootItem ?: original, rootPort ?: port, fixed = node.optString("kind") == "fixed",
                swappable = node.optString("kind") == "swappable")
            val override = overrides.optString(path)
            val replacement = catalog?.components?.get(override.lowercase())
            // Old drafts may refer to retired components or to a now locked mount.
            // Keep the factory subtree intact when an override can no longer be fitted.
            val item = when {
                !overrides.has(path) -> original
                override.isEmpty() && erkulSlotCanRemove(stock) -> null
                replacement != null && erkulSlotAccepts(stock, replacement) -> replacement
                else -> original
            }
            val topItem = rootItem ?: item
            val topPort = rootPort ?: port
            all += if (item === original) stock else stock.copy(item = item, rootItem = topItem)
            if (item != null) {
                val childNodes = when {
                    item === original -> node.objects("children").ifEmpty { item.objects("slots") }
                    // The drive catalog carries performance only. Erkul keeps the
                    // actual jump socket in the assembled vehicle tree.
                    retainsJumpModule(stock, item) -> node.objects("children").filter {
                        it.optJSONObject("item")?.optString("type") == "JumpDrive" ||
                            it.obj("hardpoint").objects("accepts").any { kind -> kind.optString("type") == "JumpDrive" }
                    }
                    else -> item.objects("slots")
                }
                // An empty replaceable mount still has real child hardpoints.
                val children = childNodes.ifEmpty { item.objects("ports").map { JSONObject().put("portName", it.optString("name")).put("hardpoint", it) } }
                visit(children, item.objects("ports"), path, isPilot, depth + 1, item, topItem, topPort)
            }
        }
    }
    visit(ship.objects("slots"), ship.obj("vehicle").objects("hardpoints"), "", true, 0)
    return all
}

// Keep a single rack addressable in the UI without changing the physical
// slot list used for mass, ammunition, damage and persisted draft overrides.
internal fun missileRackKey(slot: ErkulSlot): String? {
    if (slot.container?.optString("type") !in setOf("MissileLauncher","GroundVehicleMissileLauncher")) return null
    val type = slot.item?.optString("type") ?: slot.original?.optString("type")
        ?: slot.port.objects("accepts").firstOrNull()?.optString("type")
    if (type != "Missile" || '/' !in slot.path) return null
    return slot.path.substringBeforeLast('/') + ":" + slot.port.optInt("minSize") +
        ":" + slot.port.optInt("maxSize") + ":" + erkulSlotCanEdit(slot)
}

internal fun loadoutTargets(slots: List<ErkulSlot>, selected: ErkulSlot): List<ErkulSlot> {
    val key = missileRackKey(selected) ?: return listOf(selected)
    return slots.filter { missileRackKey(it) == key }
}

/** Apply a swap only to peers at the same station type and size. Parent
 * replacements stay local: changing their subtree could discard a gun setup. */
internal fun matchingSockets(slots: List<ErkulSlot>, selected: ErkulSlot, part: JSONObject): List<ErkulSlot> {
    val local = loadoutTargets(slots, selected)
    val kind = part.optString("type")
    if (kind !in setOf("WeaponGun","Missile","Shield","Cooler","Radar","PowerPlant","QuantumDrive")) return local
    val candidates = slots.filter { slot ->
        slot.port.optInt("maxSize") == selected.port.optInt("maxSize") &&
            slot.port.optInt("minSize") == selected.port.optInt("minSize") &&
            (kind != "WeaponGun" || erkulWeaponLocation(slot) == erkulWeaponLocation(selected)) &&
            (slot.item ?: slot.original)?.optString("type")?.equals(kind, true) != false &&
            erkulSlotAccepts(slot, part)
    }
    val valid = candidates.mapTo(mutableSetOf()) { it.path }
    return candidates.filter { slot ->
        missileRackKey(slot) == null || loadoutTargets(slots, slot).all { it.path in valid }
    }.takeIf { group -> group.containsAll(local) } ?: local
}

private fun retainsJumpModule(slot: ErkulSlot, part: JSONObject): Boolean =
    slot.original?.optString("type") == "QuantumDrive" && part.optString("type") == "QuantumDrive" &&
        slot.original.number("size") == part.number("size") &&
        part.objects("slots").isEmpty() && part.objects("ports").isEmpty()

/** Keep the current pips when changing armament. Equipping a more demanding
 * pair of lasers must not silently move power out of the radar or shields. */
internal fun changeFitting(
    ship: JSONObject, slots: List<ErkulSlot>, draft: JSONObject, targets: List<ErkulSlot>,
    operation: String, part: JSONObject?,
): JSONObject {
    val next = changeLoadoutAssembly(draft, targets, operation, part)
    if (!next.has("powerSegments") && targets.any {
        (it.item ?: it.original ?: part)?.optString("type") in setOf("WeaponGun", "Turret", "TurretBase", "WeaponMount")
    }) {
        next.put("powerSegments", JSONObject(allocateErkulPower(ship, slots, draft).segments))
    }
    return next
}

/** Validate all sockets before changing any of them. A rack is written in one draft save. */
internal fun changeLoadoutAssembly(
    draft: JSONObject, targets: List<ErkulSlot>, operation: String, part: JSONObject?,
): JSONObject {
    require(targets.isNotEmpty()) { "挂点已变更" }
    when (operation) {
        "remove" -> require(targets.all(::erkulSlotCanRemove)) { "该挂点不可替换" }
        "equip" -> require(part != null && targets.all { erkulSlotAccepts(it, part) }) { "部件与挂点不兼容" }
        "stock", "restoreSlot" -> Unit
        else -> error("未知的配装操作")
    }
    val next = JSONObject(draft.toString())
    val preserveModules = if (operation == "equip" && part != null)
        targets.filter { retainsJumpModule(it, part) }.mapTo(hashSetOf()) { it.path } else emptySet()
    val paths = targets.map { it.path }
    fun retired(key: String) = paths.any { key == it || it !in preserveModules && key.startsWith("$it/") }
    val disabled = next.strings("disabled").filterNot(::retired)
    if (disabled.isEmpty()) next.remove("disabled") else next.put("disabled", org.json.JSONArray(disabled))
    val allocations = next.obj("allocationsByMode")
    val overrides = next.obj("overrides")
    for (values in listOf(next.obj("powerSegments"), allocations.obj("SCM"), allocations.obj("NAV"), overrides)) {
        values.keys().asSequence().filter(::retired).toList().forEach(values::remove)
    }
    for (target in targets) {
        if (operation == "remove") overrides.put(target.path,"")
        if (operation == "equip") {
            val name = requireNotNull(part).getString("className")
            if (!name.equals(target.original?.optString("className"),true)) overrides.put(target.path,name)
        }
    }
    return next.put("overrides",overrides)
}

internal fun erkulSlotCanEdit(slot: ErkulSlot): Boolean {
    val flags = slot.port.obj("flags")
    if (slot.fixed || flags.optBoolean("uneditable")) return false
    if (flags.has("editable")) return flags.optBoolean("editable")
    // Child sockets often carry a kind and an accepts list instead of flags.
    return slot.swappable && slot.port.objects("accepts").isNotEmpty()
}

internal fun erkulSlotCanRemove(slot: ErkulSlot) =
    erkulSlotCanEdit(slot) && !slot.port.obj("flags").optBoolean("swapOnly")

internal fun erkulSlotAccepts(slot: ErkulSlot, item: JSONObject): Boolean {
    val port = slot.port
    if (!erkulSlotCanEdit(slot)) return false
    val size = item.number("size") ?: return false
    val min = port.number("minSize") ?: return false
    val max = port.number("maxSize") ?: return false
    if (size < min || size > max) return false
    val accepted = port.objects("accepts")
    val itemType = item.optString("type")
    // A generic 0..9 jump socket still belongs to a specific drive size.
    if (itemType == "JumpDrive" && slot.container?.optString("type") == "QuantumDrive" &&
        slot.container.number("size")?.let { it != size } == true) return false
    // LIVE describes the socket as QDrive but omits subType on the
    // QuantumDrive record. Only infer it for an actual drive with parameters.
    val subType = item.optString("subType").ifBlank {
        if (itemType == "QuantumDrive" && item.optJSONObject("qdrive") != null) "QDrive" else ""
    }
    val acceptedByPort = if (accepted.isEmpty()) {
        // A few live Erkul hardpoints (including CF-337 entries) omit the
        // expanded accepts array and only carry the original component type.
        // Treat that metadata as a type constraint instead of making the
        // replacement picker appear empty.
        slot.original?.optString("type").orEmpty().equals(itemType, true)
    } else {
        accepted.any { it.optString("type").equals(itemType, true) &&
            (it.strings("subTypes").isEmpty() || it.strings("subTypes").any { sub -> sub.equals(subType, true) }) }
    }
    if (!acceptedByPort) return false
    fun normalize(tags: List<String>) = tags.map { it.removePrefix("$").lowercase() }.toSet()
    val itemTags = normalize(item.strings("tags"))
    val requirements = normalize(item.strings("requiredTags"))
    val factory = slot.original
    // Several assembled gimbals omit the mount tags on their child socket.
    // The stock weapon still carries the complete Erkul compatibility family.
    // Keep using that family after a swap, removal or draft restoration.
    val family = if (factory?.optString("type") == "WeaponGun")
        normalize(factory.strings("requiredTags")) else emptySet()
    if (family.isNotEmpty() && (itemType != "WeaponGun" || requirements != family)) return false
    if (!itemTags.containsAll(normalize(port.strings("requiredTags")))) return false
    val socket = normalize(port.strings("portTags"))
    return (socket.ifEmpty { family }).containsAll(requirements)
}

/** A dedicated socket may be removable but have no alternative in this catalog. */
internal fun erkulSlotHasChoice(slot: ErkulSlot, catalog: ErkulCatalog): Boolean {
    if (!erkulSlotCanEdit(slot)) return false
    val current = slot.item ?: return true
    if (slot.original?.optString("type") != "WeaponGun" || slot.original.strings("requiredTags").isEmpty()) return true
    return catalog.components.values.any {
        it.optString("type") == "WeaponGun" &&
            !it.optString("className").equals(current.optString("className"), true) &&
            erkulSlotAccepts(slot, it)
    }
}

internal fun erkulSlotGroup(slot: ErkulSlot): String = when(slot.item?.optString("type") ?: slot.port.objects("accepts").firstOrNull()?.optString("type")) {
    "WeaponGun", "Turret" -> "武器与炮塔"
    "Shield", "ShieldController" -> "护盾"
    "PowerPlant", "Cooler" -> "电力与散热"
    "QuantumDrive", "JumpDrive", "FlightController" -> "引擎与航行"
    "Missile", "MissileLauncher", "BombLauncher", "Bomb" -> "导弹与挂架"
    else -> "其他设备"
}

internal fun erkulPortLabel(slot: ErkulSlot, chinese: Boolean = true): String {
    fun t(zh: String, en: String) = if (chinese) zh else en
    val path = slot.path.substringAfterLast('/').lowercase()
    val side = listOf(
        "front" to t("前", "Front"), "rear" to t("后", "Rear"), "left" to t("左", "Left"),
        "right" to t("右", "Right"), "nose" to t("机首", "Nose"), "wing" to t("翼", "wing"),
        "top" to t("顶部", "Top"), "bottom" to t("底部", "Bottom"),
    ).filter { it.first in path }.joinToString(if (chinese) "" else " ") { it.second }.ifEmpty {
        when {
            path.endsWith("_l") -> t("左","Left")
            path.endsWith("_r") -> t("右","Right")
            else -> ""
        }
    }
    val raw = slot.item?.optString("type") ?: slot.port.objects("accepts").firstOrNull()?.optString("type")
    val type = when (raw) {
        "PowerPlant" -> t("发电机", "Power plant")
        "Cooler" -> t("冷却器", "Cooler")
        "Shield" -> t("护盾", "Shield")
        "QuantumDrive" -> t("量子引擎", "Quantum drive")
        "FlightController" -> t("飞行控制器", "Flight controller")
        "Radar" -> t("雷达", "Radar")
        "WeaponGun" -> t("武器", "Weapon")
        "WeaponMount" -> t("武器挂架", "Weapon mount")
        "Turret" -> when {
            slot.item?.optString("subType") == "GunTurret" -> t("可动挂架", "Gimbal")
            erkulWeaponLocation(slot) == "pdc" -> t("点防御", "Point defense")
            else -> t("炮塔", "Turret")
        }
        "TurretBase" -> t("炮塔基座", "Turret base")
        "MissileLauncher", "GroundVehicleMissileLauncher" ->
            if (slot.item?.optString("className")?.contains("torpedo",true) == true) t("鱼雷架","Torpedo rack") else t("导弹架", "Missile rack")
        "Missile" -> t("导弹", "Missile")
        "Bomb" -> t("炸弹", "Bomb")
        "BombLauncher" -> t("炸弹架", "Bomb rack")
        "JumpDrive" -> t("跃迁引擎", "Jump drive")
        "LifeSupportGenerator" -> t("维生装置", "Life support")
        "Misc" -> if (slot.container?.optString("type") == "LifeSupportGenerator")
            t("空气滤芯", "Air filter") else t("配件", "Accessory")
        "ShieldController" -> t("护盾控制器", "Shield controller")
        "Paints" -> t("涂装", "Paint")
        else -> slot.item?.obj("i18n")?.optString("displayType").orEmpty().ifBlank { raw.orEmpty() }
    }
    val index = path.split('_').lastOrNull { it.toIntOrNull() != null }?.takeIf {
        !path.contains("class_") && !path.contains("class1") && !path.contains("class2")
    }
    return listOfNotNull(side, type, index).filter(String::isNotBlank).joinToString(" ")
}
