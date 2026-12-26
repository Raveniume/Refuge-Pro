package com.refuge.next.data

import kotlinx.coroutines.delay
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

enum class StoreCategory(val label: String) {
    SHIPS("舰船"),
    PAINTS("涂装"),
    GEAR("装备"),
    PACKAGES("游戏包"),
    VEHICLES("载具"),
    BUNDLES("组合包"),
    SUBSCRIPTIONS("订阅"),
}

// A store search is scoped to parent product IDs. Tags describe promotions or
// extras (e.g. Bonus Gear); they are never the type of the product for sale.
internal fun storeCategory(productId: String?, subtitle: String, fallback: StoreCategory): StoreCategory =
    when (productId) {
        "72" -> StoreCategory.SHIPS
        "268" -> StoreCategory.PAINTS
        "289", "3", "41", "60", "67" -> StoreCategory.GEAR
        "45", "9" -> StoreCategory.PACKAGES
        "270", "46" -> StoreCategory.BUNDLES
        "65" -> StoreCategory.SUBSCRIPTIONS
        else -> when (subtitle.trim().lowercase(java.util.Locale.ROOT)) {
            "standalone ships" -> StoreCategory.SHIPS
            "paints" -> StoreCategory.PAINTS
            "gear" -> StoreCategory.GEAR
            "package", "game packages" -> StoreCategory.PACKAGES
            "packs" -> StoreCategory.BUNDLES
            "vehicles" -> StoreCategory.VEHICLES
            else -> fallback
        }
    }

data class StoreProduct(
    val id: String,
    val title: String,
    val category: StoreCategory,
    val metadata: String,
    val priceCents: Int,
    val imageUrl: String,
    val description: String,
    val isWarbond: Boolean = false,
    val isPackage: Boolean = false,
    val stockLimited: Boolean = false,
    val available: Boolean = false,
    val heroImageUrl: String? = null,
    val isVip: Boolean = false,
    val tags: List<String> = emptyList(),
) {
    val priceLabel: String
        get() = if (priceCents % 100 == 0) {
            "$${priceCents / 100}"
        } else {
            "$${"%.2f".format(priceCents / 100.0)}"
        }
}

// Membership, price and stock always belong to the latest response. Reuse
// presentation fields only for the same SKU and the same audience.
internal fun mergeStoreArtwork(previous: List<StoreProduct>, fresh: List<StoreProduct>): List<StoreProduct> {
    val cached = previous.associateBy { it.id }
    return fresh.map { product ->
        val old = cached[product.id]?.takeIf { it.title == product.title && it.category == product.category }
            ?: return@map product
        product.copy(
            imageUrl = product.imageUrl.ifBlank { old.imageUrl },
            heroImageUrl = product.heroImageUrl?.takeIf(String::isNotBlank) ?: old.heroImageUrl,
            metadata = product.metadata.ifBlank { old.metadata },
            description = product.description.ifBlank { old.description },
        )
    }
}

interface StoreRepository {
    fun cachedProducts(): List<StoreProduct> = emptyList()
    suspend fun awaitCachedProducts(): List<StoreProduct> = cachedProducts()
    suspend fun products(): List<StoreProduct>
    /** Explicit user refresh. Live adapters must propagate failures, keeping their old snapshot intact. */
    suspend fun refreshProducts(): List<StoreProduct> = products()
}

internal val refugeBeijingZone: ZoneId = ZoneId.of("Asia/Shanghai")

internal fun storeSnapshotDate(instant: Instant): LocalDate =
    instant.atZone(refugeBeijingZone).toLocalDate()

internal fun shouldForceStoreRefresh(snapshotDate: LocalDate?, now: Instant): Boolean =
    snapshotDate != storeSnapshotDate(now)

data class CartLine(
    val product: StoreProduct,
    val quantity: Int,
)

interface CartRepository {
    fun lines(): List<CartLine>
    fun add(product: StoreProduct)
    fun remove(productId: String)
    fun clear()
}

/** Local cart keeps product selection functional without performing checkout. */
class InMemoryCartRepository : CartRepository {
    private val quantities = linkedMapOf<String, Int>()
    private var productsById = emptyMap<String, StoreProduct>()

    override fun lines(): List<CartLine> = quantities.mapNotNull { (id, quantity) ->
        productsById[id]?.let { CartLine(it, quantity) }
    }

    override fun add(product: StoreProduct) {
        productsById = productsById + (product.id to product)
        quantities[product.id] = (quantities[product.id] ?: 0) + 1
    }

    override fun remove(productId: String) {
        val current = quantities[productId] ?: return
        if (current <= 1) quantities.remove(productId) else quantities[productId] = current - 1
    }

    override fun clear() {
        quantities.clear()
    }
}

/** Read-only adapter for the versioned RSI catalog import. */
class ProductionCatalogStoreRepository(
    private val source: ProductionCacheDataSource? = null,
) : StoreRepository {
    override fun cachedProducts(): List<StoreProduct> = source?.peekStoreProducts().orEmpty()
    override suspend fun awaitCachedProducts(): List<StoreProduct> = withContext(Dispatchers.IO) {
        source?.storeProducts().orEmpty()
    }
    override suspend fun products(): List<StoreProduct> = withContext(Dispatchers.IO) {
        delay(420)
        source?.storeProducts().orEmpty()
    }
}
