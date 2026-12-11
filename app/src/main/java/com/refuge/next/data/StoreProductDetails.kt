package com.refuge.next.data

import org.json.JSONObject

/** Only offer the upgrade for an exact, unambiguous model in the current account's sale catalogue. */
internal fun productUpgradeTarget(model: String, catalog: JSONObject?): Int? {
    if (catalog?.optInt("currentSaleSchema") != 1) return null
    val ships = catalog.optJSONObject("data")?.optJSONArray("ships") ?: return null
    val key = shipAlias(model)
    if (key.isEmpty()) return null
    val matches = (0 until ships.length()).mapNotNull(ships::optJSONObject)
        .filter { shipAlias(it.optString("name")) == key }
    val ship = matches.singleOrNull() ?: return null
    val skus = ship.optJSONArray("skus") ?: return null
    if ((0 until skus.length()).mapNotNull(skus::optJSONObject).none {
        it.optInt("id") > 0 && it.optInt("price") > 0 && it.optBoolean("available") &&
            (it.optBoolean("unlimitedStock") || it.optInt("availableStock") > 0)
    }) return null
    return ship.optInt("id").takeIf { it > 0 }
}

private val productEmphasis = Regex("""(?<![\p{L}\d*])(\*{1,2})(?=\S)([^*]+?)(?<=\S)\1(?![\p{L}\d*])""")
private val sentenceBoundary = Regex("""(?<=[.!?])\s+(?=[A-Z])""")
private val descriptionTranslations = mapOf(
    "Initially designed as a frontline carrier for the military, the Avenger Stalker took a different path, ultimately having a long and storied career as the standard patrol craft of the UEE Advocacy." to
        "复仇者追猎型最初是为军方设计的前线运载舰，后来成为 UEE 执法部门的标准巡逻舰，并长期服役。",
    "Utilizing its cargo hold for prisoner transport, the Avenger features a sturdy, reliable hull and the capacity for larger-than-expected engine mounts." to
        "它的货舱可用于押送囚犯。船体坚固可靠，并为较大型引擎留有安装空间。",
    "This is the standard Avenger chassis with the Stalker Prisoner Transport module pre-installed." to
        "该舰采用标准复仇者船体，出厂时已安装追猎型囚犯运输模块。",
)

internal fun productDescription(raw: String, translate: (String) -> String, chinese: Boolean): String {
    val text = storefrontText(raw).replace(productEmphasis) { it.groupValues[2] }
    if (!chinese || text.isBlank()) return text
    val translated = translate(text)
    if (translated != text) return translated
    return text.split(sentenceBoundary).joinToString(" ") { sentence ->
        val lookup = translate(sentence)
        if (lookup == sentence) descriptionTranslations[sentence] ?: sentence else lookup
    }
}
