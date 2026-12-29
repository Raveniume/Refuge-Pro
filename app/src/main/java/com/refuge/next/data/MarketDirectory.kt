package com.refuge.next.data

import kotlin.math.roundToLong
import org.json.JSONObject

internal data class TradePort(
    val id: Int,
    val name: String,
    val chinese: String,
    val full: String,
    val system: String,
    val area: List<String>,
    val areaCn: List<String>,
    val code: String,
    val elevator: Boolean,
    val automatic: Boolean,
    val box: Int?,
    val hub: String = "port/$id",
    val hubName: String = name,
    val hubCn: String = hubName,
) {
    fun label(zh: Boolean) = if (zh) chinese.ifBlank { name } else name

    fun region(zh: Boolean) =
        (listOf(system) + if (zh) areaCn else area)
            .filter(String::isNotBlank)
            .distinct()
            .joinToString(" / ")

    val search =
        searchFold(
            listOf(name, chinese, full, system, code, region(true), region(false)).joinToString(" ")
        )
}

internal data class Merchandise(
    val id: Int,
    val name: String,
    val chinese: String,
    val code: String,
    val restricted: Boolean,
    val kind: String,
) {
    fun label(zh: Boolean) = if (zh) chinese.ifBlank { name } else name

    val search = searchFold("$name $chinese $code $kind")
}

internal class MarketDirectory(input: JSONObject) {
    val version = input.getString("version")
    val start = input.getLong("start")
    val mapping = input.getString("mapping")
    // Some counters are seeded just before LIVE opens. Accept an earlier
    // date only for this exact product and terminal from a patch-tagged record.
    private val imports = input.obj("imports")

    fun current(product: String, port: Int, modified: Long): Boolean {
        if (modified >= start) return true
        val ports =
            imports.optJSONObject(modified.toString())?.optJSONArray(product) ?: return false
        return (0 until ports.length()).any { ports.optInt(it) == port }
    }

    val minimumQuotes = input.getInt("quotes") * 3 / 4
    val minimumOffers = input.getInt("offers") * 3 / 4
    val ports =
        input.obj("stations").let { root ->
            root
                .keys()
                .asSequence()
                .map { it.toInt() }
                .associateWith { id ->
                    val t = root.getJSONObject(id.toString())
                    TradePort(
                        id,
                        t.getString("name"),
                        t.optString("zh"),
                        t.optString("full"),
                        t.optString("system"),
                        t.strings("area"),
                        t.strings("areaCn"),
                        t.optString("code"),
                        t.optBoolean("lift"),
                        t.optBoolean("auto"),
                        t.number("box")?.toInt()?.takeIf { it > 0 },
                        t.getString("hub"),
                        t.getString("hubName"),
                        t.getString("hubCn"),
                    )
                }
        }
    val goods =
        input.obj("items").let { root ->
            root
                .keys()
                .asSequence()
                .map { it.toInt() }
                .associateWith { id ->
                    val v = root.getJSONObject(id.toString())
                    Merchandise(
                        id,
                        v.getString("name"),
                        v.optString("zh"),
                        v.optString("code"),
                        v.optBoolean("restricted"),
                        v.optString("kind"),
                    )
                }
        }
    val byName = goods.values.associateBy { it.name.lowercase() }
    val vehicles = input.obj("vehicles")
    val methods = input.objects("methods")
}

