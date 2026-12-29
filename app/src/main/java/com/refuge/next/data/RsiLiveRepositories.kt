package com.refuge.next.data

import android.content.Context
import android.text.Html
import android.util.Log
import androidx.core.content.edit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import org.jsoup.Jsoup
import org.jsoup.parser.Parser
import java.io.File
import java.time.Clock
import java.time.LocalDate
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/** Live, read-only source for the local planner. It shares RSI's public upgrade
 * catalogue and the already parsed owned-CCU inventory, but never invokes a
 * paid planner or a mutation endpoint. */
class RsiLiveCcuRepository(
    context: Context,
    private val auth: RsiAuthDataSource,
    private val hangar: HangarRepository,
    private val fallback: CcuRepository,
    private val fallbackImage: Int,
) : CcuRepository {
    private val shipSnapshotFile = File(context.filesDir, "ccu_ships.json")
    @Volatile private var cachedShips: List<CcuShip> = emptyList()
    private val snapshotLoad = CoroutineScope(SupervisorJob() + Dispatchers.IO).async {
        readShipSnapshot().also { snapshot ->
            if (snapshot.isNotEmpty()) cachedShips = snapshot
        }
    }
    private val cachedOwned = ConcurrentHashMap<String, List<OwnedCcu>>()
    private val shipRefresh = RepositoryRefresh<List<CcuShip>>(minimumIntervalMillis = 1_000L)
    private val ownedRefresh = RepositoryRefresh<List<OwnedCcu>>(minimumIntervalMillis = 1_000L)

    override fun cachedShips(): List<CcuShip> = cachedShips.ifEmpty { fallback.cachedShips() }

    override suspend fun awaitCachedShips(): List<CcuShip> {
        snapshotLoad.await()
        return cachedShips.ifEmpty { fallback.awaitCachedShips() }
    }

    override fun cachedOwned(): List<OwnedCcu> {
        val key = auth.currentAccountSnapshotKey() ?: return emptyList()
        return ownedFrom(hangar.cachedInventory()).takeIf { auth.currentAccountSnapshotKey() == key }.orEmpty()
    }

    override suspend fun ships(): List<CcuShip> {
        snapshotLoad.await()
        return shipRefresh.await("public") {
            withContext(Dispatchers.IO) {
                runCatching {
                    val rows = auth.shipUpgradeCatalog().optJSONObject("data")?.optJSONArray("ships")
                        ?: error("RSI upgrade ship catalogue is unavailable")
                    buildList {
                        for (index in 0 until rows.length()) {
                            val ship = rows.optJSONObject(index) ?: continue
                            val id = ship.optInt("id", 0)
                            val name = ship.optString("name").trim()
                            val msrp = ship.optInt("msrp", 0)
                            if (id > 0 && name.isNotBlank() && msrp > 0) {
                                add(CcuShip(id.toString(), name, msrp, fallbackImage, imageUrl = usableHangarImage(ship.optJSONObject("medias")?.optString("productThumbMediumAndSmall"))))
                            }
                        }
                    }.also {
                        if (it.isEmpty()) error("RSI upgrade ship catalogue is empty")
                        cachedShips = it
                        writeShipSnapshot(it)
                        Log.i("RefugeCcuAudit", "catalog=${it.size} source=RSI initShipUpgrade")
                    }
                }.getOrElse { error ->
                    Log.w("RefugeCcuAudit", "catalog refresh failed; retaining last successful data", error)
                    cachedShips()
                }
            }
        }
    }

    override suspend fun owned(): List<OwnedCcu> {
        val accountKey = auth.currentAccountSnapshotKey() ?: return emptyList()
        val result = ownedRefresh.await(accountKey) {
            withContext(Dispatchers.IO) { runCatching {
        val inventory = hangar.inventory()
        if (auth.currentAccountSnapshotKey() != accountKey) {
            return@runCatching cachedOwned[accountKey].orEmpty()
        }
        ownedFrom(inventory).also {
            cachedOwned[accountKey] = it
        }
    }.getOrElse { error ->
        Log.w("RefugeCcuAudit", "owned CCU refresh failed; retaining last successful data", error)
        cachedOwned[accountKey].orEmpty()
    } }
        }
        return if (auth.currentAccountSnapshotKey() == accountKey) result else cachedOwned()
    }

    override suspend fun chain(owned: OwnedCcu): List<CcuChainStep> = withContext(Dispatchers.IO) {
        val item = hangar.inventory().firstOrNull { it.id.toString() == owned.id }
        val from = item?.upgradeFrom ?: owned.title.substringBefore(" → ").substringBefore(" to ")
        val to = item?.upgradeTo ?: owned.appliedTo
        listOf(CcuChainStep(from.ifBlank { "—" }, to.ifBlank { "—" }, owned.purchasePrice))
    }

    internal fun ownedFrom(items: List<HangarItem>): List<OwnedCcu> = items.filter { it.isUpgrade && it.canUpgrade }.flatMap { item ->
        val paid = parseUpgradeUsdCents(item.price)
        item.idList.ifEmpty { listOf(item.id) }.filter { it > 0 }.map { id ->
            OwnedCcu(id = id.toString(), title = item.title, purchasePrice = paid ?: 0, priceKnown = paid != null,
                appliedTo = item.upgradeTo ?: "—", fromShip = item.upgradeFrom.orEmpty(), toShip = item.upgradeTo.orEmpty())
        }
    }.distinctBy { it.id }

    private fun readShipSnapshot(): List<CcuShip> = runCatching {
        if (!shipSnapshotFile.isFile) return@runCatching emptyList()
        val rows = JSONArray(shipSnapshotFile.readText())
        buildList {
            for (index in 0 until rows.length()) rows.optJSONObject(index)?.let { row ->
                val id = row.optString("id")
                val name = row.optString("name")
                val price = row.optInt("purchasePrice")
                if (id.isNotBlank() && name.isNotBlank() && price > 0) add(CcuShip(id, name, price, fallbackImage, imageUrl = usableHangarImage(row.optString("imageUrl"))))
            }
        }
    }.onFailure { Log.w("RefugeCcuAudit", "catalog snapshot read failed", it) }.getOrDefault(emptyList())

    private fun writeShipSnapshot(ships: List<CcuShip>) {
        runCatching {
            val rows = JSONArray()
            ships.forEach { ship ->
                rows.put(JSONObject().put("id", ship.id).put("name", ship.name).put("purchasePrice", ship.purchasePrice).put("imageUrl", ship.imageUrl))
            }
            shipSnapshotFile.writeText(rows.toString())
        }.onFailure { Log.w("RefugeCcuAudit", "catalog snapshot write failed", it) }
    }
}

/**
 * Cache-first source for the Store "purchase upgrade" sheet. The catalogue is
 * kept as the original read-only JSON because the purchase screen needs SKU
 * availability and prices that the local planner intentionally does not own.
 */
class RsiLiveCcuPurchaseRepository(
    context: Context,
    private val auth: RsiAuthDataSource,
) : CcuPurchaseRepository {
    // The historical unscoped file cannot establish which account supplied its offers.
    private val snapshots = AccountSnapshotCache(
        context.filesDir, "ccu_purchase_scoped_v1",
        { file -> JSONObject(file.readText()).takeIf { hasShips(it) && upgradePriceTerms(it) != null } },
    )
    private val sourceDisk = context.getSharedPreferences("upgrade_source_ids_v1", Context.MODE_PRIVATE)
    private val sourceCache = ConcurrentHashMap<Pair<String, Int>, Set<Int>>()
    private val catalogRefresh = RepositoryRefresh<JSONObject>(minimumIntervalMillis = 30_000L)
    private val sourceRefresh = RepositoryRefresh<Set<Int>>(minimumIntervalMillis = 30_000L)
    private val targetRefresh = RepositoryRefresh<SourceUpgradeOffers>(minimumIntervalMillis = 15_000L)
    internal suspend fun targetsFrom(id: Int): SourceUpgradeOffers {
        require(id > 0)
        val owner = activeAccount()
        val generation = auth.session()?.generation ?: error("需要先登录 RSI")
        return targetRefresh.await("$owner:$generation:$id") {
            sourceUpgradeOffers(auth.filterShipUpgrades(fromId = id))
        }.also { checkAccount(owner); check(auth.session()?.generation == generation) { "账户已变更" } }
    }

    private fun activeAccount() = auth.currentAccountSnapshotKey() ?: error("请登录 RSI 后查看升级报价")

    private fun checkAccount(owner: String) {
        check(auth.currentAccountSnapshotKey() == owner) { "账户已切换，请重新读取升级目录" }
    }

    override fun cachedCatalog(): JSONObject? = auth.currentAccountSnapshotKey()?.let(snapshots::peek)

    override suspend fun awaitCachedCatalog(): JSONObject? {
        val owner = auth.currentAccountSnapshotKey() ?: return null
        return snapshots.await(owner)?.takeIf { owner == auth.currentAccountSnapshotKey() }
    }

    // Re-entering the store should reuse a just-validated badge. Prices
    // used by the checkout or the upgrade picker do not use this shortcut.
    internal suspend fun recentBadgeSource(): JSONObject? {
        val owner = auth.currentAccountSnapshotKey() ?: return null
        val stamp = snapshots.file(owner).lastModified()
        if (System.currentTimeMillis() - stamp !in 0L until 90_000L) return null
        return snapshots.await(owner)?.takeIf { owner == auth.currentAccountSnapshotKey() }
    }

    internal fun sourceSnapshot(toId: Int): Set<Int>? {
        val owner = auth.currentAccountSnapshotKey() ?: return null
        return sourceCache[owner to toId] ?: sourceDisk.getStringSet("$owner:$toId", null)
            ?.mapNotNull { it.toIntOrNull() }?.toSet()?.also { sourceCache[owner to toId] = it }
    }

    override fun cachedSourceIds(toId: Int): Set<Int> = sourceSnapshot(toId).orEmpty()

    override suspend fun catalog(): JSONObject {
        val owner = activeAccount()
        return catalogRefresh.await(owner) {
            val response = coroutineScope {
                val liveOffers = async { auth.filterShipUpgrades() }
                currentUpgradeCatalog(auth.shipUpgradeCatalog(), liveOffers.await())
            }
            check(hasShips(response)) { "RSI 升级目录为空" }
            checkAccount(owner)
            snapshots.file(owner).replaceReferenceSnapshot(response.toString())
            snapshots.put(owner, response)
            response
        }.also { checkAccount(owner) }
    }

    override suspend fun sourceIds(toId: Int): Set<Int> {
        val owner = activeAccount()
        return sourceRefresh.await("$owner:$toId") {
            val response = auth.filterShipUpgrades(toId = toId)
            val ships = response.optJSONObject("data")?.optJSONObject("from")?.optJSONArray("ships")
                ?: error("RSI 未返回可升级来源")
            buildSet {
                for (index in 0 until ships.length()) {
                    val id = ships.getJSONObject(index).getInt("id")
                    check(id > 0) { "RSI 返回了无效舰船编号" }
                    add(id)
                }
            }.also { ids ->
                checkAccount(owner)
                sourceCache[owner to toId] = ids
                sourceDisk.edit().putStringSet("$owner:$toId", ids.mapTo(mutableSetOf()) { it.toString() }).apply()
            }
        }.also { checkAccount(owner) }
    }

    override suspend fun quote(sourceShipId: Int, targetShipId: Int, skuId: Int): UpgradePriceQuote {
        val owner = activeAccount()
        val response = auth.filterShipUpgrades(fromId = sourceShipId, toId = skuId)
        checkAccount(owner)
        val sources = response.optJSONObject("data")?.optJSONObject("from")?.optJSONArray("ships")
            ?: error("RSI 未返回可升级来源")
        check((0 until sources.length()).any { sources.getJSONObject(it).getInt("id") == sourceShipId }) {
            "该来源舰船不符合所选升级版本的条件"
        }
        val ships = response.optJSONObject("data")?.optJSONObject("to")?.optJSONArray("ships")
            ?: error("RSI 未返回升级报价")
        for (index in 0 until ships.length()) {
            val target = ships.optJSONObject(index) ?: continue
            if (target.optInt("id") != targetShipId) continue
            val skus = target.optJSONArray("skus") ?: continue
            for (skuIndex in 0 until skus.length()) {
                val sku = skus.optJSONObject(skuIndex) ?: continue
                if (sku.optInt("id") != skuId) continue
                check(sku.optBoolean("available", false) &&
                    (sku.optBoolean("unlimitedStock", false) || sku.optInt("availableStock", 0) > 0)) { "该版本当前不可售" }
                val price = sku.opt("upgradePrice") as? Number ?: error("RSI 未返回升级差价")
                check(price.toDouble() > 0 && price.toDouble() == price.toInt().toDouble()) { "RSI 升级差价无效" }
                val terms = upgradePriceTerms(response) ?: error("报价缺少币种或税费，请刷新")
                return UpgradePriceQuote(sourceShipId, targetShipId, skuId, price.toInt(), terms)
            }
        }
        error("所选升级路径当前不可用")
    }

    private fun hasShips(root: JSONObject): Boolean = root.optJSONObject("data")?.optJSONArray("ships")?.length()?.let { it > 0 }
        ?: root.optJSONArray("ships")?.length()?.let { it > 0 }
        ?: false

}

