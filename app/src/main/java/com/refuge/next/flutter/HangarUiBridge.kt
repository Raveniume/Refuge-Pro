package com.refuge.next.flutter

import android.net.Uri
import com.refuge.next.data.*
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** Maps the Android repositories to Flutter's platform codec. Monetary amounts in planner payloads are integer cents. */
internal class HangarUiBridge(private val data: RefugeData) {
    private val logLock = Mutex()
    private var gameLog: GameLogIndex? = null
    private var gameLogUri: Uri? = null

    suspend fun call(method: String, args: Map<String, Any?>): Any? {
        val owner = data.hangar.mutationAccountKey()
        val cache = args["cacheOnly"] == true
        val force = args["refresh"] == true
        val chinese = args["translate"] != false
        val translate: (String) -> String = { if (chinese) data.translation.translate(it) else it }
        fun verifyOwner() = check(data.hangar.mutationAccountKey() == owner) { "账户已切换，请重新打开机库" }
        return when (method) {
            "hangar.list" -> {
                if (!cache) check(owner != null) { "请先登录 RSI" }
                val items = when {
                    cache -> data.hangar.awaitCachedInventory()
                    force -> data.hangar.refreshInventory()
                    else -> data.hangar.inventory()
                }
                val displayed = fillMissingEndpointPrices(items)
                val heroes = items.flatMap { it.ownedShips() }
                verifyOwner()
                mapOf("account" to owner, "groups" to stackHangarItems(displayed).map { stack ->
                    mapOf("quantity" to stack.quantity, "members" to stack.members.map { row(it, translate) })
                }, "heroes" to heroes.map { mapOf("id" to it.sourceItemId, "name" to translate(it.name),
                    "heroKey" to "${it.sourceItemId}:${it.name}:${it.entryIndex}",
                    "package" to translate(it.packageName), "price" to it.pledgeValue, "current" to it.currentValue,
                    "priceLabel" to "可融",
                    "insurance" to it.insurance, "image" to it.imageUrl) })
            }
            "hangar.detail" -> {
                check(owner != null && owner == args["account"]) { "账户已变更" }
                val id = (args["id"] as Number).toLong()
                val group = stackHangarItems(fillMissingEndpointPrices(data.hangar.refreshInventory())).firstOrNull { stack -> stack.members.any { it.id == id } }
                    ?: error("物品已不在机库中")
                verifyOwner()
                mapOf("item" to row(group.members.first { it.id == id }, translate),
                    "members" to group.members.map { row(it, translate) })
            }
            "hangar.buyback" -> {
                if (!cache) check(owner != null) { "请先登录 RSI" }
                val entries = when {
                    cache -> data.buyback.awaitCachedItems()
                    force -> data.buyback.refreshItems()
                    else -> data.buyback.items()
                }
                verifyOwner()
                mapOf("items" to entries.map {
                    val raw = sourceName(it.title, it.originalName)
                    mapOf("id" to it.id, "ids" to it.idList, "name" to translate(raw), "original" to raw, "alias" to data.translation.translate(raw),
                        "date" to it.date, "price" to it.price, "quantity" to it.quantity, "upgrade" to it.isUpgrade,
                        "image" to it.imageUrl, "contains" to it.contains.map(translate))
                })
            }
            "hangar.logs" -> {
                val entries = if (cache) data.logs.awaitCachedEntries() else data.logs.refreshEntries()
                val id = (args["id"] as? Number)?.toLong()
                val query = BilingualQuery((args["query"] as? String).orEmpty())
                val kind = args["kind"] as? String
                val offset = ((args["offset"] as? Number)?.toInt() ?: 0).coerceAtLeast(0)
                val scoped = entries.filter { id == null || it.belongsTo(id) }
                val found = scoped.filter { entry -> (kind == null || entry.type == kind) &&
                    (query.empty || query.matches(listOfNotNull(entry.name, entry.rawContent, entry.reason, entry.target,
                        entry.order, entry.operator).flatMap { listOf(it, data.translation.translate(it)) })) }
                verifyOwner()
                mapOf("total" to found.size, "types" to scoped.map { it.type }.distinct(),
                    "items" to found.asSequence().drop(offset).take(40).map {
                    mapOf("id" to it.id, "name" to translate(it.name), "type" to it.type, "time" to it.timeMillis, "raw" to it.rawContent,
                        "price" to it.priceCents, "source" to it.source, "target" to it.target,
                        "operator" to it.operator, "reason" to it.reason, "order" to it.order)
                }.toList())
            }
            "hangar.export" -> {
                val report = HangarReport.valueOf(args.getValue("report") as String)
                val items = data.hangar.awaitCachedInventory()
                check(items.isNotEmpty()) { "没有可导出的机库物品" }
                val uri = withContext(Dispatchers.Main) {
                    data.createDocument("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", report.fileName)
                } ?: return false
                verifyOwner()
                checkNotNull(data.context.contentResolver.openOutputStream(uri, "wt")).use { writeHangarReport(it, report, items, translate) }
                true
            }
            "hangar.plannerSources" -> coroutineScope {
                val store = async { try { data.purchases.catalog(); true } catch (e:CancellationException) { throw e } catch (_:Exception) { false } }
                val buyback = async { try { data.buyback.items(); true } catch (e:CancellationException) { throw e } catch (_:Exception) { false } }
                val results = listOf(store.await(), buyback.await())
                verifyOwner()
                mapOf("updated" to results.any { it },"storeUpdated" to results.first())
            }
            "hangar.catalog", "hangar.plan" -> {
                val catalog = if (cache || method == "hangar.plan") data.ccu.awaitCachedShips() else data.ccu.ships()
                val inventory = data.hangar.awaitCurrentAccountInventory().orEmpty()
                val owned = inventory.flatMap { it.ownedShips() }.mapNotNull { ownedShip ->
                    val match = catalog.filter { row ->
                        ownedShip.matchesCatalogShip(row.id.toIntOrNull() ?: -1, row.name, row.name)
                    }.distinctBy { it.id }.singleOrNull()
                    val market = match?.purchasePrice ?: cents(ownedShip.currentValue)?.takeIf { it > 0 } ?: return@mapNotNull null
                    CcuShip(match?.id ?: ownedShip.shipId?.toString() ?: "hangar:${ownedShip.sourceItemId}:${ownedShip.name}",
                        ownedShip.name, market, ownedShip.imageRes, owned = true, imageUrl = ownedShip.imageUrl ?: match?.imageUrl,
                        inventoryKey = "${ownedShip.sourceItemId}/${ownedShip.entryIndex}",
                        paidPrice = ownedShip.pledgeValue.takeIf { ownedShip.singleShipPledge }?.let(::cents))
                }
                val ships = owned + distinctPlannerShips(catalog).filter { row -> owned.none { it.sameIdentityAs(row) } }
                verifyOwner()
                if (method == "hangar.catalog") {
                    // The planner catalogue can arrive after the initial hangar snapshot.
                    val prices = HangarUpgradePrices(catalog)
                    mapOf("starts" to ships.map { ship(it, translate) },
                        "targets" to distinctPlannerShips(catalog).map { ship(it, translate) },
                        "upgrades" to inventory.filter { it.isUpgrade }.map { row ->
                            val priced = prices.resolve(row)
                            mapOf("id" to row.id, "fromPrice" to priced.upgradeFromPrice,
                                "toPrice" to priced.upgradeToPrice, "current" to priced.currentValue,
                                "savings" to priced.savings, "price" to priced.price)
                        })

                } else {
                    val start = ships.firstOrNull { it.id == args["start"] && it.inventoryKey == args["inventoryKey"] } ?: error("起始舰船已变更")
                    val target = catalog.firstOrNull { it.id == args["target"] } ?: error("目标舰船已变更")
                    val optimization = if (args["objective"] == 1) CcuOptimization.NEW_SPEND else CcuOptimization.TOTAL_COST
                    val market = plannerMarket(data.purchases.awaitCachedCatalog(), data.buyback.plannerItems())
                    val upgrades = data.ccu.ownedFrom(inventory)
                    fun constraints(key: String) = (args[key] as? List<*>)?.filterIsInstance<String>()?.toSet().orEmpty()
                    fun solve(prices: PlannerMarket) = planCcuRoutes(start,target,ships,upgrades,optimization,prices,
                        constraints("pinned"),constraints("excluded"),stockFirst=args["objective"]==2).also { check(it.isNotEmpty()) { "当前条件下没有升级路线" } }
                    var prices = market
                    var plans = solve(prices)
                    if (args["verifyStore"] == true) {
                        val ids = plans.flatMap { it.steps }.filter { it.owned == null }.mapNotNull { it.from.id.toIntOrNull() }.distinct().take(12)
                        val checked = coroutineScope {
                            ids.chunked(2).flatMap { batch -> batch.map { id -> async {
                                val offers = try { data.purchases.targetsFrom(id) }
                                    catch (e: CancellationException) { throw e }
                                    catch (_: Exception) { null }
                                offers?.takeIf { it.terms == UpgradePriceTerms("USD", false) }?.let { id.toString() to it }
                            } }.awaitAll().filterNotNull() }
                        }.toMap()
                        prices = market.copy(cashOnly = checked.flatMap { (from, result) ->
                            result.cashOnly.map { (to,cash) -> (from to to.toString()) to cash }
                        }.toMap(), quotedSources = checked.mapValues { (_, offers) ->
                            offers.byTarget.mapNotNull { (to, skus) -> skus.values.minOrNull()?.let { to.toString() to it } }.toMap()
                        }, unconfirmedPairs = checked.flatMap { (from, offers) -> offers.uncertain.map { from to it.toString() } }.toSet())
                        plans = solve(prices)
                    }
                    verifyOwner()
                    val variants = plans.map { plan ->
                        var melt = start.paidPrice ?: start.purchasePrice
                        var runningEstimate = start.paidPrice == null
                        val chain = plan.ownedPurchasePrice + plan.remainingPayment
                        fun payment(cash: Boolean) = plan.steps.filter { step ->
                            step.storeQuoteVerified && prices.cashOnly[step.from.id to step.to.id]==cash
                        }.sumOf { it.purchasePrice }
                        val credit = payment(false)
                        val cash = payment(true)
                        mapOf("chain" to chain, "chainDiscount" to plan.standardPayment-chain,
                            "credit" to credit,"cash" to cash,"pending" to plan.remainingPayment-credit-cash,
                            "total" to plan.shipValue, "estimatedTotal" to plan.estimatedTotal,
                            "owned" to plan.ownedPurchasePrice, "remaining" to plan.remainingPayment,
                            "estimatedOwned" to plan.steps.any { it.owned != null && it.estimatedCost },
                            "estimatedRemaining" to plan.steps.any { it.owned == null && it.estimatedCost },
                            "standard" to plan.standardPayment, "savings" to plan.maximumSavings, "steps" to plan.steps.map {
                                melt += it.purchasePrice
                                runningEstimate = runningEstimate || it.estimatedCost
                                mapOf("key" to "${it.from.id}>${it.to.id}",
                                    "saving" to it.to.purchasePrice-it.from.purchasePrice-it.purchasePrice,
                                    "image" to it.to.imageUrl, "from" to translate(it.from.name), "to" to translate(it.to.name),
                                    "price" to it.purchasePrice, "owned" to (it.owned != null), "origin" to it.origin.name,
                                    "hangarCopies" to it.hangarCopies, "buybackCopies" to it.buybackCopies,
                                    "storeQuoteVerified" to it.storeQuoteVerified, "missingBuybackQuote" to it.missingBuybackQuote, "estimated" to it.estimatedCost, "runningEstimate" to runningEstimate, "msrp" to it.to.purchasePrice, "melt" to melt, "savings" to it.to.purchasePrice - melt)
                            })
                    }
                    variants.first() + ("routes" to variants)
                }
            }
            "hangar.targets" -> {
                val entries = data.hangar.upgradeTargets((args.getValue("id") as Number).toLong())
                verifyOwner()
                mapOf("items" to entries.map { row(it, translate) })
            }
            "hangar.reclaimAccess" -> {
                require(owner != null && args["account"] == owner) { "账户已切换，请重新选择物品" }
                val session = checkNotNull(data.auth.session()) { "请先登录 RSI" }
                val saved = data.auth.remembersPassword()
                verifyOwner()
                mapOf("saved" to saved, "generation" to session.generation)
            }
            "hangar.submit" -> submit(args, owner)
            "hangar.gameOpen", "hangar.gamePage", "hangar.gameClose" -> game(method, args)
            else -> error("Unknown hangar action")
        }
    }

