package com.refuge.next.flutter

import com.refuge.next.data.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal fun TradePort.card(zh: Boolean) =
    mapOf(
        "id" to id.toString(),
        "name" to label(zh),
        "alias" to (full + " " + code + " " + chinese),
        "subtitle" to region(zh),
        "system" to system,
        "box" to box,
        "automatic" to automatic,
        "elevator" to elevator,
    )

internal fun GameOffer.card(zh: Boolean) =
    port.card(zh) +
        mapOf(
            "price" to price,
            "date" to date,
            "type" to type,
        )

internal fun Merchandise.card(zh: Boolean) =
    mapOf(
        "id" to id.toString(),
        "name" to label(zh),
        "originalName" to name,
        "code" to code,
        "restricted" to restricted,
        "alias" to "$name $chinese $code",
    )

private fun MarketQuote.card(buying: Boolean, zh: Boolean) =
    port.card(zh) +
        mapOf(
            "price" to (if (buying) buy else sell) / 100.0,
            "known" to if (buying) supplyKnown else roomKnown,
            "quantity" to if (buying) supply else room,
            "date" to date,
            "sizes" to containers,
        )

internal fun Args.terms() =
    string("query")
        .take(192)
        .trim()
        .split(Regex("\\s+"))
        .map(::searchFold)
        .filter(String::isNotEmpty)