/** Online-first adapter for the same account/pledge endpoint used by RefugeNext. */
class RsiLiveHangarRepository(
    context: Context,
    private val auth: RsiAuthDataSource,
    private val fallback: HangarRepository,
    private val fallbackImage: Int,
    private val m80Image: Int,
    private val translation: TranslationRepository,
) : HangarRepository {
    private val preloadScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val snapshots = AccountSnapshotCache(
        context.filesDir,
        "hangar_items",
        ::readHangarSnapshot,
    )
    private val refresh = RepositoryRefresh<List<HangarItem>>(minimumIntervalMillis = 1_000L)
    @Volatile private var shipValues: Map<String, Int>? = null
    @Volatile private var shipIds: Map<String, Int> = emptyMap()
    @Volatile private var shipImages: Map<String, String> = emptyMap()
    private val upgradeTargetIds = ConcurrentHashMap<Pair<String, Long>, Set<Long>>()
    private val pledgeJournal = context.getSharedPreferences("refuge-pledge-operations", Context.MODE_PRIVATE)
    private companion object { val pledgeMutex = Mutex() }
    private val inventoryEpoch = java.util.concurrent.atomic.AtomicLong(0)

    init {
        auth.currentAccountSnapshotKey()?.let { snapshots.preload(it, preloadScope) }
    }

    override fun cachedOwnedShips(): List<OwnedShip> {
        val snapshot = currentAccountInventory(memoryOnly = true)
        // The first composition must never parse the account JSON on the
        // Compose thread. `init` preloads this snapshot on IO; until it is
        // ready, the bundled projection supplies the immediate frame.
        val hydrated = snapshot
        return if (hydrated != null) resolveOwnedShips(hydrated) else fallback.cachedOwnedShips()
    }

    override fun cachedInventory(): List<HangarItem> {
        val snapshot = currentAccountInventory(memoryOnly = true)
            // Disk hydration is performed by the repository preload job. A
            // synchronous fallback here would block first draw on a large
            // hangar snapshot and can trigger an Android input ANR.
        return snapshot ?: fallback.cachedInventory()
    }

    override suspend fun awaitCachedOwnedShips(): List<OwnedShip> {
        val snapshot = awaitCurrentAccountInventory()
        return if (snapshot != null) resolveOwnedShips(snapshot) else fallback.awaitCachedOwnedShips()
    }

    override suspend fun awaitCachedInventory(): List<HangarItem> = awaitCurrentAccountInventory()
        ?: fallback.awaitCachedInventory()

    override suspend fun ownedShips(): List<OwnedShip> {
        val items = inventory()
        return resolveOwnedShips(items)
    }

    override fun cachedUpgradeTargets(upgradeId: Long): List<HangarItem> {
        val account = auth.currentAccountSnapshotKey() ?: return emptyList()
        val ids = upgradeTargetIds[account to upgradeId] ?: return emptyList()
        return cachedInventory().filter { it.id in ids }
    }

    override fun mutationAccountKey(): String? = auth.currentAccountSnapshotKey()

    override suspend fun applyOwnedUpgrade(request: ApplyOwnedUpgradeRequest, password: String): UpgradeActionResult {
        check(auth.currentAccountSnapshotKey() == request.expectedAccount) { "账户已变更，请重新确认" }
        check(upgradeTargets(request.upgradeId).any { it.id == request.pledgeId }) { "该物品已不符合升级条件" }
        val result = auth.applyOwnedUpgrade(request, password)
        if (result.status != UpgradeActionStatus.REJECTED) {
            val updated = runCatching { refreshInventory() }
            if (result.status == UpgradeActionStatus.CONFIRMED && updated.isFailure) {
                return result.copy(message = "升级已成功，机库刷新失败，请稍后刷新")
            }
        }
        return result
    }

    override suspend fun upgradeTargets(upgradeId: Long): List<HangarItem> = withContext(Dispatchers.IO) {
        require(upgradeId > 0)
        val account = auth.currentAccountSnapshotKey() ?: error("请先登录 RSI")
        val response = auth.accountPost("api/account/chooseUpgradeTarget", JSONObject().put("upgrade_id", upgradeId.toString()))
        check(response.optInt("success") == 1) {
            response.optString("msg").ifBlank { "无法获取可升级机库物品" }
        }
        val ids = parseUpgradeTargetIds(response.optJSONObject("data")?.optString("rendered").orEmpty())
        upgradeTargetIds[account to upgradeId] = ids
        inventory().filter { it.id in ids }
    }

    private suspend fun enrichShipValues(items: List<HangarItem>): List<HangarItem> {
        val values = runCatching {
            val ships = auth.shipUpgradeCatalog().optJSONObject("data")?.optJSONArray("ships") ?: error("升级舰船目录为空")
            shipImages = buildMap {
                for (index in 0 until ships.length()) {
                    val ship = ships.optJSONObject(index) ?: continue
                    val image = usableHangarImage(ship.optJSONObject("medias")?.optString("productThumbMediumAndSmall"))
                    if (image != null) put(shipAlias(ship.optString("name")), rsiAssetUrl(image))
                }
            }
            shipIds = buildMap {
                for (index in 0 until ships.length()) {
                    val ship = ships.optJSONObject(index) ?: continue
                    val id = ship.optInt("id")
                    val name = ship.optString("name")
                    if (id > 0 && name.isNotBlank()) put(shipAlias(name), id)
                }
            }
            buildMap {
                for (index in 0 until ships.length()) {
                    val ship = ships.optJSONObject(index) ?: continue
                    val name = ship.optString("name").trim()
                    val msrp = ship.optInt("msrp", 0)
                    if (name.isNotBlank() && msrp > 0) put(shipAlias(name), msrp)
                }
            }
        }.onFailure { Log.w("RefugeHangarAudit", "ship MSRP refresh failed") }
            .getOrNull()?.takeIf { it.isNotEmpty() }?.also { shipValues = it } ?: shipValues.orEmpty()
        if (values.isEmpty()) return items
        return items.map { item ->
            val resolvedValue = item.resolvedFinalShip?.let { values[shipAlias(it)] }
            val fromValue = item.upgradeFrom?.let { values[shipAlias(it)] }
            val toValue = item.upgradeTo?.let { values[shipAlias(it)] }
            val marketCents = when {
                item.isUpgrade && fromValue != null && toValue != null -> (toValue - fromValue).coerceAtLeast(0)
                !item.isUpgrade && resolvedValue != null -> resolvedValue
                else -> null
            }
            val market = marketCents?.let(::formatHangarCents) ?: item.currentValue
            item.copy(
                shipId = item.resolvedFinalShip?.let { shipIds[shipAlias(it)] } ?: item.shipId,
                imageUrl = if (item.isUpgrade) item.displayImageUrl
                    ?: item.upgradeTo?.let { shipImages[shipAlias(it)] } else item.imageUrl,
                currentValue = market,
                savings = usdDifference(market, item.price),
                upgradeFromPrice = fromValue?.let(::formatHangarCents) ?: item.upgradeFromPrice,
                upgradeToPrice = toValue?.let(::formatHangarCents) ?: item.upgradeToPrice,
                includedEntries = item.includedEntries.map { entry ->
                    val childValue = if (entry.kind.equals("ship", true) || entry.kind == "舰船") values[shipAlias(entry.title)] else null
                    if (childValue == null) entry else entry.copy(value = formatHangarCents(childValue),
                        shipId = shipIds[shipAlias(entry.title)])
                },
            )
        }
    }



    private fun usdDifference(current: String, paid: String): String {
        fun amount(value: String) = Regex("[0-9]+(?:\\.[0-9]+)?").find(value.replace(",", ""))?.value?.toDoubleOrNull()
        val currentAmount = amount(current) ?: return "—"
        val paidAmount = amount(paid) ?: return "—"
        val difference = (currentAmount - paidAmount).coerceAtLeast(0.0)
        return if (difference % 1.0 == 0.0) "$${difference.toInt()}" else String.format(Locale.US, "$%.2f", difference)
    }

    private fun resolveOwnedShips(items: List<HangarItem>): List<OwnedShip> =
        items.flatMap { it.ownedShips(m80Image, fallbackImage) }

    override suspend fun inventory(): List<HangarItem> =
        if (auth.currentAccountSnapshotKey() == null) emptyList() else readInventory(force = false)

    override suspend fun refreshInventory(): List<HangarItem> = readInventory(force = true)

    private suspend fun readInventory(force: Boolean): List<HangarItem> {
        val session = auth.session()?.takeIf(RsiSession::isAuthenticated) ?: error("请先登录 RSI")
        val account = accountSnapshotKey(session.email)
        val epoch = inventoryEpoch.get()
        val items = refresh.await("$account:${session.generation}:$epoch", force) {
            // RSI uses page zero for pagination metadata and one-based pages for pledges.
            val total = auth.hangarIndexPageCount(session.generation)
            val rows = buildList {
                for (page in 1..total) {
                    val parsed = parseRows(auth.hangarPage(page, session.generation), page)
                    check(total == 1 || parsed.isNotEmpty()) { "机库第 ${page} 页缺少物品，请重试" }
                    addAll(parsed)
                }
            }
            check(rows.all { it.id > 0 } && rows.distinctBy { it.id }.size == rows.size) { "机库编号缺失或重复" }
            val previous = snapshots.await(account).orEmpty().associateBy { it.id }
            val enriched = enrichShipValues(rows.map { row ->
                val old = previous[row.id]
                if (!row.isUpgrade || old == null || old.upgradeFrom != row.upgradeFrom || old.upgradeTo != row.upgradeTo) row
                else row.copy(upgradeFromPrice = old.upgradeFromPrice, upgradeToPrice = old.upgradeToPrice,
                    currentValue = old.currentValue, savings = old.savings)
            })
            synchronized(inventoryEpoch) {
                check(auth.session()?.generation == session.generation && auth.currentAccountSnapshotKey() == account &&
                    inventoryEpoch.get() == epoch) { "机库已变更，请重新刷新" }
                // A confirmed exchange can take a moment to disappear upstream.
                // Keep it out of the actionable snapshot while RSI catches up.
                val journal = pledgeJournal.all
                val current = enriched.filterNot { journal["$account:${it.id}"] == "confirmed:RECLAIM" }
                writeHangarSnapshot(snapshots.file(account), current)
                snapshots.put(account, current)
                if (journal.isNotEmpty()) {
                    val present = enriched.mapTo(hashSetOf()) { it.id }
                    val retired = journal.filter { (key, value) ->
                        key.startsWith("$account:") && (value == "confirmed:RECLAIM" || value == "pending:RECLAIM") &&
                            key.substringAfter(':').toLongOrNull()?.let { it !in present } == true
                    }
                    if (retired.isNotEmpty()) pledgeJournal.edit { retired.keys.forEach { remove(it) } }
                }
                current
            }
        }
        check(auth.currentAccountSnapshotKey() == account) { "账户已变更，请重新刷新" }
        return items
    }

    override val needsPledgeDeviceVerification: Boolean get() = true

    private fun pledgeMarker(account: String, id: Long) = pledgeJournal.getString("$account:$id", null)

    private fun recordPledge(account: String, id: Long, value: String?) {
        check(pledgeJournal.edit().putString("$account:$id", value).commit()) { "无法保存提交状态" }
    }

    override suspend fun submitPledge(request: PledgeActionRequest, expectedAccount: String?, deviceVerified: Boolean): UpgradeActionResult =
        pledgeMutex.withLock {
            require(deviceVerified) { "请先完成设备安全验证" }
            val account = expectedAccount ?: error("请先登录 RSI 并刷新机库")
            withContext(Dispatchers.IO + kotlinx.coroutines.NonCancellable) {
                submitPledgeChange(
                    request, verifyAccount = { check(auth.currentAccountSnapshotKey() == account) { "账户已变更，请重新选择物品" } },
                    readFresh = { refreshInventory() }, prepareSession = { auth.preparePledgeSession(account) },
                    readMarker = { pledgeMarker(account, request.pledgeId) },
                    writeMarker = { value -> recordPledge(account, request.pledgeId, value) },
                    send = { auth.postGiftChange(request, account) },
                    invalidate = {
                        synchronized(inventoryEpoch) { inventoryEpoch.incrementAndGet() }
                        upgradeTargetIds.keys.removeAll { it.first == account }
                    },
                )
            }
        }

    override suspend fun reclaim(request: HangarReclaimRequest, deviceVerified: Boolean): HangarReclaimResult =
        reclaim(request, deviceVerified) {}

    internal suspend fun reclaim(request: HangarReclaimRequest, deviceVerified: Boolean, progress: (Int) -> Unit): HangarReclaimResult {
        check(pledgeMutex.tryLock()) { "另一个机库操作正在进行" }
        try {
            val account = request.expectedAccount ?: error("请先登录 RSI 并重新选择物品")
            val generation = checkNotNull(request.generation) { "请重新打开回收页面" }
            fun checkOwner() = check(mutationAccountKey() == account && auth.session()?.generation == generation) {
                "账户已变更，请重新确认"
            }
            checkOwner()
            return withContext(Dispatchers.IO) {
                runHangarReclaim(request, deviceVerified,
                    validate = { ids ->
                        val ready = kotlinx.coroutines.withTimeoutOrNull(30_000) {
                            val fresh = verifyReclaimSelection(ids, awaitCurrentAccountInventory().orEmpty(),
                                readPage = { page -> parseRows(auth.hangarPage(page, generation), page) },
                                reload = { refreshInventory() })
                            checkOwner()
                            for (id in ids) {
                                val item = fresh.getValue(id)
                                check(item.price == request.reviewedPrice && item.originalName == request.reviewedName) {
                                    "所选物品已变化，请重新选择"
                                }
                                pledgeMarker(account, id)?.let { prior ->
                                    check(observedPledgeState(prior.substringAfter(':'), item)) {
                                        "请先在机库日志核对上次操作"
                                    }
                                    recordPledge(account, id, null)
                                }
                            }
                            auth.preparePledgeSession(account)
                            checkOwner()
                            true
                        }
                        check(ready == true) { "核对物品超时，未提交回收" }
                    },
                    send = { id, body ->
                        checkOwner()
                        progress(request.pledgeIds.indexOf(id) + 1)
                        recordPledge(account, id, "pending:RECLAIM")
                        val response = auth.reclaimPledge(body, account)
                        if (response.getInt("success") == 1) {
                            null
                        } else {
                            recordPledge(account, id, null)
                            response.optString("msg").ifBlank { "RSI 拒绝回收，已停止后续请求" }
                        }
                    },
                    onConfirmed = { id ->
                        upgradeTargetIds.keys.removeAll { it.first == account }
                        synchronized(inventoryEpoch) {
                            inventoryEpoch.incrementAndGet()
                            val remaining = snapshots.get(account).orEmpty().filterNot { it.id == id }
                            snapshots.put(account, remaining)
                            writeHangarSnapshot(snapshots.file(account), remaining)
                        }
                        recordPledge(account, id, "confirmed:RECLAIM")
                    },
                    // The UI already revalidates on return. Never hold the result
                    // behind a second, potentially long, full inventory read.
                    refresh = {},
                )
            }
        } finally {
            pledgeMutex.unlock()
        }
    }

    private fun currentAccountInventory(memoryOnly: Boolean = false): List<HangarItem>? =
        auth.currentAccountSnapshotKey()?.let { accountKey ->
            if (memoryOnly) snapshots.peek(accountKey) else snapshots.get(accountKey)
        }

    internal suspend fun awaitCurrentAccountInventory(): List<HangarItem>? =
        auth.currentAccountSnapshotKey()?.let { accountKey ->
            snapshots.await(accountKey).takeIf { auth.currentAccountSnapshotKey() == accountKey }
        }

    private fun readHangarSnapshot(file: File): List<HangarItem>? = runCatching {
        if (!file.isFile) return@runCatching null
        val rows = JSONArray(file.readText())
        buildList<HangarItem> {
            for (index in 0 until rows.length()) rows.optJSONObject(index)?.let { row ->
                val includedEntries = row.optJSONArray("includedEntries")?.let { values ->
                    buildList {
                        for (entryIndex in 0 until values.length()) values.optJSONObject(entryIndex)?.let { entry ->
                            add(
                                HangarIncludedItem(
                                    title = entry.optString("title"),
                                    imageUrl = entry.optString("imageUrl").takeIf { it.isNotBlank() },
                                    kind = entry.optString("kind"),
                                    subtitle = entry.optString("subtitle"),
                                    value = entry.optString("value", "—"),
                                    shipId = entry.optInt("shipId").takeIf { it > 0 },
                                ),
                            )
                        }
                    }
                }.orEmpty()
                val finalShip = row.optString("resolvedFinalShip").takeIf { it.isNotBlank() }
                add(
                    HangarItem(
                        title = row.optString("title"),
                        price = row.optString("price", "—"),
                        date = row.optString("date", "—"),
                        imageRes = if (finalShip.equals("M80", true) || row.optString("title").contains("M80", true)) m80Image else fallbackImage,
                        isGiftable = row.optBoolean("isGiftable"),
                        isReclaimable = row.optBoolean("isReclaimable"),
                        originalName = row.optString("originalName", "—"),
                        typeLabel = row.optString("typeLabel", "机库项目"),
                        insurance = row.optString("insurance", "—"),
                        currentValue = row.optString("currentValue", row.optString("price", "—")),
                        savings = row.optString("savings", "$0"),
                        includedItems = row.optJSONArray("includedItems")?.let { values ->
                            buildList { for (itemIndex in 0 until values.length()) add(values.optString(itemIndex)) }
                        }.orEmpty(),
                        upgradeFrom = row.optString("upgradeFrom").takeIf { it.isNotBlank() },
                        upgradeTo = row.optString("upgradeTo").takeIf { it.isNotBlank() },
                        upgradeFromPrice = row.optString("upgradeFromPrice").takeIf { it.isNotBlank() },
                        upgradeToPrice = row.optString("upgradeToPrice").takeIf { it.isNotBlank() },
                        includedEntries = includedEntries,
                        containedShip = row.optString("containedShip").takeIf { it.isNotBlank() },
                        imageUrl = row.optString("imageUrl").takeIf { it.isNotBlank() },
                        id = row.optLong("id"),
                        status = row.optString("status", "—"),
                        canUpgrade = row.optBoolean("canUpgrade"),
                        isUpgrade = row.optBoolean("isUpgrade"),
                        resolvedFinalShip = finalShip,
                        page = row.optInt("page"),
                        shipId = row.optInt("shipId").takeIf { it > 0 },
                        quantity = row.optInt("quantity", 1).coerceAtLeast(1),
                        idList = row.optJSONArray("idList")?.let { ids ->
                            buildList { for (index in 0 until ids.length()) ids.optLong(index).takeIf { it > 0 }?.let(::add) }
                        }?.takeIf { it.isNotEmpty() } ?: listOf(row.optLong("id")).filter { it > 0 },
                    ).withPledgeTerms(),
                )
            }
        }
    }.onFailure { Log.w("RefugeHangarAudit", "snapshot read failed") }.getOrNull()

    private fun writeHangarSnapshot(file: File, items: List<HangarItem>) {
        runCatching {
            val rows = JSONArray()
            items.forEach { item ->
                val includedEntries = JSONArray()
                item.includedEntries.forEach { entry ->
                    includedEntries.put(
                        JSONObject()
                            .put("title", entry.title)
                            .put("imageUrl", entry.imageUrl ?: "")
                            .put("kind", entry.kind)
                            .put("subtitle", entry.subtitle)
                            .put("value", entry.value)
                            .put("shipId", entry.shipId),
                    )
                }
                rows.put(
                    JSONObject()
                        .put("title", item.title)
                        .put("price", item.price)
                        .put("date", item.date)
                        .put("isGiftable", item.isGiftable)
                        .put("isReclaimable", item.isReclaimable)
                        .put("originalName", item.originalName)
                        .put("typeLabel", item.typeLabel)
                        .put("insurance", item.insurance)
                        .put("currentValue", item.currentValue)
                        .put("savings", item.savings)
                        .put("quantity", item.quantity)
                        .put("idList", JSONArray(item.idList))
                        .put("includedItems", JSONArray(item.includedItems))
                        .put("upgradeFrom", item.upgradeFrom ?: "")
                        .put("upgradeTo", item.upgradeTo ?: "")
                        .put("upgradeFromPrice", item.upgradeFromPrice ?: "")
                        .put("upgradeToPrice", item.upgradeToPrice ?: "")
                        .put("includedEntries", includedEntries)
                        .put("containedShip", item.containedShip ?: "")
                        .put("imageUrl", item.imageUrl ?: "")
                        .put("id", item.id)
                        .put("status", item.status)
                        .put("canUpgrade", item.canUpgrade)
                        .put("isUpgrade", item.isUpgrade)
                        .put("resolvedFinalShip", item.resolvedFinalShip ?: "")
                        .put("page", item.page)
                        .put("shipId", item.shipId),
                )
            }
            file.writeText(rows.toString())
        }.onFailure { Log.w("RefugeHangarAudit", "snapshot write failed") }
    }

    private fun parseRows(html: String, page: Int): List<HangarItem> {
        return hangarPageRows(html).map { row ->
            val window = row.outerHtml()
            val name = row.selectFirst(".js-pledge-name")?.attr("value").orEmpty()
            check(name.isNotBlank()) { "RSI 机库物品名称缺失" }
            val pledgeId = row.selectFirst(".js-pledge-id")?.attr("value")?.toLongOrNull() ?: 0L
            val price = row.selectFirst(".js-pledge-value")?.attr("value")?.let(::price) ?: "—"
            val date = text(window, "date-col")
                ?.takeUnless { it.equals("Created:", true) || it.isBlank() }
                ?: Regex("(?is)date-col.*?((?:January|February|March|April|May|June|July|August|September|October|November|December)\\s+\\d{1,2},\\s+\\d{4})")
                    .find(window)?.groupValues?.getOrNull(1)
                ?: Regex("(?i)(January|February|March|April|May|June|July|August|September|October|November|December)\\s+\\d{1,2},\\s+\\d{4}")
                    .find(window)?.value
                ?: Regex("\\b\\d{4}[-/]\\d{2}[-/]\\d{2}\\b").find(window)?.value
                ?: Regex("(?i)(?:datetime|data-date|data-created|created)[^=]*=[\\\"']([^\\\"']+)").find(window)?.groupValues?.getOrNull(1)
                ?: "—"
            val decoded = name.trim()
            val includedEntries = extractIncludedEntries(row)
            val alsoContainsItems = row.select(".title").map { it.text().trim() }.filter { it.isNotBlank() }
            val containedShip = includedEntries.firstOrNull { it.kind.equals("ship", true) }?.title
            // Cosmetic packages can mention their target ship (for example an M80
            // paint pack). They remain inventory rows and must never become a hero
            // ship card merely because the items-col contains a ship name.
            val cosmetic = isCosmeticTitle(decoded)
            val upgradeData = row.selectFirst(".js-upgrade-data")?.attr("value")?.takeIf { it.isNotBlank() }
            val isUpgrade = upgradeData != null
            val upgrade = upgradeData?.let { runCatching { JSONObject(it) }.getOrNull() }
            val origin = upgrade?.optJSONArray("match_items")?.optJSONObject(0)?.optString("name")?.takeIf { it.isNotBlank() }
            val targets = upgrade?.optJSONArray("target_items")
            val targetNames = buildList {
                for (index in 0 until (targets?.length() ?: 0)) {
                    targets?.optJSONObject(index)?.optString("name")?.trim()?.takeIf { it.isNotEmpty() }?.let(::add)
                }
            }
            val finalShip = when {
                isUpgrade -> targetNames.firstOrNull()
                !cosmetic -> containedShip
                else -> null
            }
            val ship = finalShip != null
            val type = when {
                isUpgrade -> "升级"
                ship -> "舰船 / 游戏包"
                cosmetic -> "涂装"
                decoded.contains("armor", true) || decoded.contains("gear", true) || decoded.contains("装备") -> "装备"
                else -> "机库项目"
            }
            HangarItem(
                title = decoded,
                price = price,
                date = cleanDate(date),
                imageRes = if (isM80(decoded) || finalShip.equals("M80", true)) m80Image else fallbackImage,
                originalName = decoded,
                typeLabel = type,
                isGiftable = row.selectFirst(".shadow-button.js-gift, .shadow-button.js-gift-v2") != null,
                isReclaimable = row.selectFirst(".shadow-button.js-reclaim") != null,
                currentValue = price,
                containedShip = containedShip,
                includedItems = (alsoContainsItems + targetNames.drop(1)).distinct(),
                includedEntries = includedEntries,
                imageUrl = pledgeArtwork(row.selectFirst("div.image")),
                id = pledgeId,
                status = row.selectFirst(".availability")?.text()?.trim()?.takeIf { it.isNotEmpty() } ?: "—",
                canUpgrade = row.selectFirst(".shadow-button.js-apply-upgrade") != null,
                isUpgrade = isUpgrade,
                upgradeFrom = origin,
                upgradeTo = targetNames.firstOrNull(),
                resolvedFinalShip = finalShip,
                page = page,
            ).withPledgeTerms { row.text() }
        }.toList()
    }

    private fun text(html: String, className: String): String? = Regex("(?is)<[^>]*class=[\"'][^\"']*\\b$className\\b[^\"']*[\"'][^>]*>(.*?)</[^>]+>")
        .find(html)?.groupValues?.getOrNull(1)?.replace(Regex("<[^>]+>"), "")?.trim()

    private fun price(raw: String): String = Regex("[0-9]+(?:\\.[0-9]+)?").find(raw.replace(",", ""))?.value?.toDoubleOrNull()?.let {
        if (it % 1.0 == 0.0) String.format(Locale.US, "$%.0f", it)
        else String.format(Locale.US, "$%.2f", it)
    } ?: raw

    private fun cleanDate(raw: String): String {
        val cleaned = Html.fromHtml(raw, Html.FROM_HTML_MODE_LEGACY).toString()
            .replace(Regex("(?i)created:\\s*"), "")
            .replace(Regex("\\s+"), " ")
            .trim()
        if (Regex("\\d{4}年\\d{2}月\\d{2}日").matches(cleaned)) return cleaned
        return runCatching {
            java.time.LocalDate.parse(
                cleaned,
                java.time.format.DateTimeFormatter.ofPattern("MMMM d, yyyy", Locale.US),
            ).format(java.time.format.DateTimeFormatter.ofPattern("yyyy年MM月dd日", Locale.CHINA))
        }.getOrDefault(cleaned)
    }

    private fun isM80(title: String) = title.contains("M80", true)
    private fun isUpgradeTitle(title: String) = Regex("(?i)\\b(upgrade|ccu)\\b|升级").containsMatchIn(title)

    private fun isCosmeticTitle(title: String) = !Regex("(?i)^standalone\\s+ships?\\b|^单船").containsMatchIn(title) && Regex(
        "(?i)(paint|paints|livery|skin|涂装|油漆|纹理|涂层)",
    ).containsMatchIn(title)

    private fun pledgeArtwork(image: org.jsoup.nodes.Element?): String? {
        val style = image?.attr("style") ?: return null
        return Regex("""(?i)url\(\s*['"]?([^'")]+)""").find(style)?.groupValues?.get(1)?.trim()?.let(::rsiAssetUrl)
    }

    private fun extractIncludedEntries(row: org.jsoup.nodes.Element): List<HangarIncludedItem> =
        row.select(".with-images .item").mapNotNull { entry ->
            val title = entry.selectFirst(".title")?.text()?.trim()?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
            HangarIncludedItem(title, pledgeArtwork(entry.selectFirst(".image")),
                entry.selectFirst(".kind")?.text().orEmpty(), entry.selectFirst(".liner")?.text().orEmpty())
        }

}

