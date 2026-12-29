package com.refuge.next.data

import android.content.Context
import kotlin.math.roundToLong
import org.json.JSONArray
import org.json.JSONException

/** In-game shopping notes. No RSI SKUs or checkout actions belong here. */
internal data class SupplyList(val counts: Map<String, Int> = emptyMap()) {
    fun set(id: String, count: Int): SupplyList {
        require(id.isNotBlank() && id.length <= 100)
        require(count in 0..999)
        check(count == 0 || id in counts || counts.size < 60) { "清单最多可放 60 种商品" }
        return SupplyList(if (count == 0) counts - id else counts + (id to count))
    }

    fun encode() = JSONArray(counts.map { (key, n) -> JSONArray(listOf(key, n)) }).toString()

    companion object {
        fun decode(raw: String?): SupplyList {
            if (raw.isNullOrBlank()) return SupplyList()
            return try {
                val values = JSONArray(raw)
                val items = linkedMapOf<String, Int>()
                for (i in 0 until minOf(60, values.length())) {
                    val pair = values.optJSONArray(i) ?: continue
                    val id = pair.optString(0)
                    val count = pair.optInt(1)
                    if (id.isNotBlank() && id.length <= 100 && count in 1..999) items[id] = count
                }
                SupplyList(items)
            } catch (_: JSONException) {
                SupplyList()
            }
        }
    }
}

internal class SupplyNotes(context: Context) {
    private val store = context.getSharedPreferences("in-game-shopping", Context.MODE_PRIVATE)

    fun update(owner: String, change: (SupplyList) -> SupplyList = { it }): SupplyList =
        synchronized(store) {
            val before = SupplyList.decode(store.getString(owner, null))
            val after = change(before)
            if (after != before)
                check(store.edit().putString(owner, after.encode()).commit()) { "保存失败，请重试" }
            after
        }
}

internal data class SupplyLine(val offer: GameOffer, val quantity: Int) {
    val subtotal = (offer.price * 100).roundToLong() * quantity
}

internal data class SupplyPlan(val lines: List<SupplyLine>, val missing: Set<String>) {
    val total = lines.sumOf { it.subtotal }
    val stops = lines.groupBy { it.offer.port.hub }
    val oldest = lines.minOfOrNull { it.offer.date }
}

/**
 * Compare complete Erkul assemblies, including the children of a newly installed rack. Reusing an
 * item in another socket consumes no new stock.
 */
internal data class FittingNeed(val id: String, val item: org.json.JSONObject, val quantity: Int)

internal fun fittingNeeds(stock: List<ErkulSlot>, fitted: List<ErkulSlot>): List<FittingNeed> {
    fun parts(slots: List<ErkulSlot>) =
        slots
            .asSequence()
            .filter(::erkulSlotCanEdit)
            .mapNotNull { it.item }
            .mapNotNull { item ->
                val uid =
                    (item.opt("ref") as? String)?.lowercase()?.takeIf { it.isNotBlank() }
                        ?: (item.opt("className") as? String)
                            ?.lowercase()
                            ?.takeIf { it.isNotBlank() }
                            ?.let { "erkul/$it" }
                uid?.let { it to item }
            }
            .toList()
    val existing = parts(stock).groupingBy { it.first }.eachCount()
    return parts(fitted).groupBy({ it.first }, { it.second }).mapNotNull { (id, items) ->
        val delta = items.size - existing.getOrDefault(id, 0)
        if (delta <= 0) null else FittingNeed(id, items.first(), delta)
    }
}

private typealias Stop = Map<String, SupplyLine>

private val byCost =
    compareBy<SupplyLine> { it.subtotal }
        .thenByDescending { it.offer.date }
        .thenBy { it.offer.port.id }

/**
 * Compare all one-stop and two-stop plans before extending a larger trip by coverage. Stops are
 * real space stations / cities / outposts, never planets. This is a procurement plan, not a
 * shortest-path or fuel cost estimate.
 */
internal fun OfferBook.plan(list: SupplyList, system: String, lowestPrice: Boolean): SupplyPlan {
    val missing = linkedSetOf<String>()
    val shops = sortedMapOf<String, MutableMap<String, SupplyLine>>()
    for ((id, quantity) in list.counts) {
        var active = false
        for (quote in this[id]) {
            if (quote.type == "rent" || (system.isNotBlank() && system != quote.port.system))
                continue
            active = true
            val stock = shops.getOrPut(quote.port.hub) { mutableMapOf() }
            val line = SupplyLine(quote, quantity)
            val old = stock[id]
            if (old == null || byCost.compare(line, old) < 0) stock[id] = line
        }
        if (!active) missing.add(id)
    }
    val desired = list.counts.keys - missing
    if (desired.isEmpty()) return SupplyPlan(emptyList(), missing)
    val stops = shops.values.toList()
    // Choose prices only from the selected stops. Break price ties in favour
    // of a stop already needed for several other products.
    fun combine(selection: List<Stop>): List<SupplyLine> {
        val best = desired.associateWith { id ->
            selection.mapNotNull { it[id] }.minOfOrNull { it.subtotal }
        }
        val preferred = selection.sortedByDescending { shop ->
            shop.count { (id, line) -> line.subtotal == best[id] }
        }
        return desired.mapNotNull { id ->
            preferred.firstNotNullOfOrNull { shop -> shop[id]?.takeIf { it.subtotal == best[id] } }
        }
    }
    if (lowestPrice) return SupplyPlan(combine(stops), missing)
    val single =
        stops
            .filter { it.size == desired.size }
            .minByOrNull { it.values.sumOf(SupplyLine::subtotal) }
    if (single != null) return SupplyPlan(combine(listOf(single)), missing)

    var bestCost = Long.MAX_VALUE
    var pair: List<Stop>? = null
    for (i in stops.indices) for (j in i + 1 until stops.size) {
        val a = stops[i]
        val b = stops[j]
        if (a.size + b.size < desired.size) continue
        var sum = 0L
        for (id in desired) {
            val value = minOf(a[id]?.subtotal ?: Long.MAX_VALUE, b[id]?.subtotal ?: Long.MAX_VALUE)
            if (value == Long.MAX_VALUE) {
                sum = Long.MAX_VALUE
                break
            }
            sum += value
        }
        if (sum < bestCost) {
            pair = listOf(a, b)
            bestCost = sum
        }
    }
    if (pair != null) return SupplyPlan(combine(pair), missing)
    val remaining = desired.toMutableSet()
    val chosen = mutableListOf<Stop>()
    while (remaining.isNotEmpty()) {
        val pick =
            stops.minWith(
                compareByDescending<Stop> { shop -> remaining.count { it in shop } }
                    .thenBy { shop -> remaining.sumOf { shop[it]?.subtotal ?: 0 } }
            )
        check(remaining.removeAll(pick.keys))
        chosen.add(pick)
    }
    return SupplyPlan(combine(chosen), missing)
}
