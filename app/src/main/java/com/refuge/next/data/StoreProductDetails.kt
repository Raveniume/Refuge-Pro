package com.refuge.next.data

import java.text.Normalizer
import okio.ByteString.Companion.encodeUtf8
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
    // A year-specific insurance sentence can follow a multi-sentence RefugeNext
    // dictionary entry. Match the complete known passage before trying its sentences.
    val sentences = text.split(sentenceBoundary)
    val result = mutableListOf<String>()
    var start = 0
    while (start < sentences.size) {
        var next = start + 1
        var rendered = sentences[start]
        for (end in minOf(start + 10, sentences.size) downTo next) {
            val passage = sentences.subList(start, end).joinToString(" ")
            val found = translate(passage).takeIf { it != passage } ?: descriptionTranslations[passage]
            if (found != null) {
                rendered = found
                next = end
                break
            }
        }
        result += rendered
        start = next
    }
    return result.joinToString(" ")
}

/** The upstream catalog translates excerpt. RSI commonly sends a JSON null for body. */
internal fun storeSkuDescription(sku: JSONObject): String =
    listOf("excerpt", "body").firstNotNullOfOrNull { key ->
        (sku.opt(key) as? String)?.takeIf { storefrontText(it).isNotBlank() }
    }.orEmpty()

internal fun StoreProduct.sourceCopy(): String = storefrontText(description)
    .takeUnless { it.equals(storefrontText(metadata), ignoreCase = true) }.orEmpty()

private val insuranceEdition = Regex("""(?i)\s+[-–—]\s+(\d+)[ -]years?(?: insurance)?$""")
private val shipEdition = Regex("""(?i)\s+[-–—]\s+(?:warbond|standard edition|best in show \d{4} edition|LTI)$""")
private val shipAndPaint = Regex("""(?i)^(.+?)\s+plus\s+(.+?\s+paint)$""")
private val standalonePaint = Regex("""(?i)^(.+?)\s+[-–—]\s+(.+?\s+paint)$""")
private val han = Regex("""\p{IsHan}""")

/** Never find a model merely because its name appears somewhere in a product title. */
internal fun StoreProduct.singleModel(): String? {
    if (isPackage || category !in setOf(StoreCategory.SHIPS, StoreCategory.VEHICLES)) return null
    val name = title.trim().replace(insuranceEdition, "").replace(shipEdition, "").replace(insuranceEdition, "")
    if (shipAndPaint.matches(name) || standalonePaint.matches(name)) return null
    return shipAlias(name).takeIf(String::isNotBlank)
}

internal data class ProductCopy(val text: String, val heading: String = "商品介绍", val originalOffer: String = "")

internal data class PaintIdentity(val model: String, val finish: String, val includedShip: Boolean, val edition: String?)
internal fun StoreProduct.paintIdentity(): PaintIdentity? {
    if (category !in setOf(StoreCategory.SHIPS, StoreCategory.VEHICLES, StoreCategory.PAINTS, StoreCategory.BUNDLES)) return null
    val base = title.trim().replace(insuranceEdition, "")
    val bundle = shipAndPaint.matchEntire(base)
    val match = bundle ?: standalonePaint.matchEntire(base) ?: return null
    return PaintIdentity(match.groupValues[1], match.groupValues[2], bundle != null, insuranceEdition.find(title)?.groupValues?.get(1))
}

internal fun storeProductCopy(item: StoreProduct, reference: ShipReference?, wiki: TerminalItem?,
    translate: (String) -> String, chinese: Boolean, wikiPaint: PaintDescription? = null,
    translatePassage: (String) -> String = translate): ProductCopy {
    val model = item.singleModel()
    val exactMatrix = reference?.takeIf { shipAlias(it.name) == model }
    val raw = item.sourceCopy().ifBlank { exactMatrix?.description.orEmpty() }
    val localized = productDescription(raw, translatePassage, chinese)
    if (localized.isNotEmpty() && (!chinese || han.containsMatchIn(localized))) return ProductCopy(localized)
    val exactWiki = wiki?.takeIf { it.category == TerminalCategory.VEHICLES && shipAlias(it.name) == model }
    if (exactWiki != null) {
        val summary = if (chinese) exactWiki.description.takeIf(han::containsMatchIn) else exactWiki.englishDescription
        if (!summary.isNullOrBlank()) {
            val offer = item.sourceCopy().takeUnless { it.equals(storefrontText(exactWiki.englishDescription.orEmpty()), true) }.orEmpty()
            return ProductCopy(summary, "舰船资料（Wiki）", offer)
        }
    }
    val paint = item.paintIdentity() ?: return ProductCopy(localized)
    val livery = verifiedStorePaint(item) ?: wikiPaint
    if (localized.isNotEmpty() && livery == null) return ProductCopy(localized)
    val ship = if (chinese) translate(paint.model) else paint.model
    val finish = if (chinese) translate(paint.finish) else paint.finish
    val bundleName = if (chinese) {
        val base = item.title.trim().replace(insuranceEdition, "")
        translate(base).takeIf { it != base && han.containsMatchIn(it) } ?: "${ship}与${finish}"
    } else "$ship and $finish"
    val contents = when {
        paint.includedShip && chinese -> "包含${bundleName}。"
        paint.includedShip -> "Includes $bundleName."
        chinese -> "${ship}的${finish}。"
        else -> "$finish for $ship."
    }
    val version = paint.edition?.let { if (chinese) " 商品版本：${it} 年。" else " Edition: $it year." }.orEmpty()
    val note = if (chinese) livery?.chinese else livery?.english
    if (!paint.includedShip && !note.isNullOrBlank()) {
        return ProductCopy(note, "涂装资料", localized)
    }
    return ProductCopy(listOfNotNull(contents + version, note?.takeIf(String::isNotBlank)).joinToString("\n\n"),
        if (note.isNullOrBlank()) "商品内容" else "商品内容与涂装资料", localized)
}

/** The title anchors the SKU; the exact public excerpt protects variant terms when RSI changes an offer. */
internal fun verifiedStoreTranslation(dictionary: JSONObject, item: StoreProduct): String? {
    val row = dictionary.optJSONObject(item.id) ?: return null
    if (item.title.trim() != row.optString("title").trim()) return null
    val current = item.sourceCopy()
    if (current.isBlank()) return null
    val normalized = Normalizer.normalize(current, Normalizer.Form.NFC)
        .replace('’', '\'').replace('‘', '\'').replace(Regex("""[\s\p{Z}]+"""), " ").trim()
    if (normalized.encodeUtf8().sha256().hex() != row.optString("sourceSha256")) return null
    return row.optString("zh_CN").takeIf(String::isNotBlank)
}