/** Online account projection used by the Profile page; scoped cache remains the safe fallback. */
class RsiLiveProfileRepository(
    context: Context,
    private val auth: RsiAuthDataSource,
    private val fallback: ProfileRepository,
    private val hangar: HangarRepository,
) : ProfileRepository {
    private val preloadScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val snapshots = AccountSnapshotCache(
        context.filesDir,
        "profile",
        ::readProfileSnapshot,
        ::hasMeaningfulProfileSnapshot,
        { legacy, scoped -> retainMeaningfulProfileSnapshot(legacy, scoped) },
    )
    private val refresh = RepositoryRefresh<ProfileData>(minimumIntervalMillis = PROFILE_REFRESH_DEBOUNCE_MILLIS)

    init {
        auth.currentAccountSnapshotKey()?.let { snapshots.preload(it, preloadScope) }
    }

    override fun cachedProfile(): ProfileData {
        val session = auth.session() ?: return ProfileData()
        val accountKey = auth.currentAccountSnapshotKey()
        val cached = accountKey?.let { profileFallback(it, snapshots.peek(it)) } ?: ProfileData()
        return cached.copy(
            isAuthenticated = session.isAuthenticated,
        )
    }

    override suspend fun awaitCachedProfile(): ProfileData {
        val session = auth.session() ?: return ProfileData()
        val accountKey = auth.currentAccountSnapshotKey()
            ?: return ProfileData(isAuthenticated = session.isAuthenticated)
        val scoped = snapshots.await(accountKey)
            .takeIf { auth.currentAccountSnapshotKey() == accountKey }
        // The bundled fallback is parsed by its own IO-bound await path. Do
        // not call fallback.cachedProfile() here: this method is reached from
        // a Compose coroutine and must remain cache-first without blocking the
        // main thread on JSON parsing.
        val bundled = fallback.awaitCachedProfile()
        return profileFallback(accountKey, scoped, bundled).copy(isAuthenticated = session.isAuthenticated)
    }

    override suspend fun profile(): ProfileData =
        if (auth.currentAccountSnapshotKey() == null) ProfileData() else readProfile(force = false)

    override suspend fun refreshProfile(): ProfileData = readProfile(force = true)

    private suspend fun readProfile(force: Boolean): ProfileData {
        val key = auth.currentAccountSnapshotKey() ?: error("请先登录 RSI")
        val result = refresh.await(key, force) { loadProfile(key) }
        check(auth.currentAccountSnapshotKey() == key) { "账户已变更，请重新刷新" }
        return result
    }

    private suspend fun loadProfile(accountKey: String): ProfileData = withContext(Dispatchers.IO) {
        val session = auth.session() ?: error("请先登录 RSI")
        val fallbackProfile = profileFallback(accountKey, snapshots.get(accountKey), fallback.awaitCachedProfile())
        val account = auth.accountGraphql().optJSONObject("data")?.optJSONObject("account")
        check(account != null && !account.optBoolean("isAnonymous") &&
            listOf("nickname", "username").any { account.optString(it).isNotBlank() }) {
            "暂时无法读取 RSI 账户资料"
        }
        val organizationGraphql = account.optJSONObject("badgeIcons")
            ?.optJSONObject("organization")
        val organizationNameFromGraphql = organizationGraphql?.optString("name")
            ?.takeIf { it.isNotBlank() }
        val organizationImageFromGraphql = organizationGraphql?.optString("icon")
            ?.takeIf { it.isNotBlank() }
            ?.let(::rsiAssetUrl)
        val inventory = hangar.inventory()
        // Melt value includes every hangar line, including CCUs and gear.
        val meltTotal = inventory.asSequence()
            .mapNotNull { numericUsd(it.price) }
            .sum()
        // Original value uses enriched ship MSRP and CCU MSRP deltas.
        val retailTotal = inventory.asSequence()
            .mapNotNull { numericUsd(it.currentValue)?.takeIf { value -> value > 0.0 } ?: numericUsd(it.price) }
            .sum()
        val hasGamePackage = account.optBoolean("hasGamePackage", false).takeIf { account.has("hasGamePackage") }
        val hangarValue = formatUsdValue(meltTotal)
        val retailValue = formatUsdValue(retailTotal)
        val billing = auth.getPage("account/billing")
        val handle = resolveRsiProfileHandle(
            graphqlNickname = account.optString("nickname").takeIf { it.isNotBlank() },
            graphqlUsername = account.optString("username").takeIf { it.isNotBlank() },
            accountHtml = billing,
            cachedHandle = fallbackProfile.handle,
        )
        val citizen = handle?.let { candidate ->
            auth.getPage("citizens/${android.net.Uri.encode(candidate)}")
        }
        val citizenHtml = citizen.orEmpty()
        val citizenProfile = parseRsiCitizenProfile(citizenHtml)
        val citizenDossierAvailable = isRsiCitizenDossier(citizenHtml)
        check(citizenDossierAvailable) { "RSI 公民档案读取失败" }
        val credit = auth.creditGraphql()
        val totalSpent = Regex("(?is)<div[^>]+class=[\"'][^\"']*spent-line[^\"']*[\"'][^>]*>.*?<em>\\s*\\$?([0-9,.]+)")
            .findAll(billing).lastOrNull()?.groupValues?.getOrNull(1)?.let { "$$it" }
            ?: error("RSI 账单消费汇总读取失败")
        val creditValue = ledgerValue(credit, "ledgerCredit", monetary = true)
        val uecValue = ledgerValue(credit, "ledgerUec")
        val recValue = ledgerValue(credit, "ledgerRec")
        check(listOf(creditValue, uecValue, recValue).none { it == "—" }) { "RSI 账户余额读取失败" }
        val avatar = account.optString("avatar").ifBlank {
            citizenProfile.avatarPath.orEmpty()
        }.takeIf { it.isNotBlank() }?.let(::rsiAssetUrl) ?: fallbackProfile.avatarUrl
        val organizationName = if (citizenDossierAvailable) {
            citizenProfile.organizationName
        } else {
            organizationNameFromGraphql ?: fallbackProfile.organizationName
        }
        val organizationImage = if (citizenDossierAvailable) {
            citizenProfile.organizationImagePath?.let(::rsiAssetUrl)
        } else {
            organizationImageFromGraphql ?: fallbackProfile.organizationImage
        }
        val organizationIdFromGraphql = organizationGraphql?.optString("url")
            ?.let { Regex("(?i)/orgs/([^/?#]+)").find(it)?.groupValues?.getOrNull(1) }
            ?.takeIf { it.isNotBlank() }
        val organizationId = if (citizenDossierAvailable) {
            citizenProfile.organizationId
        } else {
            organizationIdFromGraphql ?: fallbackProfile.organizationId
        }
        val organizationRank = if (citizenDossierAvailable) {
            citizenProfile.organizationRank
        } else {
            fallbackProfile.organizationRank
        }
        val organizationLevel = if (citizenDossierAvailable) {
            citizenProfile.organizationLevel
        } else {
            fallbackProfile.organizationLevel
        }
        val register = citizenProfile.enlisted ?: account.optString("createdAt").takeIf { it.isNotBlank() }
            ?: fallbackProfile.registerDate
        val profile = sanitizeCachedProfile(fallbackProfile.copy(
            handle = handle ?: fallbackProfile.handle,
            displayName = account.optString("displayname").takeIf { it.isNotBlank() } ?: fallbackProfile.displayName,
            rank = organizationRank ?: fallbackProfile.rank,
            organizationId = organizationId,
            organizationName = organizationName,
            organizationRank = organizationRank,
            organizationLevel = organizationLevel,
            organizationImage = organizationImage,
            level = organizationLevel.takeIf { it > 0 }?.toString()
                ?: if (citizenDossierAvailable) "—" else fallbackProfile.level,
            registerDate = register,
            totalSpent = totalSpent,
            hangarValue = hangarValue,
            currentValue = retailValue,
            credit = creditValue,
            uec = uecValue,
            rec = recValue,
            referralCode = account.optString("referral_code").takeIf { it.isNotBlank() } ?: fallbackProfile.referralCode,
            avatarUrl = avatar,
            email = account.optString("email").takeIf { it.isNotBlank() } ?: fallbackProfile.email,
            username = account.optString("username").takeIf { it.isNotBlank() } ?: fallbackProfile.username,
            hasGamePackage = hasGamePackage ?: fallbackProfile.hasGamePackage,
            isAuthenticated = session.isAuthenticated,
        ))
        check(auth.currentAccountSnapshotKey() == accountKey) { "账户已变更，请重新刷新" }
        val result = profile
        if (result.isAuthenticated && result.handle.isNotBlank() && result.handle != "RSI 账户") {
            val sanitized = retainRsiProfileRefresh(
                previous = snapshots.get(accountKey),
                refreshed = sanitizeCachedProfile(result),
                citizenDossierAvailable = citizenDossierAvailable,
            ).copy(
                totalSpent = totalSpent, hangarValue = hangarValue, currentValue = retailValue,
                credit = creditValue, uec = uecValue, rec = recValue,
            )
            check(auth.currentAccountSnapshotKey() == accountKey) { "账户已变更，请重新刷新" }
            snapshots.put(accountKey, sanitized)
            writeProfileSnapshot(snapshots.file(accountKey), sanitized)
            return@withContext sanitized
        }
        result
    }

    private fun readProfileSnapshot(file: File): ProfileData? = runCatching {
        if (!file.isFile) return@runCatching null
        val row = JSONObject(file.readText())
        sanitizeCachedProfile(ProfileData(
            handle = row.optString("handle", "RSI 账户"),
            displayName = row.optString("displayName").takeIf { it.isNotBlank() },
            city = row.optString("city", "—"),
            rank = row.optString("rank", "—"),
            organizationId = row.optString("organizationId").takeIf { it.isNotBlank() },
            organizationName = row.optString("organizationName").takeIf { it.isNotBlank() },
            organizationRank = row.optString("organizationRank").takeIf { it.isNotBlank() },
            organizationLevel = row.optInt("organizationLevel", 0),
            organizationImage = row.optString("organizationImage").takeIf { it.isNotBlank() },
            level = row.optString("level", "—"),
            totalSpent = row.optString("totalSpent", "—"),
            hangarValue = row.optString("hangarValue", "—"),
            credit = row.optString("credit", "—"),
            registerDate = row.optString("registerDate", "—"),
            uec = row.optString("uec", "—"),
            rec = row.optString("rec", "—"),
            currentValue = row.optString("currentValue", "—"),
            referralCode = row.optString("referralCode", "—"),
            avatarUrl = row.optString("avatarUrl").takeIf { it.isNotBlank() },
            email = row.optString("email").takeIf { it.isNotBlank() },
            username = row.optString("username").takeIf { it.isNotBlank() },
            hasGamePackage = row.opt("hasGamePackage") as? Boolean,
            isAuthenticated = row.optBoolean("isAuthenticated", false),
        ))
    }.onFailure { Log.w("RefugeProfileAudit", "profile snapshot read failed") }.getOrNull()

    private fun writeProfileSnapshot(file: File, profile: ProfileData) {
        runCatching {
            file.writeText(
                JSONObject()
                    .put("schemaVersion", PROFILE_SNAPSHOT_SCHEMA_VERSION)
                    .put("handle", profile.handle)
                    .put("displayName", profile.displayName ?: "")
                    .put("city", profile.city)
                    .put("rank", profile.rank)
                    .put("organizationId", profile.organizationId ?: "")
                    .put("organizationName", profile.organizationName ?: "")
                    .put("organizationRank", profile.organizationRank ?: "")
                    .put("organizationLevel", profile.organizationLevel)
                    .put("organizationImage", profile.organizationImage ?: "")
                    .put("level", profile.level)
                    .put("totalSpent", profile.totalSpent)
                    .put("hangarValue", profile.hangarValue)
                    .put("credit", profile.credit)
                    .put("registerDate", profile.registerDate)
                    .put("uec", profile.uec)
                    .put("rec", profile.rec)
                    .put("currentValue", profile.currentValue)
                    .put("referralCode", profile.referralCode)
                    .put("avatarUrl", profile.avatarUrl ?: "")
                    .put("email", profile.email ?: "")
                    .put("username", profile.username ?: "")
                    .put("hasGamePackage", profile.hasGamePackage)
                    .put("isAuthenticated", profile.isAuthenticated)
                    .toString(),
            )
        }.onFailure { Log.w("RefugeProfileAudit", "profile snapshot write failed") }
    }

    private fun profileFallback(
        accountKey: String,
        scoped: ProfileData?,
        bundledProfile: ProfileData? = null,
    ): ProfileData {
        // Keep the account key in the helper signature so callers cannot
        // accidentally merge a snapshot from another signed-in account.
        if (auth.currentAccountSnapshotKey() != accountKey) return ProfileData()
        val bundled = sanitizeCachedProfile(bundledProfile ?: fallback.cachedProfile())
        val accountScoped = scoped?.let(::sanitizeCachedProfile) ?: ProfileData()
        return retainMeaningfulProfileSnapshot(bundled, accountScoped)
    }

    private fun numericUsd(value: String): Double? = Regex("[0-9]+(?:\\.[0-9]+)?")
        .find(value.replace(",", ""))?.value?.toDoubleOrNull()

    private fun formatUsdValue(value: Double): String = if (value % 1.0 == 0.0) {
        String.format(Locale.US, "$%.0f", value)
    } else {
        String.format(Locale.US, "$%.2f", value)
    }

    private fun ledgerValue(root: JSONObject, key: String, monetary: Boolean = false): String {
        val value = root.optJSONObject("data")?.optJSONObject("customer")
            ?.optJSONObject(key)?.optJSONObject("amount")?.opt("value") ?: return "—"
        if (monetary) {
            val cents = when (value) {
                is Number -> value.toLong()
                else -> value.toString().toLongOrNull()
            } ?: return "—"
            return if (cents % 100L == 0L) "$${cents / 100L}"
            else String.format(Locale.US, "$%.2f", cents / 100.0)
        }
        return when (value) {
            is Number -> String.format(Locale.US, "%,d", value.toLong())
            else -> value.toString()
        }
    }

    private companion object {
        const val PROFILE_REFRESH_DEBOUNCE_MILLIS = 2_000L
        const val PROFILE_SNAPSHOT_SCHEMA_VERSION = 2
    }
}

