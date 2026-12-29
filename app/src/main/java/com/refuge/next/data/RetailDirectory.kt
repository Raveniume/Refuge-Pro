package com.refuge.next.data

import org.json.JSONObject

internal data class RetailItem(
    val id: String,
    val name: String,
    val chinese: String,
    val code: Int,
    val category: String,
    val categoryZh: String,
    val thumbnail: String,
    val sourceId: Int,
    val inventoryPhoto: String?,
) {
    val search =
        listOf(name, chinese, category, categoryZh, thumbnail)
            .joinToString("\n", transform = ::searchFold)
    val image =
        thumbnail
            .takeIf { it.matches(keyPattern) }
            ?.let { "https://loot-verse.com/thumbs/small/$it.webp" }
    val photo = thumbnail.takeIf { image != null }?.let { "https://loot-verse.com/thumbs/$it.webp" }

    fun label(zh: Boolean) = if (zh) chinese.ifBlank { name } else name

    fun section(zh: Boolean) = if (zh) categoryZh else category

    companion object {
        private val keyPattern = Regex("[a-z0-9_-]+")
    }
}

internal class RetailDirectory(input: JSONObject, version: String) {
    init {
        require(input.getString("version") == version)
    }

    val items: Map<String, RetailItem> = run {
        val products = input.getJSONObject("items")
        val groups = input.getJSONObject("categories")
        products.keys().asSequence().associateWith { key ->
            val src = products.getJSONArray(key)
            val category = groups.getJSONArray(src.getInt(2).toString())
            RetailItem(
                key,
                src.getString(0),
                src.getString(1),
                src.getInt(2),
                category.getString(0),
                category.getString(1),
                src.getString(3),
                src.getInt(4),
                src.opt(5) as? String,
            )
        }
    }

    val bySourceId = items.values.associateBy { it.sourceId }
    val byClass = items.values.filter { it.thumbnail.isNotEmpty() }.associateBy { it.thumbnail }
    val categories = items.values.distinctBy { it.code }.sortedBy { it.code }
}

internal data class StockSearch(
    val terms: List<String>,
    val category: String,
    val station: String,
    val system: String,
    val sort: String,
    val rentals: Boolean,
) {
    fun matches(quote: GameOffer) =
        (!rentals || quote.type == "rent") &&
            (system.isBlank() || quote.port.system == system) &&
            (station.isBlank() || quote.port.id.toString() == station)

    fun matching(list: List<GameOffer>, search: String): List<GameOffer> {
        val other = terms.filterNot { it in search }
        return list.filter { matches(it) && other.all { term -> term in it.port.search } }
    }
}
