package com.refuge.next.flutter

import com.refuge.next.data.*

/** Purchase/rental information prices a UUID, never a component's combat stats. */
internal class RetailUiBridge(
    private val data: RefugeData,
    private val armory: WeaponViews,
    private val gallery: ShipGallery,
) {
    private val guide = TerminalKnowledgeRepository.shared(data.context)
    private val notes = SupplyNotes(data.context)

    private fun owner() = data.auth.currentAccountSnapshotKey() ?: "public"

    private val market
        get() = data.market

    private data class Product(
        val id: String,
        val name: String,
        val cn: String,
        val item: RetailItem?,
        val wiki: TerminalItem?,
        val search: String,
    ) {
        fun label(zh: Boolean) = if (zh) cn.ifBlank { name } else name

        fun group(zh: Boolean) = item?.section(zh) ?: if (zh) "载具" else "Vehicles"
    }

    private data class Match(val product: Product, val offers: List<GameOffer>, val rank: Int) {
        val buy = offers.firstOrNull { it.type != "rent" }
        val rental = offers.firstOrNull { it.type == "rent" }
        val price = (buy ?: rental)!!.price
    }

    private data class Directory(
        val rows: List<TerminalItem>,
        val labels: Int,
        val entries: Map<String, Product>,
    )

    @Volatile private var snapshot: Directory? = null

    private suspend fun index(): Map<String, Product> {
        // List prices are keyed to UEX items. Only vehicle names need the
        // vehicle catalogue. Defer all other Wiki rows to opening an item.
        data.terminal.awaitCategory(TerminalCategory.VEHICLES)
        val wiki = data.terminal.cachedItems()
        val revision = data.translation.revision
        snapshot
            ?.takeIf { it.rows === wiki && it.labels == revision }
            ?.let {
                return it.entries
            }
        val all = wiki.associateBy { it.id.lowercase() }
        val result = linkedMapOf<String, Product>()
        for ((id, item) in market.retail.items) {
            result[id] = Product(id, item.name, item.chinese, item, all[id], item.search)
        }
        val ships = market.directory.vehicles
        for (key in ships.keys()) {
            val id = ships.getString(key)
            val item =
                all[id]?.takeIf {
                    it.category == TerminalCategory.VEHICLES && !it.isWikeloEdition()
                } ?: continue
            val cn = item.localizedNames(true, data.translation).wikiName(true)
            result[id] =
                Product(
                    id,
                    item.wikiName(false),
                    cn,
                    null,
                    item,
                    listOf(cn, item.name, item.className.orEmpty(), item.manufacturer)
                        .joinToString("\n", transform = ::searchFold),
                )
        }
        snapshot = Directory(wiki, revision, result)
        return result
    }

    private fun Product.summary(zh: Boolean): Args {
        val photo = if (item == null) wiki?.let { gallery.hero(it, preview = true) } else item.image
        return mapOf(
            "id" to id,
            "name" to label(zh),
            "originalName" to name,
            "categoryName" to group(zh),
            "vehicle" to (item == null),
            "imageUrl" to photo,
            "photo" to item?.inventoryPhoto,
            "kind" to "retail",
        )
    }

    suspend fun detail(a: Args, zh: Boolean): Args {
        val id = a.string("id").lowercase()
        val selected = index()[id] ?: error("未找到商品")
        val product =
            if (selected.wiki == null && !id.startsWith("uex-item-")) {
                selected.copy(
                    wiki = data.terminal.awaitCachedItems().firstOrNull { it.id.equals(id, true) }
                )
            } else selected
        val book =
            if (a["refresh"] == true)
                market.checkOffers(
                    a["force"] == true,
                    vehicles = product.item == null,
                    items = product.item != null,
                    itemId = product.item?.id,
                )
            else market.offers()
        return product.summary(zh) +
            mapOf(
                "gameOffers" to book[id].map { it.card(zh) },
                "hero" to (product.item?.photo ?: product.wiki?.let { gallery.hero(it) }),
                "wiki" to
                    product.wiki?.let {
                        mapOf(
                            "id" to it.id,
                            "category" to it.category.name,
                            "name" to it.localizedNames(zh, data.translation).wikiName(zh),
                            "className" to it.className,
                        )
                    },
                "plans" to
                    guide.craftDirectory.products[id].orEmpty().mapNotNull { guid ->
                        val plan =
                            guide.blueprintByGuid(guid, guide.craftDirectory.version)
                                ?: return@mapNotNull null
                        mapOf(
                            "id" to plan.getLong("id").toString(),
                            "name" to armory.blueprintName(plan, zh),
                            "kind" to "blueprints",
                            "photo" to armory.blueprintPhoto(plan),
                            "imageUrl" to plan.optString("thumbnailUrl"),
                        )
                    },
            )
    }

    suspend fun supply(a: Args, zh: Boolean): Args {
        val scope = owner()
        val book = market.offers()
        val products = index()
        val id = a.string("id").lowercase()
        val count = a.int("quantity", 1)
        if (a.string("action") in setOf("include", "set") && count > 0) {
            check(id in products && book[id].any { it.type != "rent" }) { "当前没有购买报价" }
        }
        check(scope == owner()) { "账户已切换" }
        val equipment = a["needs"] as? Map<*, *>
        val list =
            if (equipment != null) {
                // This view is read-only. Never merge a fitting into personal notes.
                SupplyList(
                    equipment.entries.associate { (key, value) ->
                        key.toString() to ((value as Map<*, *>)["quantity"] as Int)
                    }
                )
            } else
                notes.update(scope) { saved ->
                    when (a.string("action")) {
                        "include" -> if (id in saved.counts) saved else saved.set(id, 1)
                        "set" -> saved.set(id, count)
                        "clear" -> SupplyList()
                        else -> saved
                    }
                }
        check(scope == owner()) { "账户已切换" }
        if (a["summary"] == true) return mapOf("counts" to list.counts)
        val systems =
            list.counts.keys
                .flatMap { key -> book[key].filter { it.type != "rent" } }
                .map { it.port.system }
                .filter(String::isNotBlank)
                .distinct()
                .sorted()
        val system = a.string("system")
        val lowest = a["lowest"] == true
        val plan = book.plan(list, system, lowest)
        val other = if (list.counts.size > 1) book.plan(list, system, !lowest) else plan
        fun entry(key: String): Args {
            val product = products[key]
            val component = (equipment?.get(key) as? Map<*, *>)?.get("name")
            val base =
                product?.summary(zh)
                    ?: mapOf(
                        "id" to key,
                        "name" to (component ?: if (zh) "已下架商品" else "Unlisted item"),
                    )
            return base +
                mapOf(
                    "quantity" to list.counts[key],
                    "available" to (product != null && book[key].any { it.type != "rent" }),
                )
        }
        return mapOf(
            "counts" to list.counts,
            "systems" to systems,
            "priced" to plan.lines.size,
            "oldest" to plan.oldest,
            "cost" to plan.total / 100.0,
            "difference" to kotlin.math.abs(plan.total - other.total) / 100.0,
            "missing" to plan.missing.map(::entry),
            "stops" to
                plan.stops.values.map { lines ->
                    val location = lines.first().offer.port
                    mapOf(
                        "name" to (if (zh) location.hubCn else location.hubName),
                        "system" to location.system,
                        "cost" to lines.sumOf { it.subtotal } / 100.0,
                        "stores" to
                            lines
                                .groupBy { it.offer.port.id }
                                .values
                                .map { group ->
                                    val port = group.first().offer.port
                                    port.card(zh) +
                                        mapOf(
                                            "lines" to
                                                group.map { line ->
                                                    entry(line.offer.uuid) +
                                                        mapOf(
                                                            "cost" to line.subtotal / 100.0,
                                                            "price" to line.offer.price,
                                                            "date" to line.offer.date,
                                                        )
                                                }
                                        )
                                },
                    )
                },
        )
    }

    suspend fun catalog(a: Args, zh: Boolean): Args {
        val products = index()
        val book = market.offers()
        val filter =
            StockSearch(
                a.terms(),
                a.string("category"),
                a.string("station"),
                a.string("system"),
                a.string("sort"),
                a["rent"] == true,
            )
        val typed = filter.terms.joinToString("")
        val all =
            book.byId.mapNotNull { (key, quotes) ->
                val product = products[key] ?: return@mapNotNull null
                if (
                    filter.category.isNotEmpty() &&
                        filter.category != (product.item?.code ?: 0).toString()
                )
                    return@mapNotNull null
                val matching = filter.matching(quotes, product.search)
                if (matching.isEmpty()) return@mapNotNull null
                val rank =
                    when {
                        typed.isEmpty() -> 0
                        searchFold(product.name) == typed || searchFold(product.cn) == typed -> 0
                        filter.terms.all { it in product.search } -> 1
                        else -> 2
                    }
                Match(product, matching, rank)
            }
        val sort =
            when (filter.sort) {
                "price" -> compareBy<Match> { it.price }
                "priceDesc" -> compareByDescending { it.price }
                else ->
                    compareBy {
                        if (typed.isEmpty()) it.product.item?.code ?: 0
                        else if (it.product.item?.code == 17) 2
                        else if (it.product.item?.code == 18) 0 else 1
                    }
            }
        val ordered =
            all.sortedWith(
                (if (filter.sort.isNotBlank()) sort
                    else
                        compareBy<Match> { it.rank }
                            .then(sort)
                            .thenBy {
                                // Standard models before named finishes for a short code.
                                typed.isNotEmpty() &&
                                    it.product.name.any { mark -> mark == '"' || mark == '“' }
                            })
                    .thenBy { it.product.name }
                    .thenBy { it.product.id }
            )
        val station = market.directory.ports[filter.station.toIntOrNull()]
        val systems =
            book.byId.values
                .asSequence()
                .flatten()
                .map { it.port.system }
                .distinct()
                .sorted()
                .toList()
        return mapOf(
            "total" to ordered.size,
            "counts" to notes.update(owner()).counts,
            "stationName" to station?.label(zh),
            "systems" to systems,
            "groups" to
                (listOf(option("0", if (zh) "载具" else "Vehicles")) +
                    market.retail.categories.map { option(it.code.toString(), it.section(zh)) }),
            "rows" to
                ordered.page(a).map { result ->
                    val quote = result.buy ?: result.rental!!
                    result.product.summary(zh) +
                        mapOf(
                            "price" to result.price,
                            "rentOnly" to (result.buy == null),
                            "rent" to result.rental?.price,
                            "places" to result.offers.distinctBy { it.port.id }.size,
                            "port" to quote.port.label(zh),
                            "location" to quote.port.region(zh),
                            "date" to quote.date,
                        )
                },
        )
    }
}