class RsiLiveBuybackRepository(
    context: Context,
    private val auth: RsiAuthDataSource,
    private val fallback: BuybackRepository,
    private val fallbackImage: Int,
    private val translation: TranslationRepository,
) : BuybackRepository {
    private val preloadScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val snapshots = AccountSnapshotCache(
        context.filesDir,
        "buyback_items",
        ::readSnapshot,
    )
    private val refresh = RepositoryRefresh<List<BuybackItem>>(minimumIntervalMillis = 1_000L)

    init {
        auth.currentAccountSnapshotKey()?.let { snapshots.preload(it, preloadScope) }
    }

    override fun cachedItems(): List<BuybackItem> = auth.currentAccountSnapshotKey()
        ?.let(snapshots::peek)
        ?.takeIf { it.isNotEmpty() }
        ?: fallback.cachedItems()

    override suspend fun awaitCachedItems(): List<BuybackItem> {
        val accountKey = auth.currentAccountSnapshotKey() ?: return emptyList()
        return snapshots.await(accountKey)
            ?.takeIf { auth.currentAccountSnapshotKey() == accountKey && it.isNotEmpty() }
            ?: fallback.awaitCachedItems()
    }

    suspend fun plannerItems(): List<BuybackItem>? {
        val owner = auth.currentAccountSnapshotKey() ?: return emptyList()
        return snapshots.await(owner)?.takeIf { auth.currentAccountSnapshotKey() == owner }
    }

    override suspend fun items(): List<BuybackItem> =
        if (auth.currentAccountSnapshotKey() == null) emptyList() else read(force = false)

    override suspend fun refreshItems(): List<BuybackItem> = read(force = true)

    private suspend fun read(force: Boolean): List<BuybackItem> {
        val account = auth.currentAccountSnapshotKey() ?: error("请先登录 RSI")
        val result = refresh.await(account, force) { loadBuyback(account) }
        check(auth.currentAccountSnapshotKey() == account) { "账户已变更，请重新刷新" }
        return result
    }

    private suspend fun loadBuyback(accountKey: String): List<BuybackItem> = withContext(Dispatchers.IO) {
        val parsed = mutableListOf<BuybackItem>()
        // Match the original repository contract: RSI pages are 1-based,
        // 100 rows per page, and pagination ends at the first empty page.
        for (page in 1..51) {
            val html = auth.getPage("account/buy-back-pledges?page=$page&pagesize=100")
            val rows = buybackRowRegex.findAll(html).toList()
            if (rows.isEmpty()) {
                val document = Jsoup.parse(html)
                check(document.select("h1,h2,h3,title").any {
                    it.text().contains(Regex("(?i)buy[ -]?back"))
                } && document.select("article.pledge").isEmpty()) { "RSI 未返回可核验的回购清单" }
                break
            }
            check(page <= 50) { "RSI 回购目录超过分页上限" }
            rows.mapNotNullTo(parsed) { match ->
                val row = match.groupValues[1]
                val title = Regex("(?is)<h1[^>]*>(.*?)</h1>").find(row)?.groupValues?.getOrNull(1)
                    ?.let { Html.fromHtml(it, Html.FROM_HTML_MODE_LEGACY).toString().trim() }
                    ?.takeIf { it.isNotBlank() } ?: error("RSI 回购物品名称缺失")
                val dds = Regex("(?is)<dd[^>]*>(.*?)</dd>").findAll(row)
                    .map { Html.fromHtml(it.groupValues[1], Html.FROM_HTML_MODE_LEGACY).toString().trim() }
                    .toList()
                val image = Regex("(?is)<img[^>]+src=[\"']([^\"']+)").find(row)?.groupValues?.getOrNull(1)?.let(::rsiAssetUrl)
                val button = Regex("(?is)<[^>]+class=[\"'][^\"']*holosmallbtn[^\"']*[\"'][^>]*>").find(row)?.value.orEmpty()
                val href = Regex("(?is)href=[\"']([^\"']+)").find(button)?.groupValues?.getOrNull(1).orEmpty()
                val id = href.substringAfterLast('/').toLongOrNull()
                    ?: attribute(button, "data-pledgeid").toLongOrNull()
                    ?: 0L
                val isUpgrade = title.contains("upgrade", true) || title.contains("升级")
                BuybackItem(
                    id = id,
                    title = title,
                    price = "—",
                    date = dds.firstOrNull()?.let(::cleanBuybackDate) ?: "—",
                    imageRes = fallbackImage,
                    originalName = title,
                    isUpgrade = isUpgrade || row.contains("data-fromshipid", true),
                    imageUrl = image,
                    contains = dds.drop(1),
                    fromShipId = attribute(button, "data-fromshipid").toLongOrNull() ?: 0,
                    toShipId = attribute(button, "data-toshipid").toLongOrNull() ?: 0,
                    toSkuId = attribute(button, "data-toskuid").toLongOrNull() ?: 0,
                )
            }
        }
        val stacked = stackBuyback(parsed)
        check(auth.currentAccountSnapshotKey() == accountKey) { "账户已变更，请重新刷新" }
        snapshots.put(accountKey, stacked)
        writeSnapshot(snapshots.file(accountKey), stacked)
        stacked
    }

    private fun attribute(html: String, name: String): String =
        Regex("(?is)\\b${Regex.escape(name)}=[\"']([^\"']*)").find(html)?.groupValues?.getOrNull(1).orEmpty()

    private fun stackBuyback(items: List<BuybackItem>): List<BuybackItem> = items
        .groupBy { item ->
            if (item.isUpgrade) "Upgrade:${item.fromShipId}:${item.toShipId}:${item.toSkuId}"
            else "Item:${item.originalName}:${item.contains.joinToString("|")}"
        }
        .values
        .map { matches ->
            val first = matches.first()
            first.copy(
                quantity = matches.size,
                idList = matches.map { it.id }.filter { it > 0 },
            )
        }

    private fun translateBuybackTitle(title: String): String = when {
        title.startsWith("Subscribers Store - ", true) -> title.removePrefix("Subscribers Store - ")
        else -> title
    }

    private fun cleanBuybackDate(value: String): String = runCatching {
        val parsed = java.time.LocalDate.parse(value, java.time.format.DateTimeFormatter.ofPattern("MMMM d, yyyy", Locale.US))
        parsed.format(java.time.format.DateTimeFormatter.ofPattern("yyyy年MM月dd日", Locale.CHINA))
    }.getOrDefault(value)

    private fun readSnapshot(file: File): List<BuybackItem>? = runCatching {
        if (!file.isFile) return@runCatching null
        val rows = JSONArray(file.readText())
        buildList<BuybackItem> {
            for (index in 0 until rows.length()) rows.optJSONObject(index)?.let { row ->
                add(
                    BuybackItem(
                        id = row.optLong("id"),
                        title = row.optString("title"),
                        price = row.optString("price", "—"),
                        date = row.optString("date", "—"),
                        imageRes = fallbackImage,
                        originalName = row.optString("originalName", "—"),
                        isUpgrade = row.optBoolean("isUpgrade"),
                        imageUrl = row.optString("imageUrl").takeIf { it.isNotBlank() },
                        contains = row.optJSONArray("contains")?.let { values ->
                            buildList { for (i in 0 until values.length()) add(values.optString(i)) }
                        }.orEmpty(),
                        quantity = row.optInt("quantity", 1).coerceAtLeast(1),
                        idList = row.optJSONArray("idList")?.let { values ->
                            buildList { for (i in 0 until values.length()) values.optLong(i).takeIf { it > 0 }?.let(::add) }
                        }.orEmpty(),
                        fromShipId = row.optLong("fromShipId"),
                        toShipId = row.optLong("toShipId"),
                        toSkuId = row.optLong("toSkuId"),
                    ),
                )
            }
        }
    }.onFailure { Log.w("RefugeBuybackAudit", "snapshot read failed") }.getOrNull()

    private fun writeSnapshot(file: File, items: List<BuybackItem>) {
        runCatching {
            val rows = JSONArray()
            items.forEach { item ->
                rows.put(
                    JSONObject()
                        .put("id", item.id)
                        .put("title", item.title)
                        .put("price", item.price)
                        .put("date", item.date)
                        .put("originalName", item.originalName)
                        .put("isUpgrade", item.isUpgrade)
                        .put("imageUrl", item.imageUrl ?: "")
                        .put("contains", JSONArray(item.contains))
                        .put("quantity", item.quantity)
                        .put("idList", JSONArray(item.idList))
                        .put("fromShipId", item.fromShipId)
                        .put("toShipId", item.toShipId)
                        .put("toSkuId", item.toSkuId),
                )
            }
            file.writeText(rows.toString())
        }.onFailure { Log.w("RefugeBuybackAudit", "snapshot write failed") }
    }

    private companion object {
        val buybackRowRegex = Regex("(?is)<article[^>]+class=[\"'][^\"']*\\bpledge\\b[^\"']*[\"'][^>]*>(.*?)</article>")
    }
}