    private fun row(item: HangarItem, translate: (String) -> String): Map<String, Any?> {
        val raw = sourceName(item.title, item.originalName)
        val illustratedTitles = item.includedEntries.mapTo(hashSetOf()) { it.title }
        return mapOf("id" to item.id, "name" to translate(raw), "original" to raw, "alias" to data.translation.translate(raw), "date" to item.date,
            "type" to item.typeLabel, "price" to item.price,
            "hasShip" to isHeroShipCandidate(item),
            "shipNames" to item.ownedShips().flatMap { listOf(it.name, data.translation.translate(it.name)) }.distinct(), "current" to item.currentValue, "savings" to item.savings,
            "insurance" to item.insurance, "insuranceGroup" to PledgeInsurance.group(item.insurance),
            "status" to item.status, "gift" to item.isGiftable, "reclaim" to item.isReclaimable,
            "upgrade" to item.isUpgrade, "canApply" to item.canUpgrade, "page" to item.page, "image" to item.displayImageUrl,
            "from" to item.upgradeFrom?.let(translate), "to" to item.upgradeTo?.let(translate),
            "aliasFrom" to item.upgradeFrom?.let(data.translation::translate), "aliasTo" to item.upgradeTo?.let(data.translation::translate),
            "rawFrom" to item.upgradeFrom, "rawTo" to item.upgradeTo,
            "fromPrice" to item.upgradeFromPrice, "toPrice" to item.upgradeToPrice,
            "contains" to item.includedItems.filterNot { it in illustratedTitles || item.isUpgradeRouteEntry(it) }.map(translate),
            "entries" to item.includedEntries.map { mapOf("title" to translate(it.title),
                "vehicle" to it.title.takeIf { _ -> it.kind.equals("ship",true) || it.kind=="舰船" }, "kind" to translate(it.kind),
                "upgradeModule" to item.isUpgradeRouteEntry(it.title), "subtitle" to translate(it.subtitle), "value" to it.value, "image" to it.imageUrl) })
    }

