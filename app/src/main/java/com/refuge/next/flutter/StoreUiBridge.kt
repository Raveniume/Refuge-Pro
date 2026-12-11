package com.refuge.next.flutter

import android.content.Context
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import com.refuge.next.data.*
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import org.json.JSONArray
import java.util.UUID
import java.util.WeakHashMap
import kotlin.coroutines.resume

internal class StoreUiBridge(private val data: RefugeData) {
    private val timeLimited = Regex("""\b(limited[ -]time|time[ -]limited|limited period)\b""", RegexOption.IGNORE_CASE)
    private val standaloneLimited = Regex("""\blimited\b""", RegexOption.IGNORE_CASE)
    private val offers = LinkedHashMap<String, CatalogCartOffer>()
    private val upgrades = LinkedHashMap<String, Pair<String, UpgradePriceQuote>>()

    private fun <T> rememberOffer(map: MutableMap<String, T>, value: T): String = synchronized(map) {
        if (map.size >= 12) map.remove(map.keys.first())
        UUID.randomUUID().toString().also { map[it] = value }
    }
    private fun account() = data.auth.catalogCartAccount() ?: error("请在我的页面登录 RSI")
    private fun product(id: String) = data.store.cachedProducts().firstOrNull { it.id == id } ?: error("商品目录已更新，请重新选择商品")
    private fun productRow(p: StoreProduct, ships: ShipReferenceIndex? = null, localized: Boolean = preferTranslated()) = mapOf(
        "id" to p.id, "title" to if (localized) data.translation.translate(p.title) else p.title, "alias" to data.translation.translate(p.title), "name" to p.title,
        "category" to p.category.label, "translatedMetadata" to data.translation.translate(p.metadata), "originalMetadata" to p.metadata, "metadata" to if (localized) data.translation.translate(p.metadata) else p.metadata,
        "manufacturer" to ships?.manufacturer(p)?.let { if (localized) data.translation.translate(it) else it },
        "description" to storefrontText(p.description), "price" to p.priceCents,
        "image" to p.imageUrl, "hero" to p.heroImageUrl, "warbond" to p.isWarbond, "package" to p.isPackage,
        "stockLimited" to p.stockLimited, "available" to p.available,
    )
    private suspend fun <T> accountScopedRead(read: suspend () -> T): T {
        val generation = data.auth.session()?.generation
        val value = read()
        check(data.auth.session()?.generation == generation) { "账户已变更，请刷新商店" }
        return value
    }

    private fun preferTranslated() = data.settings.load().let { it.translationEnabled && !it.english }
    private fun result(r: UpgradeActionResult) = mapOf("status" to r.status.name, "message" to r.message)
    private suspend fun cart(args: Map<String, Any?>): Map<String, Any?> {
        val cart = data.cart
        return synchronized(cart) {
            val id = args["id"].toString()
            when (args["action"]) {
                "add" -> cart.add(product(id))
                "remove" -> cart.remove(id)
                "clear" -> cart.clear()
            }
            mapOf("lines" to cart.lines().map { mapOf("product" to productRow(it.product), "quantity" to it.quantity) })
        }
    }