/** Prices are integer hundredths of aUEC throughout the calculator. */
internal data class MarketQuote(
    val cargo: Merchandise,
    val port: TradePort,
    val buy: Long,
    val sell: Long,
    val supply: Int,
    val room: Int,
    val date: Long,
    val containers: List<Int>,
    val supplyKnown: Boolean = true,
    val roomKnown: Boolean = true,
) {
    companion object {
        fun parse(source: JSONObject, directory: MarketDirectory): MarketQuote? {
            val date = source.getLong("date_modified")
            val item = directory.goods[source.getInt("id_commodity")] ?: return null
            if (
                source.has("commodity_name") &&
                    !item.name.equals(source.optString("commodity_name"), true)
            )
                return null
            if (source.has("game_version") && source.optString("game_version") != directory.version)
                return null
            val port = directory.ports[source.getInt("id_terminal")] ?: return null
            if (!directory.current(item.id.toString(), port.id, date)) return null
            fun price(key: String): Long {
                val value = source.getDouble(key)
                require(value.isFinite() && value in 0.0..1_000_000_000.0)
                return (value * 100).roundToLong()
            }
            fun volume(key: String) =
                (source.number(key) ?: 0.0).coerceIn(0.0, 1_500_000_000.0).toInt()
            val buy = price("price_buy")
            val sell = price("price_sell")
            if (buy == 0L && sell == 0L) return null
            // A full receiving shop has no demand. scu_sell is its estimated
            // capacity, not the space available for a new shipment.
            val sizes =
                source
                    .optString("container_sizes")
                    .split(',')
                    .mapNotNull { it.trim().toIntOrNull() }
                    .filter { it in 1..32 }
                    .distinct()
                    .sorted()
            val available = volume("scu_buy")
            val capacity = volume("scu_sell")
            val stock = volume("scu_sell_stock")
            // Some reports contain all size labels concatenated as a count.
            fun clear(value: Int) = value < 10000 || value.toString() != sizes.joinToString("")
            val supplyKnown =
                source.optInt("status_buy") in 1..7 &&
                    clear(available) &&
                    source.number("scu_buy") != null
            val roomKnown =
                source.optInt("status_sell") == 7 ||
                    (source.optInt("status_sell") in 1..6 &&
                        capacity > 0 &&
                        clear(stock) &&
                        source.number("scu_sell_stock") != null)
            val supply = if (supplyKnown && source.optInt("status_buy") in 2..7) available else 0
            val room =
                if (roomKnown && source.optInt("status_sell") in 1..6)
                    (capacity - stock).coerceAtLeast(0)
                else 0
            return MarketQuote(
                item,
                port,
                buy,
                sell,
                supply,
                room,
                date,
                sizes,
                supplyKnown,
                roomKnown,
            )
        }
    }
}

internal data class CargoRun(
    val from: MarketQuote,
    val to: MarketQuote,
    val quantity: Int,
    val boxes: Map<Int, Int> = emptyMap(),
) {
    val outlay
        get() = from.buy * quantity

    val profit
        get() = (to.sell - from.buy) * quantity

    val oldest
        get() = minOf(from.date, to.date)
}

internal data class CargoSelection(
    val capacity: Int,
    val budget: Long? = null,
    val start: Int? = null,
    val end: Int? = null,
    val cargo: Int? = null,
    val legal: Boolean = true,
    val local: Boolean = false,
    val minimumDate: Long = 0,
    val sort: String = "profit",
    val query: String = "",
    val maxBox: Int = 32,
    val originSystem: String? = null,
    val destinationSystem: String? = null,
)

/**
 * Fill the hold using sizes that both ports accept. The fewest-box plan for 48 SCU with [24,32] is
 * two 24s. Greedy division would wrongly stop at 32. Beyond M*M, an optimum must contain a box of
 * the largest size M, since a sequence of M smaller boxes has a non-empty subsequence divisible by
 * M.
 */
internal class BoxPlan(private val sizes: List<Int>) {
    private val maximum = sizes.maxOrNull() ?: 0
    private val bound = maximum * maximum
    private val costs = IntArray(bound + 1) { if (it == 0) 0 else bound + 1 }
    private val pick = IntArray(bound + 1)

    init {
        require(sizes.all { it in 1..32 })
        for (i in 1..bound) for (box in sizes) {
            if (box <= i && costs[i - box] + 1 < costs[i]) {
                costs[i] = costs[i - box] + 1
                pick[i] = box
            }
        }
    }

    fun fill(limit: Int): Map<Int, Int> {
        if (maximum == 0 || limit <= 0) return emptyMap()
        val boxes = linkedMapOf<Int, Int>()
        val bulk = if (limit > bound) (limit - bound + maximum - 1) / maximum else 0
        if (bulk > 0) boxes[maximum] = bulk
        var units = limit - bulk * maximum
        while (units > 0 && pick[units] == 0) --units
        while (units > 0) {
            val size = pick[units]
            boxes[size] = (boxes[size] ?: 0) + 1
            units -= size
        }
        return boxes
    }
}

internal class PriceBook(val quotes: List<MarketQuote>) {
    val listings = quotes.groupBy { it.cargo.id }
    val latest = quotes.maxOfOrNull { it.date } ?: 0L
    private val pairs by lazy {
        buildList {
            for (group in listings.values) {
                val destinations = group.filter { it.sell > 0 && it.room > 0 }
                for (seller in group) {
                    if (seller.buy <= 0 || seller.supply <= 0) continue
                    for (buyer in destinations) {
                        if (buyer.port.id != seller.port.id && buyer.sell > seller.buy)
                            add(seller to buyer)
                    }
                }
            }
        }
    }