/** Never replace a populated timeline with a failed or truncated page. */
internal fun validatedPledgeLogPage(response: JSONObject, page: Int, previousCount: Int?): Pair<Int, String> {
    val data = response.optJSONObject("data")
    check(data != null && (!response.has("success") || response.opt("success")?.toString() in setOf("1", "true"))) {
        "暂时无法更新机库日志"
    }
    val pages = data.optInt("pagecount", -1)
    val rendered = data.opt("rendered") as? String
    check(pages in 0..200 && (previousCount == null || pages == previousCount) &&
        page in 1..maxOf(pages, 1) && rendered != null && (pages == 0 || rendered.isNotBlank())) {
        "暂时无法更新机库日志"
    }
    return pages to rendered
}

/** Persistent cache-first port of the original `api/account/pledgeLog` flow. */
class RsiLiveHangarLogRepository(
    context: Context,
    private val auth: RsiAuthDataSource,
    private val translation: TranslationRepository? = null,
    private val fallback: HangarLogRepository? = null,
) : HangarLogRepository {
    private val preloadScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val snapshots = AccountSnapshotCache(
        context.filesDir,
        "hangar_logs",
        ::readSnapshot,
    )
    private val refresh = RepositoryRefresh<List<HangarLogEntry>>(minimumIntervalMillis = 1_000L)

    init {
        auth.currentAccountSnapshotKey()?.let { snapshots.preload(it, preloadScope) }
    }

    override fun cachedEntries(): List<HangarLogEntry> = auth.currentAccountSnapshotKey()
        ?.let(snapshots::peek)
        ?.takeIf { it.isNotEmpty() }
        ?: fallback?.cachedEntries().orEmpty()

    override suspend fun awaitCachedEntries(): List<HangarLogEntry> {
        val accountKey = auth.currentAccountSnapshotKey() ?: return emptyList()
        return snapshots.await(accountKey)
            ?.takeIf { auth.currentAccountSnapshotKey() == accountKey && it.isNotEmpty() }
            ?: fallback?.awaitCachedEntries().orEmpty()
    }

    override suspend fun entries(): List<HangarLogEntry> =
        if (auth.currentAccountSnapshotKey() == null) emptyList() else read(force = false)

    override suspend fun refreshEntries(): List<HangarLogEntry> = read(force = true)

    private suspend fun read(force: Boolean): List<HangarLogEntry> {
        val account = auth.currentAccountSnapshotKey() ?: error("请先登录 RSI")
        val result = refresh.await(account, force) { loadLogs(account) }
        check(auth.currentAccountSnapshotKey() == account) { "账户已变更，请重新刷新" }
        return result
    }

    private suspend fun loadLogs(accountKey: String): List<HangarLogEntry> = withContext(Dispatchers.IO) {
        val result = mutableListOf<HangarLogEntry>()
        var page = 1
        var pageCount = 1
        while (page <= pageCount && page <= 200) {
            val response = auth.accountPost("api/account/pledgeLog", JSONObject().put("page", page))
            val (pages, rendered) = validatedPledgeLogPage(response, page, pageCount.takeIf { page > 1 })
            pageCount = pages
            val parsed = parseRenderedLog(rendered)
            check(parsed.isNotEmpty() || (pageCount == 0 && Jsoup.parse(rendered).text().isBlank())) { "暂时无法更新机库日志" }
            result += parsed
            page++
        }
        check(auth.currentAccountSnapshotKey() == accountKey) { "账户已变更，请重新刷新" }
        snapshots.put(accountKey, result)
        writeSnapshot(snapshots.file(accountKey), result)
        result
    }

    private fun parseRenderedLog(rendered: String): List<HangarLogEntry> {
        if (rendered.isBlank()) return emptyList()
        val entryStart = Regex("(?is)<[^>]+class=[\"'][^\"']*pledge-log-entry[^\"']*[\"'][^>]*>")
        val starts = entryStart.findAll(rendered).toList()
        val strict = starts.mapIndexedNotNull { index, match ->
            val end = starts.getOrNull(index + 1)?.range?.first ?: rendered.length
            val block = rendered.substring(match.range.first, end)
            val text = Regex("(?is)<p[^>]*>(.*?)</p>").find(block)?.groupValues?.getOrNull(1)
                ?.let { Html.fromHtml(it, Html.FROM_HTML_MODE_LEGACY).toString() }
                ?.replace(Regex("\\s+"), " ")?.trim()
            val name = Regex("(?is)<span[^>]*>(.*?)</span>").find(block)?.groupValues?.getOrNull(1)
                ?.let { Html.fromHtml(it, Html.FROM_HTML_MODE_LEGACY).toString() }
                ?.replace(Regex("\\s+"), " ")?.trim().orEmpty()
            parseLogEntry(text.orEmpty(), name, index)
        }
        if (strict.isNotEmpty()) return strict
        val wrappers = Regex("(?is)<(?:li|article|div)[^>]*>(.*?)</(?:li|article|div)>")
            .findAll(rendered)
            .map { match ->
                Html.fromHtml(match.groupValues[1], Html.FROM_HTML_MODE_LEGACY)
                    .toString().replace(Regex("\\s+"), " ").trim()
            }
            .filter { it.contains("#") && it.contains("-") }
            .distinct()
            .toList()
        return wrappers.mapIndexedNotNull { index, text -> parseLegacyLog(text, index) }
    }

    private fun parseLogEntry(text: String, name: String, index: Int): HangarLogEntry? {
        if (text.isBlank()) return null
        val messageParts = text.split(" - ")
        val timeText = messageParts.firstOrNull().orEmpty().trim()
        val message = messageParts.drop(1).joinToString(" - ").trim()
        val content = message.removePrefix(name).trim()
        val patterns = listOf(
            "CREATED" to Regex("^#(\\d+?) - Created by ([\\w\\d-]+?) - order #([A-Z0-9]+?), value: \\$([0-9.]+?) USD$", RegexOption.IGNORE_CASE),
            "RECLAIMED" to Regex("^#(\\d+?) - Reclaimed by ([\\w\\d-]+?) for \\$([0-9.]+?) USD$", RegexOption.IGNORE_CASE),
            "CONSUMED" to Regex("^#(\\d+?) - Consumed by ([\\w\\d-]+?) on pledge #(\\d+?), value: \\$([0-9.]+?) USD$", RegexOption.IGNORE_CASE),
            "APPLIED_UPGRADE" to Regex("^#(\\d+?) - Upgrade applied: #(\\d+?) ([^,]+?), new value: \\$([0-9.]+?) USD$", RegexOption.IGNORE_CASE),
            "BUYBACK" to Regex("^#(\\d+?) - Buy-back by ([\\w\\d-]+?) - order #([\\w\\d]+?)$", RegexOption.IGNORE_CASE),
            "GIFT" to Regex("^#(\\d+?) - Gifted to ([^,]+?), value: \\$([0-9.]+?) USD$", RegexOption.IGNORE_CASE),
            "GIFT_CLAIMED" to Regex("^#(\\d+) - Claimed as a gift by ([\\w\\d-]+?), value: \\$([0-9.]+?) USD$", RegexOption.IGNORE_CASE),
            "GIFT_CANCELLED" to Regex("^#(\\d+?) - Gift cancelled by ([\\d\\w-]+?), value: \\$([0-9.]+?) USD$", RegexOption.IGNORE_CASE),
            "NAME_CHANGE" to Regex("^#(\\d+) - Name Reservation: \\((.+)\\) on item (.+)$", RegexOption.IGNORE_CASE),
            "NAME_CHANGE_RECLAIMED" to Regex("^#(\\d+) - Name Release: \\(([^)]+)\\) on item (\\S+) Reclaimed$", RegexOption.IGNORE_CASE),
            "GIVEAWAY" to Regex("^#(\\d+?) - (.*?)$", RegexOption.IGNORE_CASE),
        )
        var type = "UNKNOWN"
        var target: String? = null
        var source: String? = null
        var operator: String? = null
        var order: String? = null
        var reason: String? = null
        var priceCents: Int? = null
        patterns.firstNotNullOfOrNull { (candidateType, regex) -> regex.matchEntire(content)?.let { candidateType to it } }
            ?.let { (candidateType, match) ->
                type = candidateType
                target = match.groupValues.getOrNull(1)
                when (candidateType) {
                    "CREATED" -> { operator = match.groupValues[2]; order = match.groupValues[3]; priceCents = cents(match.groupValues[4]) }
                    "RECLAIMED" -> { operator = match.groupValues[2]; priceCents = cents(match.groupValues[3]) }
                    "CONSUMED" -> { operator = match.groupValues[2]; source = match.groupValues[3]; priceCents = cents(match.groupValues[4]) }
                    "APPLIED_UPGRADE" -> { source = match.groupValues[2]; reason = match.groupValues[3]; priceCents = cents(match.groupValues[4]) }
                    "BUYBACK" -> { operator = match.groupValues[2]; order = match.groupValues[3] }
                    "GIFT", "GIFT_CLAIMED", "GIFT_CANCELLED" -> { operator = match.groupValues[2]; priceCents = cents(match.groupValues[3]) }
                    "NAME_CHANGE", "NAME_CHANGE_RECLAIMED" -> { source = match.groupValues[2]; reason = match.groupValues[3] }
                    "GIVEAWAY" -> reason = match.groupValues[2]
                }
            }
        val timeMillis = runCatching {
            java.text.SimpleDateFormat("MMM d yyyy, h:mm a", java.util.Locale.US)
                .parse(timeText.replace(" am", " AM", true).replace(" pm", " PM", true))?.time ?: 0L
        }.getOrDefault(0L)
        return HangarLogEntry(
            id = "$type#$target#$timeMillis#$content#$index",
            timeMillis = timeMillis,
            type = type,
            name = name.ifBlank { content.substringBefore("(#").ifBlank { "机库项目" } },
            priceCents = priceCents,
            source = source,
            target = target,
            operator = operator ?: "CIG",
            reason = reason,
            order = order,
            rawContent = content,
        )
    }

    private fun cents(value: String): Int? = value.toBigDecimalOrNull()?.movePointRight(2)?.toInt()

    private fun parseLegacyLog(text: String, index: Int): HangarLogEntry {
        val message = text.split(" - ").drop(1).joinToString(" - ").trim()
        val name = Regex("^(.*?)\\s+#\\d+\\s+-\\s+", RegexOption.IGNORE_CASE)
            .find(message)?.groupValues?.getOrNull(1)?.trim().orEmpty()
        return parseLogEntry(text, name, index)
            ?: HangarLogEntry(id = "legacy-$index", name = name.ifBlank { text }, rawContent = text)
    }

    private fun readSnapshot(file: File): List<HangarLogEntry>? = runCatching {
        if (!file.isFile) return@runCatching emptyList()
        val rows = JSONArray(file.readText())
        buildList {
            for (index in 0 until rows.length()) {
                val row = rows.optJSONObject(index)
                if (row == null) {
                    rows.optString(index).takeIf { it.isNotBlank() }?.let { add(parseLegacyLog(it, index)) }
                } else add(HangarLogEntry(
                    id = row.optString("id"), timeMillis = row.optLong("timeMillis"), type = row.optString("type", "UNKNOWN"),
                    name = row.optString("name"), priceCents = row.optInt("priceCents").takeIf { row.has("priceCents") },
                    source = row.optString("source").takeIf { it.isNotBlank() }, target = row.optString("target").takeIf { it.isNotBlank() },
                    operator = row.optString("operator", "CIG"), reason = row.optString("reason").takeIf { it.isNotBlank() },
                    order = row.optString("order").takeIf { it.isNotBlank() }, rawContent = row.optString("rawContent"),
                ))
            }
        }
    }.onFailure { Log.w("RefugeHangarLogAudit", "snapshot read failed") }.getOrDefault(emptyList())

    private fun writeSnapshot(file: File, entries: List<HangarLogEntry>) {
        val rows = JSONArray()
        entries.forEach { entry -> rows.put(JSONObject()
            .put("id", entry.id).put("timeMillis", entry.timeMillis).put("type", entry.type).put("name", entry.name)
            .put("priceCents", entry.priceCents).put("source", entry.source).put("target", entry.target)
            .put("operator", entry.operator).put("reason", entry.reason).put("order", entry.order).put("rawContent", entry.rawContent)) }
        runCatching { file.writeText(rows.toString()) }
            .onFailure { Log.w("RefugeHangarLogAudit", "snapshot write failed") }
    }
}

/**
 * Public Star Citizen Wiki adapter matching the eight datasets used by the
 * original Flutter database. A successful snapshot remains visible while a
 * later refresh is in flight; production never falls back to fabricated rows.
 */