    private suspend fun fillMissingEndpointPrices(items: List<HangarItem>): List<HangarItem> {
        if (items.none { it.isUpgrade }) return items
        val missing = items.any { it.isUpgrade && (it.upgradeFromPrice == null || it.upgradeToPrice == null) }
        val prices = HangarUpgradePrices(if (missing) data.ccu.awaitCachedShips() else emptyList())
        return items.map { if (it.isUpgrade) prices.resolve(it) else it }
    }

    private fun cents(value: String) = value.replace("$", "").replace(",", "").trim().toBigDecimalOrNull()?.movePointRight(2)?.toInt()
    private fun ship(item: CcuShip, translate: (String) -> String) = mapOf("id" to item.id, "name" to translate(item.name),
        "original" to item.name, "alias" to data.translation.translate(item.name), "image" to item.imageUrl, "price" to item.purchasePrice, "paid" to item.paidPrice, "owned" to item.owned, "inventoryKey" to item.inventoryKey)

    private suspend fun submit(args: Map<String, Any?>, owner: String?): Map<String, Any?> {
        require(owner != null && args["account"] == owner) { "账户已切换，请重新选择物品" }
        val id = (args.getValue("id") as Number).toLong()
        val stack = stackHangarItems(data.hangar.awaitCachedInventory()).firstOrNull { s -> s.members.any { it.id == id } }
            ?: error("找不到这件物品，请刷新机库")
        val item = stack.members.single { it.id == id }
        val password = args["password"] as? String ?: ""
        val action = args.getValue("action") as String
        if (action == "apply") {
            val request = ApplyOwnedUpgradeRequest(id, (args.getValue("target") as Number).toLong(), owner)
            return result(data.hangar.applyOwnedUpgrade(request, password))
        }
        if (action == "reclaim") {
            val available = stack.reclaimFrom(item)
            val generation = (args["generation"] as? Number)?.toLong() ?: error("请重新打开回收页面")
            val reviewed = (args["ids"] as? List<*>)?.map { (it as Number).toLong() }.orEmpty()
            val quantity = (args["quantity"] as? Number)?.toInt()
            require(quantity != null && quantity in 1..available.quantity && item.isReclaimable &&
                available.idList.take(quantity) == reviewed && item.price == args["price"] &&
                sourceName(item.title, item.originalName) == args["original"]) { "所选物品已变化，请重新选择" }
            return authorizeReclaim(
                saved = args["useSaved"] == true, manual = password,
                stillCurrent = { data.hangar.mutationAccountKey() == owner && data.auth.session()?.generation == generation },
                unlock = { data.authorizePledge(reclaim = true) },
                openSaved = { data.auth.rememberedReclaimPassword(owner, generation) },
            ) { secret ->
                val request = HangarReclaimRequest.prepare(quantity.toString(), available.quantity,
                    available.idList, true, secret, owner, generation, item.price, item.originalName)
                data.reclaimProgress(id, 0)
                val outcome = data.hangar.reclaim(request, true) { data.reclaimProgress(id, it) }
                val status = when {
                    outcome.uncertainId != null -> "UNCERTAIN"
                    outcome.complete -> "CONFIRMED"
                    outcome.confirmedIds.isNotEmpty() -> "PARTIAL"
                    else -> "REJECTED"
                }
                mapOf("status" to status, "message" to outcome.message)
            }
        }
        val request = when (action) {
            "gift" -> PledgeActionRequest.gift(id, item.status, item.isGiftable, args["email"] as String, args["name"] as String, password)
            "recall" -> PledgeActionRequest.recall(id, item.status)
            else -> error("未知操作")
        }
        val verified = !data.hangar.needsPledgeDeviceVerification || withContext(Dispatchers.Main) { data.authorizePledge() }
        check(verified) { "未通过设备验证，未提交" }
        return result(data.hangar.submitPledge(request, owner, verified))
    }

    private fun result(outcome: UpgradeActionResult) = mapOf("status" to outcome.status.name, "message" to outcome.message)

    private suspend fun game(method: String, args: Map<String, Any?>): Any? = logLock.withLock {
        when (method) {
            "hangar.gameClose" -> { gameLog?.close(); gameLog = null; gameLogUri = null; null }
            "hangar.gameOpen" -> {
                val uri = if (args["reload"] == true) gameLogUri else withContext(Dispatchers.Main) { data.openDocument("*/*") }
                if (uri == null) return@withLock mapOf("cancelled" to true)
                val newIndex = requireNotNull(data.context.contentResolver.openInputStream(uri)).use {
                    GameLogIndex.read(data.context.cacheDir, it)
                }
                gameLog?.close(); gameLog = newIndex; gameLogUri = uri
                mapOf("types" to newIndex.types())
            }
            else -> {
                val page = checkNotNull(gameLog).page(args["query"] as? String ?: "", args["type"] as? String,
                    args["level"] as? String, args["since"] as? String, (args["offset"] as? Number)?.toInt() ?: 0)
                mapOf("total" to page.total, "events" to page.events.map { mapOf("time" to it.time, "type" to it.type, "level" to it.level, "text" to it.text) })
            }
        }
    }
}