internal class FieldUiBridge(
    private val data: RefugeData,
    armory: WeaponViews,
    private val charts: ShipCharts,
    gallery: ShipGallery,
) {
    private val market
        get() = data.market

    private val retail by lazy { RetailUiBridge(data, armory, gallery) }
    private val mining by lazy { MiningUiBridge(data, armory) }

    suspend fun call(method: String, a: Args): Map<String, Any?> =
        withContext(Dispatchers.IO) {
            val zh =
                a["chinese"] as? Boolean
                    ?: data.settings.load().let { it.translationEnabled && !it.english }
            when (method) {
                "market.refresh" -> mapOf("latest" to market.checkPrices(a["force"] == true).latest)
                "market.offers" -> {
                    val requestId = a.string("id")
                    val force = a["force"] == true
                    val item =
                        requestId.isNotBlank() && requestId.lowercase() in market.retail.items
                    val book =
                        if (a["refresh"] == true)
                            market.checkOffers(
                                force,
                                vehicles = !item,
                                items = force && (item || requestId.isBlank()),
                                itemId = requestId.lowercase().takeIf { item },
                            )
                        else market.offers()
                    mapOf(
                        "rows" to book[a.string("id")].map { it.card(zh) },
                        "version" to market.directory.version,
                    )
                }
                "market.supply" -> retail.supply(a, zh)
                "market.options" -> options(a, zh)
                "market.routes" -> routes(a, zh)
                "market.retail" -> retail.catalog(a, zh)
                "market.article" -> retail.detail(a, zh)
                "market.goods" -> goods(a, zh)
                "market.cargo" -> cargo(a, zh)
                else -> mining.call(method, a, zh)
            }
        }

    private suspend fun options(a: Args, zh: Boolean): Map<String, Any?> {
        if (a.string("type") == "ship") {
            val stock = StockFittings.shared(data.context)
            val directory = data.terminal.awaitCategory(TerminalCategory.VEHICLES)
            val loadouts = ErkulLoadoutRepository.shared(data.context)
            val index = storeVehicleIndex(directory, loadouts::hasLoadout)
            val owner = data.auth.currentAccountSnapshotKey()
            val owned =
                if (owner == null) emptySet()
                else
                    data.hangar
                        .awaitCachedInventory()
                        .flatMap { it.ownedShips() }
                        .mapNotNull { index[it.name.storeVehicleKey()] }
                        .toSet()
            check(owner == data.auth.currentAccountSnapshotKey()) { "账户已切换" }
            val ships =
                canonicalDirectory(directory, loadouts::hasLoadout)
                    .mapNotNull { item ->
                        val count =
                            stock.summary(item)?.number("cargo")?.toInt()?.takeIf {
                                it in 1..100000
                            } ?: return@mapNotNull null
                        val name = item.localizedNames(zh, data.translation).wikiName(zh)
                        val inHangar = item.id in owned
                        val note = if (!inHangar) "" else if (zh) "  机库中" else "  In hangar"
                        mapOf(
                            "id" to item.id,
                            "name" to name,
                            "alias" to (item.name + " " + item.className),
                            "owned" to inHangar,
                            "capacity" to count,
                            "maxBox" to charts.largestBox(item, count),
                            "subtitle" to "$count SCU$note",
                        )
                    }
                    .sortedWith(compareBy({ it["owned"] != true }, { it["name"].toString() }))
            return mapOf("rows" to ships)
        }
        val book = market.prices()
        val type = a.string("type")
        val rows =
            if (type == "goods") {
                book.listings.values
                    .map { it.first().cargo.card(zh) }
                    .sortedBy { it["name"].toString() }
            } else {
                val from = type == "from"
                val all =
                    book.quotes
                        .filter {
                            if (from) it.buy > 0 && it.supply > 0 else it.sell > 0 && it.room > 0
                        }
                        .map { it.port }
                        .distinctBy { it.id }
                        .sortedWith(compareBy({ it.system }, { it.label(zh) }))
                all.map { it.system }.distinct().map { option("system/$it", it) } +
                    all.map { it.card(zh) }
            }
        return mapOf("rows" to rows)
    }

    private fun routes(a: Args, zh: Boolean): Map<String, Any?> {
        val book = market.prices()
        val from = a.string("from")
        val to = a.string("to")
        val filter =
            CargoSelection(
                capacity = a.int("capacity", 32),
                budget =
                    a.string("budget")
                        .takeIf { it.isNotBlank() }
                        ?.toLongOrNull()
                        ?.coerceIn(0, 999_999_999_999)
                        ?.times(100L),
                start = from.toIntOrNull(),
                end = to.toIntOrNull(),
                cargo = a.string("cargo").toIntOrNull(),
                legal = a["legal"] != false,
                local = a["local"] == true,
                minimumDate =
                    a.int("days")
                        .takeIf { it in 1..90 }
                        ?.let { System.currentTimeMillis() / 1000 - it * 86400L } ?: 0,
                sort = a.string("sort"),
                query = a.string("query").take(192),
                maxBox = a.int("maxBox", 32).coerceIn(1, 32),
                originSystem = from.substringAfter("system/", "").ifBlank { null },
                destinationSystem = to.substringAfter("system/", "").ifBlank { null },
            )
        val trips = book.trips(filter)
        return mapOf(
            "total" to trips.size,
            "latest" to book.latest,
            "version" to market.directory.version,
            "rows" to
                trips.page(a).map { run ->
                    run.from.cargo.card(zh) +
                        mapOf(
                            "from" to run.from.card(true, zh),
                            "to" to run.to.card(false, zh),
                            "profit" to run.profit / 100.0,
                            "outlay" to run.outlay / 100.0,
                            "return" to run.profit.toDouble() / run.outlay * 100,
                            "quantity" to run.quantity,
                            "margin" to (run.to.sell - run.from.buy) / 100.0,
                            "boxes" to
                                run.boxes.toSortedMap(reverseOrder()).map {
                                    mapOf("size" to it.key, "count" to it.value)
                                },
                            "date" to run.oldest,
                        )
                },
        )
    }

    private fun goods(a: Args, zh: Boolean): Map<String, Any?> {
        val terms = a.terms()
        val book = market.prices()
        val query = terms.joinToString("")
        val byCargo =
            book.listings.values.any { group -> terms.all { it in group.first().cargo.search } }
        val rows =
            book.listings.values
                .mapNotNull { all ->
                    val item = all.first().cargo
                    if (a["legal"] == true && item.restricted) return@mapNotNull null
                    val direct = terms.all { it in item.search }
                    if (byCargo && !direct) return@mapNotNull null
                    val matching =
                        if (direct) all
                        else
                            all.filter { q ->
                                terms.all { it in item.search || it in q.port.search }
                            }
                    if (matching.isEmpty()) return@mapNotNull null
                    item.card(zh) +
                        mapOf(
                            "rank" to
                                (if (
                                    query.isNotBlank() &&
                                        listOf(item.code, item.name, item.chinese).any {
                                            searchFold(it) == query
                                        }
                                )
                                    0
                                else 1),
                            "matchedPorts" to
                                (if (direct) null
                                else
                                    matching
                                        .map { it.port.label(zh) }
                                        .distinct()
                                        .take(2)
                                        .joinToString(" / ")),
                            "portQuery" to
                                if (direct) null
                                else terms.filterNot { it in item.search }.joinToString(" "),
                            "buy" to matching.filter { it.buy > 0 }.minOfOrNull { it.buy / 100.0 },
                            "sell" to
                                matching.filter { it.sell > 0 }.maxOfOrNull { it.sell / 100.0 },
                            "count" to matching.size,
                            "date" to matching.maxOf { it.date },
                        )
                }
                .sortedWith(compareBy({ it["rank"] as Int }, { it["name"].toString().lowercase() }))
        return mapOf(
            "total" to rows.size,
            "mode" to (if (byCargo) "goods" else "port"),
            "latest" to book.latest,
            "rows" to rows.page(a),
        )
    }

    private fun cargo(a: Args, zh: Boolean): Map<String, Any?> {
        val g = market.directory.goods[a.int("id")] ?: error("未找到货物")
        val orders = market.prices().listings[g.id].orEmpty()
        val terms = a.terms()
        val filtered = orders.filter { o -> terms.all { it in o.port.search } }
        val ore =
            market.ores[g.name] ?: market.ores[g.name.removeSuffix(" (Ore)").removeSuffix(" (Raw)")]
        return g.card(zh) +
            mapOf(
                "version" to market.directory.version,
                "ore" to (ore?.getString("key")),
                "recipes" to market.recipeCount(g.name),
                "buy" to
                    filtered.filter { it.buy > 0 }.sortedBy { it.buy }.map { it.card(true, zh) },
                "sell" to
                    filtered
                        .filter { it.sell > 0 }
                        .sortedByDescending { it.sell }
                        .map { it.card(false, zh) },
                "date" to orders.maxOfOrNull { it.date },
            )
    }
}