class WikiTerminalRepository(
    context: Context,
    private val translation: TranslationRepository,
    private val fallback: TerminalRepository? = null,
) : TerminalRepository {
    private val client = OkHttpClient.Builder().recordNetwork().build()
    @Volatile private var lastSuccessful: List<TerminalItem> = emptyList()
    private val snapshotFile = File(context.filesDir, "terminal_items.json")
    private val supplements by lazy {
        context.assets.open("armory/extra.json").bufferedReader().use { supplementalWeapons(it.readText()) }
    }

    private val wikiDetailDirectory = File(context.filesDir, "wiki-details").apply { mkdirs() }
    private val refresh = RepositoryRefresh<List<TerminalItem>>(minimumIntervalMillis = 1_000L)

    private data class Dataset(
        val category: TerminalCategory,
        val endpoint: String,
        val type: String? = null,
    )

    private val datasets = listOf(
        Dataset(TerminalCategory.VEHICLES, "vehicles"),
        Dataset(TerminalCategory.SHIP_COMPONENTS, "vehicle-weapons"),
        Dataset(TerminalCategory.PERSONAL, "weapons"),
        Dataset(TerminalCategory.ATTACHMENTS, "weapon-attachments"),
        Dataset(TerminalCategory.SHIELDS, "vehicle-items", "Shield"),
        Dataset(TerminalCategory.COOLERS, "vehicle-items", "Cooler"),
        Dataset(TerminalCategory.POWER_PLANTS, "vehicle-items", "PowerPlant"),
        Dataset(TerminalCategory.QUANTUM_DRIVES, "vehicle-items", "QuantumDrive"),
    )

    private val sections = Mutex()
    private val loaded = mutableSetOf<TerminalCategory>()
    private val updates = RepositoryRefresh<Unit>()
    private val assets = context.applicationContext.assets
    private val datasetsByCategory = datasets.associateBy { it.category }
    private val packagedBuild by lazy {
        assets.open("data/reference_build.txt").bufferedReader().use { buildNumber(it.readText().trim()) }
    }

    private fun sectionFile(category:TerminalCategory) =
        File(snapshotFile.parentFile,"terminal-" + category.name.lowercase(Locale.ROOT) + ".json")

    // Only materialize the categories the caller will display. The previous
    // combined snapshot remains a read-only migration source.
    private suspend fun local(requested:Set<TerminalCategory>) = withContext(Dispatchers.IO) {
        sections.withLock {
            val pending = (requested - loaded).toMutableSet()
            if (pending.isNotEmpty()) {
                val read = mutableListOf<TerminalItem>()
                val legacyStamp = snapshotFile.lastModified()
                for (category in pending.toList()) {
                    val file = sectionFile(category)
                    if (!file.isFile || file.lastModified() < legacyStamp) continue
                    val found = readTerminalSnapshot(file, setOf(category))
                    if (found.isNotEmpty()) {
                        read.addAll(found)
                        pending.remove(category)
                    }
                }
                if (pending.isNotEmpty() && snapshotFile.isFile) {
                    val old = readTerminalSnapshot(snapshotFile,pending)
                    read.addAll(old)
                    pending.removeAll(old.map { it.category }.toSet())
                }
                if (pending.isNotEmpty()) {
                    val keys = pending.associateBy { category -> datasetsByCategory.getValue(category).let { it.type ?: it.endpoint } }
                    read.addAll(assets.open("data/wiki_directory.json").readWikiGroups(keys) { row, category ->
                        terminalItem(row,category)
                    })
                }
                val found = read.mapTo(mutableSetOf()) { it.category }
                val incoming = if (TerminalCategory.PERSONAL in found) read.withInventoryNames(supplements) else read
                lastSuccessful = lastSuccessful.filterNot { it.category in found } + incoming
                loaded.addAll(found)
            }
            lastSuccessful
        }
    }

    override fun cachedItems(): List<TerminalItem> = lastSuccessful.ifEmpty { fallback?.cachedItems().orEmpty() }

    override suspend fun awaitCachedItems(): List<TerminalItem> =
        local(datasetsByCategory.keys).ifEmpty { fallback?.awaitCachedItems().orEmpty() }

    internal suspend fun awaitCategory(category:TerminalCategory): List<TerminalItem> =
        local(setOf(category)).filter { it.category == category }

    internal suspend fun refreshCategory(category:TerminalCategory, automatic:Boolean = false): List<TerminalItem> =
        withContext(Dispatchers.IO) {
            val dataset = datasetsByCategory.getValue(category)
            val initial = awaitCategory(category)
            val file = sectionFile(category)
            if (automatic && initial.isNotEmpty() && wasCheckedThisHour(category)) return@withContext initial
            updates.await(category.name) {
                val remote = fetchDataset(dataset).groupBy { it.id.lowercase() }.values.map { versions ->
                    versions.reduce { current,next ->
                        if (buildNumber(next.sourceVersion)>buildNumber(current.sourceVersion)) next
                        else current.combineReference(next)
                    }
                }
                check(remote.isNotEmpty()) { "Wiki 数据为空" }
                val selected = if (category==TerminalCategory.PERSONAL) remote.withInventoryNames(supplements) else remote
                sections.withLock {
                    writeTerminalSnapshot(remote,file)
                    lastSuccessful = lastSuccessful.filterNot { it.category==category } + selected
                    loaded.add(category)
                    checkedAt[category] = System.currentTimeMillis()
                }
            }
            lastSuccessful.filter { it.category == category }
        }

    private val checkedAt = java.util.concurrent.ConcurrentHashMap<TerminalCategory,Long>()
    private fun wasCheckedThisHour(category:TerminalCategory):Boolean {
        val stamp = checkedAt[category] ?: return false
        val now = java.util.Calendar.getInstance()
        val delay = now.timeInMillis - stamp
        return delay >= 0 && delay < (now.get(java.util.Calendar.MINUTE) * 60L + now.get(java.util.Calendar.SECOND)) * 1000L + now.get(java.util.Calendar.MILLISECOND)
    }

    private val storePaintCopies = RepositoryRefresh<PaintDescription?>(3_600_000)

    internal suspend fun paintForStore(identity: PaintIdentity): PaintDescription? = try {
        val name = identity.wikiPaintName()
        storePaintCopies.await(name) {
            val url = okhttp3.HttpUrl.Builder().scheme("https").host("api.star-citizen.wiki")
                .addPathSegments("api/v2/items").addQueryParameter("filter[name]", name).build()
            client.newCall(Request.Builder().url(url).header("Accept", "application/json").build()).execute().use { response ->
                if (!response.isSuccessful) null else identity.matchWikiPaint(JSONObject(response.body?.string().orEmpty()))
            }
        }
    } catch (_: java.io.IOException) { null } catch (_: org.json.JSONException) { null }

    private val storeVehicleCopies = RepositoryRefresh<TerminalItem?>(3_600_000)

    /** One public vehicle endpoint, never a full terminal refresh when opening a SKU. */
    internal suspend fun vehicleForStore(model: String, chinese: Boolean): TerminalItem? {
        val matches = awaitCachedItems().filter {
            it.category == TerminalCategory.VEHICLES && shipAlias(it.name) == model
        }.distinctBy { it.id }
        if (matches.size > 1) return null
        val cached = matches.singleOrNull()
        if (cached != null && if (chinese) cached.description.any { it in '㐀'..'鿿' }
            else !cached.englishDescription.isNullOrBlank()) return cached
        return try {
            storeVehicleCopies.await(model) {
                val url = okhttp3.HttpUrl.Builder().scheme("https").host("api.star-citizen.wiki")
                    .addPathSegments("api/v2/vehicles").addPathSegment(cached?.id ?: model).build()
                val request = Request.Builder().url(url).header("Accept", "application/json").build()
                client.newCall(request).execute().use { response ->
                    if (!response.isSuccessful) return@use null
                    val entry = JSONObject(response.body?.string().orEmpty()).optJSONObject("data") ?: return@use null
                    terminalItem(entry, TerminalCategory.VEHICLES)?.takeIf {
                        shipAlias(it.name) == model && (cached == null || it.id.equals(cached.id, true))
                    }
                }
            } ?: cached
        } catch (_: java.io.IOException) { cached } catch (_: org.json.JSONException) { cached }
    }

    override fun refreshInBackground() {
        refresh.start(
            TERMINAL_REFRESH_KEY,
            force = terminalSnapshotNeedsRefresh(),
        ) { loadRemoteItems() }
    }

    override suspend fun items(): List<TerminalItem> =
        refresh.await(
            TERMINAL_REFRESH_KEY,
            force = terminalSnapshotNeedsRefresh(),
        ) { loadRemoteItems() }
            .ifEmpty { awaitCachedItems() }

    override suspend fun refreshItems(): List<TerminalItem> =
        refresh.await(TERMINAL_REFRESH_KEY, force = true) { loadRemoteItems() }

    override suspend fun detail(item: TerminalItem): TerminalItem = withContext(Dispatchers.IO) {
        val wiki = if (item.category == TerminalCategory.VEHICLES) fetchStarCitizenToolsDetails(item) else StarCitizenToolsDetails()
        val dataset = datasets.firstOrNull { it.category == item.category }
        val apiEnriched = if (dataset == null || !item.id.matches(Regex("[A-Za-z0-9-]+"))) item else runCatching {
            val request = Request.Builder()
                .url("https://api.star-citizen.wiki/api/${dataset.endpoint}/${item.id}")
                .header("Accept", "application/json")
                .header("User-Agent", "RefugeNext/1.0")
                .build()
            client.newCall(request).execute().use { response ->
                if (!response.isSuccessful) error("${dataset.endpoint} 详情请求失败：${response.code}")
                val root = JSONObject(response.body?.string().orEmpty())
                val entry = root.optJSONObject("data") ?: error("${dataset.endpoint} 详情为空")
                val remote = terminalItem(entry, item.category, fullPorts = true) ?: error("${dataset.endpoint} 详情无法解析")
                require(remote.id.equals(item.id, ignoreCase = true)) { "组件编号不匹配" }
                if (sameEquipmentBuild(item.sourceVersion,remote.sourceVersion)) remote.combineReference(item)
                else if (buildNumber(remote.sourceVersion) >= buildNumber(item.sourceVersion)) remote
                else item
            }
        }.getOrElse { item }
        val enriched = mergeWikiDetails(apiEnriched, wiki).withComponentArtwork()
        if (enriched != item) {
            sections.withLock {
                val current = lastSuccessful
                lastSuccessful = current.map {
                    if (it.id != enriched.id || it.category != enriched.category) it
                    else if (sameEquipmentBuild(it.sourceVersion,enriched.sourceVersion)) enriched.combineReference(it)
                    else if (buildNumber(enriched.sourceVersion) >= buildNumber(it.sourceVersion)) enriched else it
                }
            }
        }
        enriched
    }

    private data class StarCitizenToolsDetails(
        val description: String = "",
        val imageUrl: String? = null,
        val rows: List<Pair<String, String>> = emptyList(),
        val sourceUrl: String? = null,
    )

    private fun mergeWikiDetails(item: TerminalItem, wiki: StarCitizenToolsDetails): TerminalItem {
        if (wiki.description.isBlank() && wiki.rows.isEmpty() && wiki.imageUrl == null) return item
        val existing = item.details.associateBy { it.first }.toMutableMap()
        wiki.rows.forEach { (label, value) -> existing.putIfAbsent(label, label to value) }
        val sourceRows = wiki.sourceUrl?.let { listOf("Star Citizen Wiki" to it) }.orEmpty()
        return item.copy(
            description = item.description.ifBlank { wiki.description },
            imageUrl = item.imageUrl ?: wiki.imageUrl,
            imageUrls = (item.imageUrls + listOfNotNull(wiki.imageUrl)).distinct(),
            details = (existing.values + sourceRows).distinct(),
        )
    }

    /** Adds the community Wiki infobox and lead to every terminal item, with a per-item disk cache. */
    private fun fetchStarCitizenToolsDetails(item: TerminalItem): StarCitizenToolsDetails {
        val title = item.name.replace('_', ' ').trim()
        if (title.isBlank()) return StarCitizenToolsDetails()
        val key = title.lowercase().replace(Regex("[^a-z0-9]+"), "-").trim('-').take(120)
        if (key.isBlank()) return StarCitizenToolsDetails()
        val cache = File(wikiDetailDirectory, "$key.json")
        val modified = cache.lastModified()
        if (cache.isFile && System.currentTimeMillis() - modified < 24 * 60 * 60 * 1000L) {
            readWikiDetailsCache(cache, title)?.let { return it }
        }
        val pageUrl = "https://starcitizen.tools/${java.net.URLEncoder.encode(title.replace(' ', '_'), Charsets.UTF_8.name()).replace("+", "_")}"
        val live = runCatching {
            val request = Request.Builder().url(pageUrl)
                .header("User-Agent", "RefugeNext/1.0 (in-app reference reader)")
                .header("Accept", "text/html")
                .build()
            client.newCall(request).execute().use { response ->
                if (!response.isSuccessful) error("Wiki page ${response.code}")
                val html = response.body?.string().orEmpty()
                parseStarCitizenToolsPage(html, title).also { parsed ->
                    if (parsed.description.isNotBlank() || parsed.rows.isNotEmpty() || parsed.imageUrl != null) {
                        writeWikiDetailsCache(cache, parsed)
                    }
                }
            }
        }.onFailure { Log.w("RefugeTerminal", "Star Citizen Wiki detail failed for $title", it) }
            .getOrNull()
        if (live != null && (live.description.isNotBlank() || live.rows.isNotEmpty() || live.imageUrl != null)) return live
        val className = item.className?.replace('_', ' ')?.trim()?.takeIf { it.isNotBlank() && !it.equals(title, true) }
        if (className != null) {
            val alternate = "https://starcitizen.tools/${java.net.URLEncoder.encode(className.replace(' ', '_'), Charsets.UTF_8.name()).replace("+", "_")}"
            runCatching {
                client.newCall(Request.Builder().url(alternate).header("User-Agent", "RefugeNext/1.0 (in-app reference reader)").build()).execute().use { response ->
                    if (!response.isSuccessful) error("Wiki page ${response.code}")
                    val html = response.body?.string().orEmpty()
                    parseStarCitizenToolsPage(html, className).also { writeWikiDetailsCache(cache, it) }
                }
            }.getOrNull()?.let { return it }
        }
        sequenceOf(title, className)
            .filterNotNull()
            .distinct()
            .mapNotNull(::searchStarCitizenToolsPage)
            .firstOrNull { it.description.isNotBlank() || it.rows.isNotEmpty() || it.imageUrl != null }
            ?.let { return it.also { details -> writeWikiDetailsCache(cache, details) } }
        return readWikiDetailsCache(cache, title) ?: StarCitizenToolsDetails()
    }

    private fun searchStarCitizenToolsPage(query: String): StarCitizenToolsDetails? {
        val encoded = java.net.URLEncoder.encode(query, Charsets.UTF_8.name())
        val searchUrl = "https://starcitizen.tools/api.php?action=query&list=search&srnamespace=0&srlimit=5&srsearch=$encoded&format=json"
        val candidate = runCatching {
            val request = Request.Builder().url(searchUrl)
                .header("User-Agent", "RefugeNext/1.0 (in-app reference reader)")
                .header("Accept", "application/json")
                .build()
            client.newCall(request).execute().use { response ->
                if (!response.isSuccessful) error("Wiki search ${response.code}")
                val results = JSONObject(response.body?.string().orEmpty())
                    .optJSONObject("query")?.optJSONArray("search") ?: JSONArray()
                (0 until results.length()).mapNotNull { index ->
                    results.optJSONObject(index)?.optString("title")?.takeIf { it.isNotBlank() }
                }.maxByOrNull { wikiTitleSimilarity(query, it) }
            }
        }.getOrNull() ?: return null
        if (wikiTitleSimilarity(query, candidate) < .72) return null
        val pageUrl = "https://starcitizen.tools/${java.net.URLEncoder.encode(candidate.replace(' ', '_'), Charsets.UTF_8.name()).replace("+", "_")}"
        return runCatching {
            val request = Request.Builder().url(pageUrl)
                .header("User-Agent", "RefugeNext/1.0 (in-app reference reader)")
                .header("Accept", "text/html")
                .build()
            client.newCall(request).execute().use { response ->
                if (!response.isSuccessful) error("Wiki search result ${response.code}")
                parseStarCitizenToolsPage(response.body?.string().orEmpty(), candidate)
            }
        }.onFailure { Log.w("RefugeTerminal", "Star Citizen Wiki search page failed for $query", it) }
            .getOrNull()
    }

    private fun readWikiDetailsCache(file: File, title: String): StarCitizenToolsDetails? = runCatching {
        val raw = file.readText()
        if (!raw.trimStart().startsWith("{")) {
            parseStarCitizenToolsPage(raw, title).also { parsed ->
                if (parsed.description.isNotBlank() || parsed.rows.isNotEmpty() || parsed.imageUrl != null) {
                    writeWikiDetailsCache(file, parsed)
                }
            }
        } else {
            val json = JSONObject(raw)
            val rows = json.optJSONArray("rows") ?: JSONArray()
            val parsedRows = buildList {
                for (index in 0 until rows.length()) {
                    val row = rows.optJSONObject(index) ?: continue
                    val label = row.optString("label").trim()
                    val value = row.optString("value").trim()
                    if (label.isNotBlank() && value.isNotBlank()) add(label to value)
                }
            }
            StarCitizenToolsDetails(
                description = json.optString("description"),
                imageUrl = json.optString("imageUrl").takeIf { it.isNotBlank() },
                rows = parsedRows,
                sourceUrl = json.optString("sourceUrl").takeIf { it.isNotBlank() },
            )
        }
    }.getOrNull()

    private fun writeWikiDetailsCache(file: File, details: StarCitizenToolsDetails) {
        val rows = JSONArray().apply {
            details.rows.forEach { (label, value) ->
                put(JSONObject().put("label", label).put("value", value))
            }
        }
        val json = JSONObject()
            .put("description", details.description)
            .put("imageUrl", details.imageUrl)
            .put("sourceUrl", details.sourceUrl)
            .put("rows", rows)
        file.writeText(json.toString())
    }

    private fun parseStarCitizenToolsPage(html: String, title: String): StarCitizenToolsDetails {
        if (html.isBlank()) return StarCitizenToolsDetails()
        val document = Jsoup.parse(html, "https://starcitizen.tools/")
        val content = document.selectFirst(".mw-parser-output") ?: document
        val description = content.select("p").asSequence()
            .map { it.text().trim() }
            .firstOrNull { it.length >= 50 && !it.startsWith("This article") && !it.startsWith("Redirect") }
            .orEmpty()
        val rows = linkedMapOf<String, String>()
        content.select(".t-infobox-item").forEach { node ->
            val label = node.selectFirst(".t-infobox-item-label")?.text()?.trim().orEmpty()
            val valueNode = node.selectFirst(".t-infobox-item-content") ?: return@forEach
            val value = valueNode.text().replace(Regex("\\s+"), " ").trim()
            if (label.isNotBlank() && value.isNotBlank() && !value.equals("unknown", true)) {
                rows.putIfAbsent(wikiLabel(label), value)
            }
        }
        val image = content.select(".t-infobox img[src], .mw-parser-output .thumb img[src], .mw-parser-output figure img[src]")
            .asSequence().mapNotNull { element -> normalizeWikiUrl(element.absUrl("src").ifBlank { element.attr("src") }) }
            .firstOrNull { it.contains("media.starcitizen.tools") }
        val canonicalTitle = document.selectFirst("link[rel=canonical]")?.attr("href")
            ?.takeIf { it.startsWith("https://starcitizen.tools/") }
        val sourceUrl = canonicalTitle ?: "https://starcitizen.tools/${java.net.URLEncoder.encode(title.replace(' ', '_'), Charsets.UTF_8.name()).replace("+", "_")}"
        return StarCitizenToolsDetails(description, image, rows.toList(), sourceUrl)
    }

    private fun wikiLabel(label: String): String = when (label.trim().lowercase()) {
        "type" -> "类型"
        "career" -> "职能"
        "manufacturer" -> "制造商"
        "role" -> "定位"
        "size" -> "尺寸"
        "model" -> "型号"
        "crew" -> "乘员"
        "cargo" -> "货舱"
        "inventory" -> "储物"
        "external cargo" -> "外部货物"
        "max container" -> "最大货箱"
        "stations" -> "工作站"
        "beds" -> "床位"
        "standalone" -> "标准售价"
        "warbond" -> "Warbond 售价"
        "availability" -> "可购买时间"
        "claim time" -> "索赔时间"
        "expedite time" -> "加急时间"
        "expedite fee" -> "加急费用"
        "buy" -> "可购买"
        "rent" -> "可租赁"
        "released" -> "发布年份"
        "announced" -> "公布日期"
        "concept sale" -> "概念销售"
        "flight ready in" -> "可飞行版本"
        "uuid" -> "UUID"
        "class name" -> "内部名称"
        "version" -> "游戏版本"
        "official sites" -> "官方链接"
        "community sites" -> "社区工具"
        "mass" -> "质量"
        "length" -> "长度"
        "width" -> "宽度"
        "height" -> "高度"
        else -> label.trim()
    }

    private fun normalizeWikiUrl(raw: String): String? = runCatching {
        val uri = java.net.URI(raw)
        when {
            uri.scheme == "https" -> uri.toASCIIString()
            raw.startsWith("//") -> "https:$raw"
            raw.startsWith("/") -> "https://starcitizen.tools$raw"
            else -> null
        }
    }.getOrNull()?.takeIf { it.startsWith("https://") }

    /** The repository owns this job, so leaving the Terminal composition cannot
     * cancel parsing before the complete snapshot is written. */
    private suspend fun loadRemoteItems(): List<TerminalItem> = withContext(Dispatchers.IO) {
        // A complete refresh is reserved for callers requesting the entire
        // directory. Each validated category commits independently.
        for (dataset in datasets) refreshCategory(dataset.category)
        awaitCachedItems()
    }

    private fun terminalSnapshotNeedsRefresh(): Boolean =
        datasets.any {
            val modified = sectionFile(it.category).lastModified()
            System.currentTimeMillis() - modified !in 0 until TERMINAL_DAILY_REFRESH_MILLIS
        }

    private fun fetchDataset(dataset: Dataset): List<TerminalItem> {
        val result = mutableListOf<TerminalItem>()
        var page = 1
        var lastPage = 1
        do {
            val filter = dataset.type?.let { "&filter%5Btype%5D=$it" }.orEmpty()
            val url = "https://api.star-citizen.wiki/api/${dataset.endpoint}?page%5Bnumber%5D=$page&page%5Bsize%5D=40$filter"
            val request = Request.Builder().url(url)
                .header("Accept", "application/json")
                .header("User-Agent", "RefugeNext/1.0")
                .build()
            client.newCall(request).execute().use { response ->
                if (!response.isSuccessful) error("${dataset.endpoint} 请求失败：${response.code}")
                val root = JSONObject(response.body?.string().orEmpty())
                val data = root.optJSONArray("data") ?: error("${dataset.endpoint} 数据为空")
                val meta = root.optJSONObject("meta")
                lastPage = meta?.optInt("last_page", meta.optInt("lastPage", page)) ?: page
                for (index in 0 until data.length()) {
                    data.optJSONObject(index)?.let { entry ->
                        terminalItem(entry, dataset.category)?.let(result::add)
                    }
                }
                check(lastPage in page..100 && data.length()>0) { "Wiki 分页不完整" }
            }
            page++
        } while (page <= lastPage)
        Log.i("RefugeTerminalAudit", "category=${dataset.category.name} pages=${page - 1} parsed=${result.size}")
        return result
    }

    private fun readTerminalSnapshot(file:File, categories:Set<TerminalCategory>): List<TerminalItem> = runCatching {
        if (!file.isFile) return@runCatching emptyList()
        val snapshot = file.inputStream().readWikiRows(categories) { row,category ->
            TerminalItem(
                id = row.optString("id"),
                name = row.optString("name"),
                className = row.optString("className").takeIf { it.isNotBlank() },
                manufacturer = row.optString("manufacturer", "—"),
                category = category,
                tags = row.optJSONArray("tags")?.let { values ->
                    buildList { for (i in 0 until values.length()) add(values.optString(i)) }
                }.orEmpty(),
                value = row.optString("value", "—"),
                usd = row.optString("usd", "—"),
                description = row.optString("description"),
                englishDescription = row.opt("englishDescription") as? String,
                imageUrl = normalizeImageUrl(row.optString("imageUrl")),
                details = row.optJSONArray("details")?.let { values ->
                    buildList {
                        for (i in 0 until values.length()) {
                            values.optJSONObject(i)?.let { add(it.optString("label") to it.optString("value")) }
                        }
                    }
                }.orEmpty(),
            ).let { item ->
                row.optJSONObject("loadoutData")?.let {
                    TerminalWikiParser.enrich(item, it.terminalMap(), fullPorts = true)
                } ?: item
            }.normalizedHullSize().withComponentArtwork()
        }
        // An update may bring a newer, complete category than the last online
        // cache. Never overlay part of an older category on the newer build.
        val stale = snapshot.filter { buildNumber(it.sourceVersion) in 1L until packagedBuild }
            .mapTo(hashSetOf()) { it.category }
        snapshot.filterNot { it.category in stale }
    }.onFailure { Log.w("RefugeTerminal", "terminal snapshot read failed", it) }.getOrDefault(emptyList())

    private fun writeTerminalSnapshot(items: List<TerminalItem>, file:File) {
        val rows = JSONArray()
        items.forEach { item ->
            rows.put(
                JSONObject()
                    .put("id", item.id)
                    .put("name", item.name)
                    .put("className", item.className ?: "")
                    .put("manufacturer", item.manufacturer)
                    .put("category", item.category.name)
                    .put("tags", JSONArray(item.tags))
                    .put("value", item.value)
                    .put("usd", item.usd)
                    .put("description", item.description)
                    .put("englishDescription", item.englishDescription)
                    .put("imageUrl", item.imageUrl ?: "")
                    .put("loadoutData", JSONObject(TerminalWikiParser.snapshot(item)))
                    .put("details", JSONArray().apply {
                        item.details.forEach { (label, value) -> put(JSONObject().put("label", label).put("value", value)) }
                    }),
            )
        }
        file.replaceReferenceSnapshot(rows.toString())
    }

    private companion object {
        const val TERMINAL_REFRESH_KEY = "terminal"
        const val TERMINAL_DAILY_REFRESH_MILLIS = 24L * 60L * 60L * 1_000L
    }
}

