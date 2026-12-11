package com.refuge.next.data

import org.json.JSONArray
import org.json.JSONObject

data class CatalogCartOffer(
    val account: String,
    val sku: String,
    val title: String,
    val unitUsdCents: Int,
    val minimum: Int,
    val maximumToAdd: Int,
    val inCart: Int,
    val needsCartReview: Boolean = false,
    val isWarbond: Boolean = false,
    val stockLimited: Boolean = false,
    val availableNow: Boolean = false,
    val creditWave: Boolean = false,
)

interface CatalogCartGateway {
    fun catalogCartAccount(): String?
    suspend fun catalogCartOffer(account: String, sku: String): CatalogCartOffer
    suspend fun addCatalogSku(offer: CatalogCartOffer, quantity: Int): UpgradeActionResult
    suspend fun acknowledgeCatalogCartReview(account: String, sku: String)
}

internal const val catalogCartOfferQuery = """
    query CatalogPurchaseAvailability(${'$'}query: SearchQuery!) {
      account { isAnonymous ... on RsiAuthenticatedAccount { email } }
      store(name: "pledge") {
        search(query: ${'$'}query) { resources {
          __typename id title nativePrice { amount discounted }
          stock { unlimited available backOrder }
          ... on TySku { minQty maxQty isWarbond }
        } }
        cart { lineItems { skuId qty } }
      }
    }
"""

internal const val catalogCartAddMutation = """
    mutation AddCartItemMutation(${'$'}skuId: ID!, ${'$'}qty: Int!) {
      store(name: "pledge") { cart { mutations { add(skuId: ${'$'}skuId, qty: ${'$'}qty) } } }
    }
"""

internal fun catalogCartVariables(sku: String): JSONObject {
    require(sku.toLongOrNull()?.let { it > 0 } == true) { "商品没有有效的 RSI SKU，请刷新商店" }
    return JSONObject().put("query", JSONObject().put("skus", JSONObject().put("ids", JSONArray().put(sku))))
}

internal fun parseCatalogCartOffer(response: JSONObject, account: String, sku: String): CatalogCartOffer {
    check((response.optJSONArray("errors")?.length() ?: 0) == 0) { "RSI 无法提供商品报价" }
    val data = response.getJSONObject("data")
    check(data.optJSONObject("account")?.opt("isAnonymous") == false) { "请重新登录 RSI 后查看购物车" }
    val store = data.getJSONObject("store")
    val rows = store.getJSONObject("search").getJSONArray("resources")
    val item = (0 until rows.length()).map { rows.getJSONObject(it) }.singleOrNull {
        it.optString("id") == sku && it.optString("__typename") == "TySku"
    } ?: error("该商品当前没有可直接加入购物车的 SKU")
    val price = item.getJSONObject("nativePrice")
    val original = price.getInt("amount")
    check(original >= 0) { "官网未提供有效美元价格" }
    val cents = nativeStorePriceCents(item)
    val stock = item.getJSONObject("stock")
    val available = when {
        stock.opt("available") is Boolean -> stock.getBoolean("available") || stock.optBoolean("backOrder")
        stock.optBoolean("unlimited") -> true
        else -> stock.optBoolean("backOrder")
    }
    val minimum = if (item.isNull("minQty")) 1 else item.getInt("minQty")
    val maximum = if (item.isNull("maxQty")) 5 else item.getInt("maxQty")
    check(minimum >= 1 && maximum >= minimum) { "该商品当前不可购买" }
    val lines = store.getJSONObject("cart").getJSONArray("lineItems")
    var inCart = 0
    for (i in 0 until lines.length()) {
        val line = lines.getJSONObject(i)
        if (line.optString("skuId") == sku) {
            val qty = line.getInt("qty")
            check(qty >= 0) { "购物车数量无效，请在官网核对" }
            inCart = Math.addExact(inCart, qty)
        }
    }
    val remaining = if (available) (maximum - inCart).coerceIn(0, maxOf(5, minimum)) else 0
    return CatalogCartOffer(account, sku, item.getString("title"), cents, minimum, remaining, inCart,
        isWarbond = item.optBoolean("isWarbond"), stockLimited = stock.opt("unlimited") == false,
        availableNow = stock.opt("available") == true)
}

internal fun validateCatalogCartAdd(confirmed: CatalogCartOffer, current: CatalogCartOffer, quantity: Int) {
    check(confirmed.account == current.account && confirmed.sku == current.sku) { "账户或 SKU 已变更，请重新确认" }
    if (confirmed.creditWave) {
        check(current.stockLimited && !current.isWarbond && current.availableNow && quantity == 1) { "该普通版当前没有可购库存" }
        check(current.inCart == 0) { "该舰船已在官网购物车" }
    }
    check(confirmed.isWarbond == current.isWarbond) { "商品版本已变更，请重新确认" }
    check(confirmed.unitUsdCents == current.unitUsdCents) { "商品价格已变更，请更新报价并重新确认" }
    check(quantity in confirmed.minimum..confirmed.maximumToAdd && quantity in current.minimum..current.maximumToAdd) {
        "可购数量已变化，请更新报价并重新确认"
    }
}

internal fun catalogCartAcknowledgement(response: JSONObject): Boolean {
    val added = response.optJSONObject("data")?.optJSONObject("store")?.optJSONObject("cart")
        ?.optJSONObject("mutations")?.opt("add")
    if (added == false) return false
    check(added == true && (response.optJSONArray("errors")?.length() ?: 0) == 0) { "官网未返回明确的购物车结果" }
    return true
}