    suspend fun call(method: String, args: Map<String, Any?>): Any? = when (method) {
        "store.products" -> accountScopedRead {
            val products = when (args["mode"]) {
                "cache" -> data.store.awaitCachedProducts()
                "refresh" -> data.store.refreshProducts()
                else -> data.store.products()
            }
            val ships = if (products.isEmpty()) null else ShipReferenceCatalog.shared(data.context).cached()
            val localized = preferTranslated()
            mapOf("products" to products.map { productRow(it, ships, localized) }, "categories" to StoreCategory.entries.map { it.label })
        }
        "store.productPrice" -> accountScopedRead {
            val item = product(args["id"].toString())
            val offer = data.auth.catalogCartOffer(account(), item.id)
            productRow(item.copy(priceCents = offer.unitUsdCents), ShipReferenceCatalog.shared(data.context).cached())
        }
        "store.details" -> accountScopedRead {
            val item = product(args["id"].toString())
            val reference = if (item.category in setOf(StoreCategory.SHIPS, StoreCategory.VEHICLES)) {
                ShipReferenceCatalog.shared(data.context).prepare().find(item.title)
            } else null
            val localize: (String) -> String = if (preferTranslated()) data.translation::translate else { value -> value }
            val description = storefrontText(item.description).takeUnless { it.isEmpty() || it == storefrontText(item.metadata) }
                ?: reference?.description.orEmpty()
            val model = reference?.name ?: item.title
            val target = if (item.category == StoreCategory.SHIPS || item.category == StoreCategory.VEHICLES)
                productUpgradeTarget(model, data.purchases.awaitCachedCatalog()) else null
            mapOf("description" to productDescription(description, localize, preferTranslated()),
                "manufacturer" to reference?.manufacturer?.let(localize),
                "details" to reference?.details?.associate { it.first to localize(it.second) },
                "upgradeTargetId" to target, "images" to reference?.images.orEmpty())
        }
        "store.cart" -> cart(args)
        "store.discountCount" -> mapOf("count" to (data.purchases.awaitCachedCatalog()?.let(::countCurrentCcuDiscountShips) ?: 0))
        "store.offer" -> {
            val offer = data.auth.catalogCartOffer(account(), args["id"].toString()).copy(creditWave = args["creditWave"] == true)
            if (args["creditWave"] == true) check(offer.stockLimited && !offer.isWarbond) { "该版本不属于普通版限量舰船" }
            mapOf("ticket" to rememberOffer(offers, offer), "title" to offer.title, "sku" to offer.sku,
                "price" to offer.unitUsdCents, "min" to offer.minimum, "max" to if (offer.creditWave) {
                    if (offer.availableNow && offer.inCart == 0) minOf(1, offer.maximumToAdd) else 0
                } else offer.maximumToAdd,
                "inCart" to offer.inCart, "pending" to offer.needsCartReview)
        }
        "store.add" -> {
            val ticket = args["ticket"].toString()
            val offer = synchronized(offers) { offers.remove(ticket) } ?: error("请重新获取并确认官网报价")
            val response = data.auth.addCatalogSku(offer, (args["quantity"] as Number).toInt())
            if (response.status == UpgradeActionStatus.UNCERTAIN) synchronized(offers) { offers[ticket] = offer.copy(needsCartReview = true) }
            result(response)
        }
        "store.reviewCart" -> {
            val offer = synchronized(offers) { offers[args["ticket"]] } ?: error("请重新核对官网购物车")
            data.auth.acknowledgeCatalogCartReview(offer.account, offer.sku)
            true
        }
        "store.ccus" -> {
            val catalog = if (args["mode"] == "cache") data.purchases.awaitCachedCatalog() else data.purchases.catalog()
            val terms = catalog?.let(::upgradePriceTerms)
            val owned = data.hangar.awaitCachedOwnedShips()
            val ownedIds = owned.mapNotNull { it.shipId }.toHashSet()
            val ownedNames = owned.filter { it.shipId == null }.map { shipAlias(it.name) }.filter(String::isNotEmpty).toHashSet()
            val localized = preferTranslated()
            val rows = catalog?.optJSONObject("data")?.optJSONArray("ships").objects().map { ship ->
                val original = ship.optString("name")
                val id = ship.getInt("id")
                val title = data.translation.translate(original)
                val variants = ship.optJSONArray("skus").objects().filter { sku ->
                    sku.optInt("id") > 0 && sku.optInt("price") > 0 && sku.optBoolean("available") &&
                        (sku.optBoolean("unlimitedStock") || sku.optInt("availableStock") > 0)
                }.map { sku ->
                    val label = sku.optString("title")
                    val body = storefrontText((sku.opt("body") as? String).orEmpty())
                    val limitedTime = timeLimited.containsMatchIn("$label $body")
                    mapOf("id" to sku.getInt("id"), "price" to sku.getInt("price"),
                    "warbond" to sku.optString("title").contains("warbond", true),
                    "limitedStock" to (!sku.optBoolean("unlimitedStock") && sku.optInt("availableStock") > 0),
                    "limitedTime" to limitedTime,
                    "limited" to (!limitedTime && standaloneLimited.containsMatchIn(label)),
                    "name" to label, "alias" to data.translation.translate(label), "title" to if (localized) data.translation.translate(label) else label, "body" to body) }
                mapOf("id" to id, "name" to original, "title" to if (localized) title else original, "alias" to title, "owned" to (id in ownedIds || shipAlias(original) in ownedNames || shipAlias(title) in ownedNames),
                    "image" to usableHangarImage(ship.optJSONObject("medias")?.optString("productThumbMediumAndSmall")),
                    "msrp" to ship.optInt("msrp"), "focus" to if (localized) data.translation.translate(ship.optString("focus")) else ship.optString("focus"),
                    "manufacturer" to ship.optJSONObject("manufacturer")?.optString("name"), "skus" to variants)
            }
            mapOf("ships" to rows, "fromIds" to catalog?.optJSONArray("fromIds")?.let { ids -> (0 until ids.length()).map(ids::getInt) }, "currency" to terms?.currencyCode,
                "discountCount" to (catalog?.let(::countCurrentCcuDiscountShips) ?: 0))
        }
        "store.targets" -> {
            val live = data.purchases.targetsFrom(args.int("source"))
            mapOf("currency" to live.terms.currencyCode, "targets" to live.byTarget.map { (id, variants) ->
                mapOf("id" to id, "skus" to variants.map { (sku, price) -> mapOf("id" to sku, "upgradePrice" to price) })
            })
        }
        "store.sources" -> {
            val sku = (args["sku"] as Number).toInt()
            val ids = if (args["mode"] == "cache") data.purchases.sourceSnapshot(sku) else data.purchases.sourceIds(sku)
            mapOf("ids" to ids.orEmpty().toList(), "known" to (ids != null))
        }
        "store.upgradeQuote" -> {
            val owner = account()
            val quote = data.purchases.quote((args["source"] as Number).toInt(), (args["target"] as Number).toInt(),
                (args["sku"] as Number).toInt())
            check(owner == account()) { "账户已变更，请重新获取报价" }
            mapOf("ticket" to rememberOffer(upgrades, owner to quote), "price" to quote.display(),
                "inCart" to data.auth.upgradeCartQuantity(quote, owner), "pending" to data.auth.upgradeNeedsCartReview(quote, owner))
        }
        "store.reviewUpgrade" -> {
            val (owner, confirmed) = synchronized(upgrades) { upgrades.remove(args["ticket"]) } ?: error("请重新读取报价")
            check(owner == account()) { "账户已变更" }
            data.auth.acknowledgeUpgradeReview(confirmed, owner)
            true
        }
        "store.addUpgrade" -> {
            val (owner, confirmed) = synchronized(upgrades) { upgrades.remove(args["ticket"]) } ?: error("请重新确认报价")
            check(owner == account()) { "账户已变更，请重新获取报价" }
            check(data.purchases.quote(confirmed.sourceShipId, confirmed.targetShipId, confirmed.skuId) == confirmed) {
                "RSI 报价已变更，请重新获取并确认价格"
            }
            result(data.auth.addUpgradeToCart(confirmed, owner))
        }
        "store.checkout" -> {
            val owner = account()
            val active = data.auth.session() ?: error("请登录 RSI")
            val cookies = data.auth.checkoutCookies(owner)
            withContext(Dispatchers.Main.immediate) {
                val manager = CookieManager.getInstance()
                suspendCancellableCoroutine { continuation -> manager.removeAllCookies { if (continuation.isActive) continuation.resume(Unit) } }
                manager.setAcceptCookie(true)
                for (cookie in cookies) {
                    check(data.auth.catalogCartAccount() == owner) { "账户已变更" }
                    val ok = suspendCancellableCoroutine { continuation -> manager.setCookie(RSI_ORIGIN, cookie) {
                        if (continuation.isActive) continuation.resume(it)
                    } }
                    check(ok) { "无法建立官网会话" }
                }
                check(data.auth.catalogCartAccount() == owner) { "账户已变更" }
                check(data.auth.session()?.generation == active.generation) { "账户已变更" }
                data.auth.markCheckoutSeeded(active)
                checkoutGrants[data] = owner
                true
            }
        }
        else -> error("未知商店操作")
    }

    private fun JSONArray?.objects() = if (this == null) emptyList() else (0 until length()).mapNotNull(::optJSONObject)
}

private const val RSI_ORIGIN = "https://robertsspaceindustries.com"
private val checkoutGrants = WeakHashMap<RefugeData, String>()

/** Flutter draws the page and navigation. Only the official checkout document is a platform view. */
internal class RsiCheckoutViewFactory(private val data: RefugeData) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    @android.annotation.SuppressLint("SetJavaScriptEnabled")
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val owner = checkoutGrants.remove(data)
        val web = WebView(context)
        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
                owner == null || owner != data.auth.catalogCartAccount() || request.url.scheme != "https"
        }
        if (owner != null && owner == data.auth.catalogCartAccount()) web.loadUrl("$RSI_ORIGIN/store/pledge/cart")
        return object : PlatformView {
            override fun getView() = web
            override fun dispose() { web.stopLoading(); web.destroy() }
        }
    }
}
