package com.refuge.next.data

import org.json.JSONObject

/** Localized price can be another currency; the store displays RSI's native USD amount. */
internal fun nativeStorePriceCents(product: JSONObject): Int {
    val price = product.optJSONObject("nativePrice") ?: return 0
    val original = price.optInt("amount", 0).coerceAtLeast(0)
    return price.optInt("discounted", -1).takeIf { it in 0 until original } ?: original
}