    fun trips(params: CargoSelection): List<CargoRun> {
        if (params.capacity !in 1..100000 || (params.budget ?: 1L) <= 0) return emptyList()
        val words =
            params.query.trim().split(Regex("\\s+")).map(::searchFold).filter(String::isNotEmpty)
        val plans = mutableMapOf<List<Int>, BoxPlan>()
        val manifests = mutableMapOf<Pair<List<Int>, Int>, Map<Int, Int>>()
        val matches = pairs.mapNotNull { (from, to) ->
            if (
                (params.start != null && params.start != from.port.id) ||
                    (params.end != null && params.end != to.port.id) ||
                    (params.cargo != null && params.cargo != from.cargo.id) ||
                    (params.legal && from.cargo.restricted) ||
                    (params.originSystem != null && from.port.system != params.originSystem) ||
                    (params.destinationSystem != null &&
                        to.port.system != params.destinationSystem) ||
                    (params.local && from.port.system != to.port.system) ||
                    minOf(from.date, to.date) < params.minimumDate ||
                    !words.all {
                        it in from.cargo.search || it in from.port.search || it in to.port.search
                    }
            )
                return@mapNotNull null
            val limit =
                params.budget?.let { minOf(it / from.buy, params.capacity.toLong()).toInt() }
                    ?: params.capacity
            val amount = minOf(limit, from.supply, to.room)
            if (amount <= 0) return@mapNotNull null
            val maxBox = minOf(params.maxBox, from.port.box ?: 32, to.port.box ?: 32)
            val sizes =
                from.containers.filter {
                    it <= maxBox && (to.containers.isEmpty() || it in to.containers)
                }
            if (sizes.isEmpty()) return@mapNotNull null
            val boxes =
                manifests.getOrPut(sizes to amount) {
                    plans.getOrPut(sizes) { BoxPlan(sizes) }.fill(amount)
                }
            if (boxes.isEmpty()) return@mapNotNull null
            CargoRun(from, to, boxes.entries.sumOf { it.key * it.value }, boxes)
        }
        val sort =
            when (params.sort) {
                "unit" -> compareByDescending<CargoRun> { it.to.sell - it.from.buy }
                "return" -> compareByDescending { it.to.sell.toDouble() / it.from.buy }
                "time" -> compareByDescending { it.oldest }
                else -> compareByDescending { it.profit }
            }
        return matches.sortedWith(
            sort
                .thenByDescending { it.profit }
                .thenByDescending { it.oldest }
                .thenBy { it.from.cargo.id }
                .thenBy { it.from.port.id }
                .thenBy { it.to.port.id }
        )
    }

    companion object {
        fun parse(root: JSONObject, directory: MarketDirectory): PriceBook {
            val rows = root.getJSONArray("data")
            val known = mutableSetOf<Pair<Int, Int>>()
            val quotes = buildList {
                for (i in 0 until rows.length()) {
                    val row = MarketQuote.parse(rows.getJSONObject(i), directory) ?: continue
                    require(known.add(row.cargo.id to row.port.id)) { "交易点报价重复" }
                    add(row)
                }
            }
            return PriceBook(quotes)
        }
    }
}

internal data class GameOffer(
    val uuid: String,
    val type: String,
    val port: TradePort,
    val price: Double,
    val date: Long,
)

internal class OfferBook(offers: List<GameOffer>) {
    val byId =
        offers
            .distinctBy { Triple(it.uuid, it.type, it.port.id) }
            .sortedBy { it.price }
            .groupBy { it.uuid }
    val count = byId.values.sumOf { it.size }

    operator fun get(id: String) = byId[id.lowercase()].orEmpty()

    companion object {
        private val types = setOf("buy", "rent", "item")

        fun parse(root: JSONObject, directory: MarketDirectory): OfferBook {
            require(directory.version == root.getString("version"))
            val input = root.getJSONArray("data")
            return OfferBook(
                buildList {
                    for (i in 0 until input.length()) {
                        val row = input.getJSONArray(i)
                        val port = directory.ports[row.getInt(2)] ?: continue
                        val price = row.getDouble(3)
                        val type = row.getString(1)
                        val date = row.getLong(4)
                        if (type == "item" && !directory.current(row.getString(0), port.id, date))
                            continue
                        if (
                            type in types && price > 0 && price <= 1_000_000_000 && price.isFinite()
                        )
                            add(GameOffer(row.getString(0), type, port, price, date))
                    }
                }
            )
        }
    }
}
