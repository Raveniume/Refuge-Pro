package com.refuge.next.data

import java.text.Normalizer
import java.util.Locale
import org.json.JSONObject

internal data class PaintDescription(val chinese: String, val english: String)
private data class VerifiedPaint(val title: String, val copy: PaintDescription)

// SKU and full RSI title must both match. Notes summarize the corresponding
// bilingual /api/v2/items/{uuid} record; similarly named paints on other hulls differ.
private val paintSamples = mapOf(
    // https://api.star-citizen.wiki/api/v2/items/586ab8b3-755e-4731-8ea1-786683b0e167
    "19903" to VerifiedPaint("Hyūn plus Hyaotan Paint",
        PaintDescription("霄天涂装以浅灰色为底，饰有深灰色波纹和蓝色灯光。",
            "The Hyaotan finish pairs a light grey base with dark grey waves and blue lighting.")),
    // https://api.star-citizen.wiki/api/v2/items/9d973c41-017c-41d0-87ff-5f867d29592b
    "19754" to VerifiedPaint("Marauder plus Aquamarine Paint",
        PaintDescription("劫掠者的海蓝涂装采用青绿色金属底色，配有黄色细节。",
            "The Marauder’s Aquamarine finish has a metallic teal base with yellow accents.")),
    // https://api.star-citizen.wiki/api/v2/items/44fcb35f-86d3-4895-b67f-874dc5f959cb
    "19850" to VerifiedPaint("Galaxy Complete plus Magnitude Paint - 2 Year",
        PaintDescription("银河的星等涂装在黑色底漆上铺设蓝色装甲，并以橙色点缀。",
            "The Galaxy’s Magnitude finish layers blue armor and orange accents over a black base.")),
    // https://api.star-citizen.wiki/api/v2/items/4bd11d40-f5e8-4cee-9e6e-1932f507cc00
    "19631" to VerifiedPaint("Sabre - Blue Steel Paint",
        PaintDescription("军刀的蓝钢涂装将深色抛光金属与亮蓝色高光相配。",
            "The Sabre’s Blue Steel finish combines polished dark metal with bright blue highlights.")),
)

internal fun verifiedStorePaint(item: StoreProduct): PaintDescription? =
    paintSamples[item.id]?.takeIf { it.title == item.title }?.copy

internal fun PaintIdentity.wikiPaintName(): String =
    Normalizer.normalize(model + " " + finish.dropLast(5).trimEnd() + " Livery", Normalizer.Form.NFD)
        .replace(Regex("""\p{M}+"""), "").trim()

internal fun PaintIdentity.matchWikiPaint(response: JSONObject): PaintDescription? {
    if ((response.optJSONObject("meta")?.optInt("last_page", 1) ?: 1) > 1) return null
    val expected = wikiPaintName()
    val row = response.objects("data").filter {
        it.optString("type").equals("Paints", true) && it.optString("class_name").startsWith("Paint_", true) &&
            it.optString("name").equals(expected, true) && it.optString("uuid").isNotBlank()
    }.distinctBy { it.optString("uuid").lowercase(Locale.ROOT) }.singleOrNull() ?: return null
    val body = row.optJSONObject("description") ?: return null
    return PaintDescription(storefrontText(body.optString("zh_CN")), storefrontText(body.optString("en_EN")))
}