/** Matches the legacy terminal: show the highest listed UEX purchase price. */
internal fun selectTerminalPurchasePrice(prices: List<Double>): Double? = prices.maxOrNull()

internal fun wikiTitleSimilarity(left: String, right: String): Double {
    fun tokens(value: String) = value.lowercase(Locale.ROOT)
        .replace(Regex("[^\\p{L}\\p{N}]+"), " ")
        .trim().split(Regex("\\s+")).filter { it.isNotBlank() }.toSet()
    val a = tokens(left)
    val b = tokens(right)
    if (a.isEmpty() || b.isEmpty()) return 0.0
    return a.intersect(b).size.toDouble() / a.union(b).size
}

/** Public RSI GraphQL catalog adapter; cache is retained when the storefront changes schema. */
class RsiLiveStoreRepository(
    context: Context,
    private val auth: RsiAuthDataSource,
    private val fallback: StoreRepository,
    private val translation: TranslationRepository,
    private val clock: Clock = Clock.systemUTC(),
    private val onPublicCatalog: (String) -> Unit = {},
) : StoreRepository {
    private val files = context.filesDir
    private val snapshots = AccountSnapshotCache(files, "store_products_usd_v3", ::readStoreSnapshot)
    private data class Directory(val audience: String, val products: List<StoreProduct>)
    private companion object {
        // A rebuilt Flutter host can join a running paged request. The coordinator
        // drops its result on completion and holds no Activity or saved products.
        val requests = RepositoryRefresh<Directory>()
        const val VERIFIED = "verified_directory"
    }
    @Volatile private var lastComplete: StoreDirectoryCheck? = null

    fun recentlyChecked() = lastComplete?.recent(login(), catalogAudience(), clock.millis()) == true
    private val access = context.getSharedPreferences("store_catalog_access", Context.MODE_PRIVATE)
    private fun login() = auth.session()?.takeIf { it.isAuthenticated }?.let {
        StoreCatalogLogin(accountSnapshotKey(it.email), it.generation)
    }
    fun catalogAudience(): String {
        val member = login() ?: return "public"
        return if (access.getBoolean(member.key, false)) "public" else member.owner
    }
    private fun owner() = catalogAudience()

    fun requirePublicCatalog(generation: Long) {
        login()?.takeIf { it.generation == generation && !access.getBoolean(it.key, false) }?.let {
            access.edit { putBoolean(it.key, true) }
            onPublicCatalog(it.owner)
        }
    }

    override fun cachedProducts(): List<StoreProduct> =
        snapshots.peek(owner()).orEmpty().ifEmpty { snapshots.peek("public").orEmpty() }.ifEmpty { fallback.cachedProducts() }

    override suspend fun awaitCachedProducts(): List<StoreProduct> {
        val key = owner()
        val products = snapshots.await(key).orEmpty().ifEmpty { snapshots.await("public").orEmpty() }.ifEmpty { fallback.awaitCachedProducts() }
        return products.takeIf { owner() == key }.orEmpty()
    }

    override suspend fun products(): List<StoreProduct> {
        val key = owner()
        val cached = snapshots.await(key)
        val modified = snapshots.file(key).lastModified()
        if (owner() == key && !cached.isNullOrEmpty() && modified > 0 &&
            !shouldForceStoreRefresh(storeSnapshotDate(java.time.Instant.ofEpochMilli(modified)), clock.instant())) return cached
        return refreshProducts()
    }

    override suspend fun refreshProducts(): List<StoreProduct> {
        val member = login()
        val scope = member?.key ?: "public"
        val directory = requests.await("${files.absolutePath}/$scope", force = true) {
            readStoreDirectory(member, ::login, { restricted ->
                if (member != null) {
                    if (restricted) requirePublicCatalog(member.generation) else access.edit { remove(member.key) }
                }
            }) { audience -> Directory(audience, loadRemoteProducts(audience, member)) }
        }
        check(login() == member && catalogAudience() == directory.audience) { "账户已变更，请刷新商店" }
        // Each host has its own memory cache, including hosts that joined this request.
        snapshots.put(directory.audience, directory.products)
        lastComplete = StoreDirectoryCheck(scope, clock.millis())
        return directory.products
    }

    private suspend fun loadRemoteProducts(key: String, member: StoreCatalogLogin?): List<StoreProduct> = withContext(Dispatchers.IO) { runCatching {
        val sources = listOf(
            StoreCategory.SHIPS to listOf("72"),
            StoreCategory.PAINTS to listOf("268"),
            StoreCategory.GEAR to listOf("289", "3", "41", "60", "67"),
            StoreCategory.PACKAGES to listOf("45", "9"),
            StoreCategory.BUNDLES to listOf("270", "46"),
            StoreCategory.SUBSCRIPTIONS to listOf("65"),
        )
        val categoryRows = coroutineScope {
            val permits = Semaphore(2)
            sources.map { (category, ids) ->
                async(Dispatchers.IO) {
                    val rows = buildList {
                        for (page in 1..51) {
                            val root = permits.withPermit { auth.storeCatalogPage(page, ids, key) }
                            root.optJSONArray("errors")?.takeIf { it.length() > 0 }?.let { error(it.toString()) }
                            val resources = root.optJSONObject("data")?.optJSONObject("store")
                                ?.optJSONObject("listing")?.optJSONArray("resources")
                                ?: error("RSI 商店目录为空：${category.label}")
                            if (resources.length() == 0) break
                            check(page <= 50) { "RSI 商店目录分页不完整" }
                            for (index in 0 until resources.length()) {
                                add(resources.getJSONObject(index))
                            }
                        }
                    }
                    Log.i("RefugeStoreAudit", "category=${category.name} raw=${rows.size} productIds=$ids")
                    category to rows
                }
            }.awaitAll()
        }
        val remote = buildList {
            categoryRows.forEach { (requestedCategory, resources) ->
                resources.forEach { item ->
                val title = item.optString("title").ifBlank { item.optString("name") }
                check(title.isNotBlank() && item.optString("id").isNotBlank()) { "RSI 商品名称或编号缺失" }
                val rawTags = item.optJSONArray("tags")
                val tags = (0 until (rawTags?.length() ?: 0)).mapNotNull { i ->
                    (rawTags?.optJSONObject(i)?.opt("name") as? String)?.trim()?.takeIf(String::isNotEmpty)
                }.distinct()
                val subtitle = (item.opt("subtitle") as? String).orEmpty()
                val category = storeCategory(item.optString("productId"), subtitle, requestedCategory)
                val stock = item.optJSONObject("stock")
                val amount = nativeStorePriceCents(item)
                val image = item.optJSONObject("media")?.optJSONObject("thumbnail")?.optString("storeSmall").orEmpty()
                    .takeIf { it.isNotBlank() }
                    ?.let(::rsiAssetUrl)
                    .orEmpty()
                add(StoreProduct(
                    id = item.getString("id"),
                    title = title,
                    category = category,
                    metadata = subtitle,
                    tags = tags,
                    isVip = item.optBoolean("isVip"),
                    // RSI GraphQL exposes monetary amounts in minor units.
                    // The Flutter CatalogProperty uses this integer directly.
                    priceCents = amount,
                    imageUrl = image,
                    heroImageUrl = (item.optJSONObject("media")?.optJSONObject("thumbnail")?.opt("slideshow") as? String)
                        ?.takeIf { it.isNotBlank() }?.let(::rsiAssetUrl),
                    description = storeSkuDescription(item),
                    stockLimited = stock?.opt("unlimited") == false,
                    available = stock?.optBoolean("available") == true,
                    isWarbond = item.optBoolean("isWarbond", false),
                    isPackage = item.optBoolean("isPackage", false),
                ))
                }
            }
        }
        .distinctBy { it.id }
        if (remote.isEmpty()) error("RSI 商店目录没有返回商品")
        check(login() == member) { "账户已变更，请刷新商店" }
        val enriched = mergeStoreArtwork(snapshots.await(key).orEmpty(), remote)
        check(login() == member) { "账户已变更，请刷新商店" }
        val snapshot = snapshots.file(key)
        if (writeStoreSnapshot(snapshot, enriched)) {
            val latest = StoreDirectoryCheck(member?.key ?: "public", snapshot.lastModified())
            access.edit { putString(VERIFIED, latest.marker) }
        }
        snapshots.put(key, enriched)
        Log.i("RefugeStoreAudit", "repository=${enriched.size}")
        enriched
    }.getOrElse { error ->
        if (error !is CancellationException)
            Log.w("RefugeStoreAudit", "refresh failed (${error.javaClass.simpleName}), keeping the saved catalog")
        throw error
    } }

    private fun readStoreSnapshot(snapshotFile: File): List<StoreProduct> = runCatching {
        if (!snapshotFile.isFile) return@runCatching emptyList()
        val modified = snapshotFile.lastModified()
        val rows = JSONArray(snapshotFile.readText())
        val products = buildList {
            for (index in 0 until rows.length()) rows.optJSONObject(index)?.let { row ->
                val category = runCatching { StoreCategory.valueOf(row.optString("category")) }.getOrNull() ?: return@let
                add(
                    StoreProduct(
                        id = row.optString("id"),
                        title = row.optString("title"),
                        category = storeCategory(null, row.optString("metadata"), category),
                        tags = row.optJSONArray("tags")?.let { values -> (0 until values.length()).mapNotNull { values.opt(it) as? String } }.orEmpty(),
                        isVip = row.optBoolean("isVip"),
                        metadata = row.optString("metadata"),
                        priceCents = row.optInt("priceCents"),
                        imageUrl = row.optString("imageUrl"),
                        heroImageUrl = row.opt("heroImageUrl") as? String,
                        description = row.optString("description"),
                        stockLimited = row.optBoolean("stockLimited"),
                        available = row.optBoolean("available"),
                        isWarbond = row.optBoolean("isWarbond"),
                        isPackage = row.optBoolean("isPackage"),
                    ),
                )
            }
        }
        val member = login()
        val checked = StoreDirectoryCheck(member?.key ?: "public", modified)
        // Don't reuse an old login, a public fallback, or a file replaced mid-read.
        if (products.isNotEmpty() && products.size == rows.length() &&
            snapshotFile == snapshots.file(member?.owner ?: "public") &&
            checked.marker == access.getString(VERIFIED, null) && modified == snapshotFile.lastModified()
        ) lastComplete = checked
        products
    }.onFailure { Log.w("RefugeStoreAudit", "store snapshot read failed", it) }.getOrDefault(emptyList())

    private fun writeStoreSnapshot(snapshotFile: File, items: List<StoreProduct>): Boolean =
        runCatching {
            val rows = JSONArray()
            items.forEach { item ->
                rows.put(
                    JSONObject()
                        .put("id", item.id)
                        .put("title", item.title)
                        .put("category", item.category.name)
                        .put("metadata", item.metadata)
                        .put("priceCents", item.priceCents)
                        .put("imageUrl", item.imageUrl)
                        .put("heroImageUrl", item.heroImageUrl)
                        .put("description", item.description)
                        .put("isWarbond", item.isWarbond)
                        .put("isVip", item.isVip)
                        .put("tags", JSONArray(item.tags))
                        .put("stockLimited", item.stockLimited)
                        .put("available", item.available)
                        .put("isPackage", item.isPackage),
                )
            }
            snapshotFile.replaceReferenceSnapshot(rows.toString())
        }.onFailure { Log.w("RefugeStoreAudit", "store snapshot write failed", it) }.isSuccess
}

