package com.refuge.next.data

import org.json.JSONArray
import org.json.JSONObject

/** initShipUpgrade is the ship dictionary; only filterShips.to authorizes a current sale. */
internal fun currentUpgradeCatalog(dictionary: JSONObject, filtered: JSONObject): JSONObject {
    val ships = dictionary.getJSONObject("data").getJSONArray("ships")
    val targets = filtered.getJSONObject("data").getJSONObject("to").getJSONArray("ships")
    val current = (0 until targets.length()).map { targets.getJSONObject(it) }.associateBy { it.getInt("id") }
    val merged = JSONArray()
    for (index in 0 until ships.length()) {
        val ship = JSONObject(ships.getJSONObject(index).toString())
        ship.remove("owned")
        val live = current[ship.getInt("id")]
        // Retain non-sale ships as possible FROM choices, but strip every historical SKU.
        val details = ship.optJSONArray("skus") ?: JSONArray()
        val byId = (0 until details.length()).map { details.getJSONObject(it) }.associateBy { it.getInt("id") }
        val skus = JSONArray()
        val liveSkus = live?.optJSONArray("skus") ?: JSONArray()
        for (skuIndex in 0 until liveSkus.length()) {
            val fresh = liveSkus.getJSONObject(skuIndex)
            val sku = JSONObject(byId[fresh.getInt("id")]?.toString() ?: "{}")
            fresh.keys().forEach { key -> sku.put(key, fresh.get(key)) }
            skus.put(sku)
        }
        ship.put("skus", skus)
        merged.put(ship)
    }
    val data = JSONObject().put("ships", merged)
    val catalogTerms = upgradePriceTerms(dictionary)
    val saleTerms = upgradePriceTerms(filtered)
    check(catalogTerms != null && catalogTerms == saleTerms) { "RSI 目录计价方式未确认，请刷新" }
    data.put("app", filtered.getJSONObject("data").getJSONObject("app"))
    val sources = filtered.getJSONObject("data").optJSONObject("from")?.optJSONArray("ships")
    return JSONObject().put("data", data).apply { if (sources != null) put("fromIds", JSONArray(sources.objects().map { it.getInt("id") })) }
        .put("currentSaleSchema", 1).put("fetchedAt", System.currentTimeMillis())
}

/** Sale prices and stock are a dated, account-scoped estimate, never a checkout quote. */
internal fun plannerMarket(catalog: JSONObject?, buybacks: List<BuybackItem>?): PlannerMarket {
    val terms = catalog?.let(::upgradePriceTerms)
    val rows = catalog?.takeIf { it.optInt("currentSaleSchema") == 1 && terms?.currencyCode == "USD" && !terms.isTaxInclusive }
        ?.optJSONObject("data")?.optJSONArray("ships")
    val unverifiedTargets = mutableSetOf<String>()
    val prices = rows?.let {
        buildMap<String, List<Int>> {
            for (i in 0 until rows.length()) {
                val ship = rows.getJSONObject(i)
                val skus = ship.optJSONArray("skus") ?: continue
                put(ship.getInt("id").toString(), buildList {
                    for (j in 0 until skus.length()) {
                        val sku = skus.getJSONObject(j)
                        val id = ship.getInt("id").toString()
                        val price = sku.optInt("price")
                        val stock = sku.opt("availableStock") as? Number
                        if (sku.opt("available") == false ||
                            (sku.opt("unlimitedStock") == false && stock != null && stock.toInt() <= 0)) continue
                        if (price > 0 && sku.opt("available") == true &&
                            (sku.opt("unlimitedStock") == true || (stock?.toInt() ?: 0) > 0)) add(price)
                        else unverifiedTargets += id
                    }
                })
            }
        }
    }
    val byPair = buybacks.orEmpty().filter { it.isUpgrade && it.fromShipId > 0 && it.toShipId > 0 }
        .groupBy { it.fromShipId.toString() to it.toShipId.toString() }
    val copies = byPair.mapValues { (_, rows) ->
        // RSI can supply only the upgrade endpoints and SKU for a buyback.
        // Account for unidentified copies in a stack without inventing pledge IDs.
        val knownIds = mutableSetOf<Long>()
        val unidentified = rows.sumOf { row ->
            val ids = row.idList.ifEmpty { listOf(row.id) }.filter { it > 0 }.distinct()
            knownIds.addAll(ids)
            if (ids.isEmpty()) row.quantity.coerceAtLeast(0) else 0
        }
        knownIds.size + unidentified
    }
    val buybackPrices = byPair.mapNotNull { (pair, entries) ->
        // Even a saved buyback amount is indicative until RSI issues a fresh quote.
        entries.mapNotNull { parseUpgradeUsdCents(it.price) }.filter { it > 0 }.minOrNull()?.let { pair to it }
    }.toMap()
    return PlannerMarket(prices, copies, buybacks != null, buybackPrices, unverifiedTargets)
}

/** RSI's filtered to(from: shipId) prices are upgrade amounts for that specific origin. */
internal data class SourceUpgradeOffers(
    val terms: UpgradePriceTerms,
    val byTarget: Map<Int, Map<Int, Int>>,
    val uncertain: Set<Int>,
    val cashOnly: Map<Int,Boolean> = emptyMap(),
)

internal fun sourceUpgradeOffers(response: JSONObject): SourceUpgradeOffers {
    val terms = upgradePriceTerms(response) ?: error("RSI 未确认报价币种")
    val rows = response.getJSONObject("data").getJSONObject("to").getJSONArray("ships").objects()
    val uncertain = mutableSetOf<Int>()
    val offers = rows.associate { ship ->
        val target = ship.getInt("id")
        target to buildMap<Int,Int> {
            val skus = ship.optJSONArray("skus")
            if (skus == null) uncertain += target
            for (sku in skus.objects()) {
                val stock = sku.number("availableStock")
                if (sku.opt("available") == false || (sku.opt("unlimitedStock") == false && stock != null && stock <= 0)) continue
                val price = sku.number("upgradePrice")
                val id = sku.optInt("id")
                if (sku.opt("available") == true && (sku.opt("unlimitedStock") == true || (stock ?: 0.0) > 0) &&
                    price != null && price > 0 && price == price.toInt().toDouble() && id > 0) put(id, price.toInt())
                else uncertain += target
            }
        }
    }
    val cashOnly = buildMap<Int,Boolean> {
        for (ship in rows) {
            val id = ship.getInt("id")
            val valid = offers[id] ?: continue
            val best = valid.values.minOrNull() ?: continue
            val titles = ship.optJSONArray("skus").objects().filter { valid[it.optInt("id")]==best }.map { it.optString("title") }
            when {
                titles.any { it.contains("standard",true) && !it.contains("warbond",true) } -> put(id,false)
                titles.isNotEmpty() && titles.all { it.contains("warbond",true) } -> put(id,true)
            }
        }
    }
    return SourceUpgradeOffers(terms,offers,uncertain,cashOnly)
}