private fun rsiAssetUrl(value: String): String = when {
    value.startsWith("http://", true) || value.startsWith("https://", true) -> value
    value.startsWith("//") -> "https:$value"
    value.startsWith("/") -> "https://robertsspaceindustries.com$value"
    else -> "https://media.robertsspaceindustries.com/$value"
}

/** Read-only live implementations for the original Utility routes. */
class RsiLiveUtilityRepository(
    private val auth: RsiAuthDataSource,
    private val fallback: UtilityRepository,
) : UtilityRepository {
    private val client = OkHttpClient.Builder().recordNetwork().build()

    override suspend fun groups(): List<Pair<String, List<ToolItem>>> = withContext(Dispatchers.IO) {
        // The bundled projection lazily parses JSON. Keep that fallback off the
        // Compose dispatcher when Profile is opened before a live snapshot exists.
        fallback.groups()
    }

    override suspend fun detail(toolId: String): ToolDetail = withContext(Dispatchers.IO) {
        when (toolId) {
            "crowdfunding" -> crowdfunding()
            "referrals" -> referralSummary()
            "social" -> socialSummary()
            else -> fallback.detail(toolId)
        }
    }

    override suspend fun query(toolId: String, input: String): ToolDetail = withContext(Dispatchers.IO) {
        when (toolId) {
            "player-search" -> playerSearch(input)
            else -> detail(toolId)
        }
    }

    private suspend fun crowdfunding(): ToolDetail = withContext(Dispatchers.IO) {
        val latest = getJson("https://api.star-citizen.wiki/api/stats/latest").optJSONObject("data")
            ?: error("众筹数据为空")
        val history = getJson("https://api.star-citizen.wiki/api/stats?page%5Bnumber%5D=1&page%5Bsize%5D=31")
            .optJSONArray("data")
        val newest = latest.optString("funds").toDoubleOrNull()
        val oldest = history?.optJSONObject((history.length() - 1).coerceAtLeast(0))?.optString("funds")?.toDoubleOrNull()
        ToolDetail(
            "crowdfunding",
            listOf(
                "众筹总额" to newest?.let { String.format(Locale.US, "\$%,.2f", it) }.orUnavailable(),
                "公民数" to String.format(Locale.US, "%,d", latest.optLong("fans")),
                "舰队规模" to String.format(Locale.US, "%,d", latest.optLong("fleet")),
                "近30天增量" to if (newest != null && oldest != null) String.format(Locale.US, "+\$%,.2f", newest - oldest) else "—",
                "统计时间" to latest.optString("timestamp").ifBlank { "—" },
            ),
        )
    }

    private suspend fun playerSearch(input: String): ToolDetail {
        val handle = input.trim().takeIf { it.isNotBlank() } ?: error("请输入玩家 Handle")
        val html = auth.getPage("citizens/${android.net.Uri.encode(handle)}")
        if (html.contains("venturing unknown space", true)) error("未找到该玩家")
        // Port the original player_info_parser's DOM semantics. Values from the
        // profile, service-record and organization columns must not be flattened
        // into one positional list because optional Location changes the offsets.
        val profileBlock = Regex(
            "(?is)<div[^>]+class=[\"'][^\"']*\\bprofile\\b[^\"']*\\bleft-col\\b[^\"']*[\"'][^>]*>(.*?)(?=<div[^>]+class=[\"'][^\"']*\\bmain-org\\b)",
        ).find(html)?.groupValues?.getOrNull(1).orEmpty()
        val displayName = Regex(
            "(?is)<p[^>]+class=[\"'][^\"']*\\bentry\\b[^\"']*[\"'][^>]*>\\s*<strong[^>]+class=[\"'][^\"']*\\bvalue\\b[^\"']*[\"'][^>]*>(.*?)</strong>",
        ).find(profileBlock)?.groupValues?.getOrNull(1)?.let(::cleanHtml).orEmpty()
        val publicHandle = labeledValue(profileBlock, "Handle name").ifBlank { handle }
        val enlisted = labeledValue(html, "Enlisted")
        val location = labeledValue(html, "Location")
        val fluency = labeledValue(html, "Fluency")
        val orgBlock = Regex(
            "(?is)<div[^>]+class=[\"'][^\"']*\\bmain-org\\b[^\"']*\\bright-col\\b[^\"']*[\"'][^>]*>(.*?)(?=<div[^>]+class=[\"'][^\"']*\\bbox-footer\\b|<div[^>]+class=[\"'][^\"']*\\bleft-col\\b)",
        ).find(html)?.groupValues?.getOrNull(1).orEmpty()
        val organization = Regex(
            "(?is)<a[^>]+class=[\"'][^\"']*\\bvalue\\b[^\"']*[\"'][^>]*>(.*?)</a>",
        ).find(orgBlock)?.groupValues?.getOrNull(1)?.let(::cleanHtml).orEmpty()
        val organizationRank = labeledValue(orgBlock, "Organization rank")
        return ToolDetail(
            "player-search",
            listOf(
                "显示名" to displayName.orUnavailable(),
                "Handle" to publicHandle,
                "入伍时间" to enlisted.orUnavailable(),
                "所在地" to location.orUnavailable(),
                "语言" to fluency.orUnavailable(),
                "主组织" to organization.ifBlank { "无公开主组织" },
                "组织等级" to organizationRank.orUnavailable(),
            ),
            externalUrl = "https://robertsspaceindustries.com/citizens/${android.net.Uri.encode(handle)}",
        )
    }

    private fun labeledValue(html: String, label: String): String = Regex(
        "(?is)<span[^>]+class=[\"'][^\"']*\\blabel\\b[^\"']*[\"'][^>]*>\\s*${Regex.escape(label)}\\s*</span>.*?" +
            "<(?:strong|span|a)[^>]+class=[\"'][^\"']*\\bvalue\\b[^\"']*[\"'][^>]*>(.*?)</(?:strong|span|a)>",
    ).find(html)?.groupValues?.getOrNull(1)?.let(::cleanHtml).orEmpty()

    private suspend fun referralSummary(): ToolDetail = runCatching {
        val account = auth.accountGraphql().optJSONObject("data")?.optJSONObject("account") ?: error("账户数据为空")
        val campaignRows = coroutineScope {
            listOf("1", "2").flatMap { campaign ->
                listOf(false, true).map { converted ->
                    async(Dispatchers.IO) { auth.referralRecruits(converted, campaign) }
                }
            }.awaitAll()
        }
        val referralLists = campaignRows.mapNotNull { it.optJSONObject("data")?.optJSONObject("referralRecruitsList") }
        val recruits = referralLists.sumOf { it.optInt("recruitsCount", 0) } / 2
        val prospects = referralLists.sumOf { it.optInt("prospectsCount", 0) } / 2
        val people = referralLists.flatMap { list ->
            val data = list.optJSONArray("data") ?: return@flatMap emptyList()
            buildList {
                for (index in 0 until data.length()) {
                    val person = data.optJSONObject(index) ?: continue
                    val name = person.optString("nickname").ifBlank { person.optString("displayName") }
                    if (name.isNotBlank()) add(name to person.optString("enlistedOn").ifBlank { "—" })
                }
            }
        }.distinctBy { it.first }
        ToolDetail(
            "referrals",
            listOf(
                "邀请码" to account.optString("referral_code").ifBlank { "—" },
                "已被邀请" to if (account.optBoolean("hasReferred", false)) "是" else "否",
                "邀请人代码" to account.optString("referrerReferralCode").ifBlank { "—" },
                "已转化邀请" to recruits.toString(),
                "待转化邀请" to prospects.toString(),
            ) + people.take(10).mapIndexed { index, person -> "邀请成员 ${index + 1}" to "${person.first}  ${person.second}" },
            externalUrl = "https://robertsspaceindustries.com/referral-program",
        )
    }.getOrElse { fallback.detail("referrals") }

    private suspend fun socialSummary(): ToolDetail = runCatching {
        val response = auth.spectrumIdentify()
        val data = response.optJSONObject("data") ?: error("Spectrum 好友数据为空")
        val friends = data.optJSONArray("friends") ?: org.json.JSONArray()
        var online = 0
        var playing = 0
        val rows = buildList {
            for (index in 0 until friends.length()) {
                val friend = friends.optJSONObject(index) ?: continue
                val presence = friend.optJSONObject("presence")?.optString("status").orEmpty()
                if (presence.equals("playing", true) || presence.equals("in_game", true)) playing++
                if (presence.isNotBlank() && !presence.equals("offline", true)) online++
                val name = friend.optString("nickname").ifBlank { friend.optString("displayname") }
                add("好友 ${size + 1}" to "$name  ${presence.ifBlank { "离线" }}")
            }
        }
        ToolDetail(
            "social",
            listOf("好友总数" to friends.length().toString(), "在线" to online.toString(), "游戏中" to playing.toString()) + rows,
            externalUrl = "https://robertsspaceindustries.com/spectrum/community/SC",
        )
    }.getOrElse { error ->
        Log.w("RefugeUtilityAudit", "Spectrum identify failed")
        fallback.detail("social")
    }

    private fun getJson(url: String): JSONObject {
        val request = Request.Builder().url(url).header("Accept", "application/json")
            .header("User-Agent", "RefugeNext/1.0").build()
        return client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) error("请求失败：${response.code}")
            JSONObject(response.body?.string().orEmpty())
        }
    }

    private fun cleanHtml(value: String): String = Html.fromHtml(value, Html.FROM_HTML_MODE_LEGACY)
        .toString().replace(Regex("\\s+"), " ").trim()

    private fun String?.orUnavailable(): String = this?.takeIf { it.isNotBlank() } ?: "—"
}
