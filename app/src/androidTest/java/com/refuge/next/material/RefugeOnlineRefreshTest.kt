package com.refuge.next.material

import androidx.test.platform.app.InstrumentationRegistry
import com.refuge.next.R
import com.refuge.next.data.*
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Exercise the same explicit refresh APIs used by the screens, on the shared device. */
class RefugeOnlineRefreshTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val auth = RsiAuthDataSource(context)
    private val cache = ProductionCacheDataSource(context)
    private val translations = ProductionTranslationRepository(context)

    @Test fun refreshSignedInHangar() = runBlocking {
        assumeTrue("This device needs an RSI session", auth.session() != null)
        val fallback = ProductionHangarRepository(
            fallbackImage = 0,
            m80Image = R.drawable.m80_hero,
            source = cache,
        )
        val repository = RsiLiveHangarRepository(context, auth, fallback,
            0, R.drawable.m80_hero, translations)
        val items = try {
            repository.refreshInventory()
        } catch (failure: Exception) {
            val account = runCatching { auth.accountReadStatus() }.getOrDefault("unavailable")
            val pages = (0..1).map { page ->
                val status = runCatching { auth.hangarPageStatus(page) }.getOrDefault("unavailable")
                "page$page=[$status]"
            }.joinToString()
            throw AssertionError("RSI hangar refresh failed; account=$account; web=[${auth.lastWebExchangeStatus}]; $pages", failure)
        }
        assertTrue(items.all { it.id > 0 })
        assertTrue(items.map { it.id }.distinct().size == items.size)
        assertTrue("Live coverage cannot disappear after a cache round trip",
            items.all { it == it.withPledgeTerms() })
        val longTerm = items.count { PledgeInsurance.group(it.insurance) == "10年及以上" }
        val cached = RsiLiveHangarRepository(context, auth, fallback,
            0, R.drawable.m80_hero, translations).awaitCachedInventory()
        assertTrue("Cached coverage must match the current hangar",
            items.associate { it.id to it.insurance } == cached.associate { it.id to it.insurance })
        val variants = items.filter { it.isUpgrade && it.originalName.contains("Prowler", true) && it.originalName.contains("600i", true) }
        val extras = variants.flatMap { it.includedItems + it.includedEntries.map { entry -> entry.title } }
            .filter { it.contains("paint", true) || it.contains("flag", true) || it.contains("banner", true) || it.contains("pennant", true) }
            .distinct()
        evidenceFile("hangar-refresh.txt").writeText(listOf("Online pledges: ${items.size}", "All pledge IDs unique: true",
            "Long-term coverage: $longTerm. Live and cached terms match.",
            "Prowler to 600i: ${variants.size}; stacks: ${stackHangarItems(variants).size}; cover images: ${variants.mapNotNull { it.displayImageUrl }.distinct().size}",
            "Listed paint or banner titles: ${extras.joinToString()}").joinToString("\n"))

    }

    @Test fun refreshStoreFromRsi() = runBlocking {
        val repository = RsiLiveStoreRepository(context, auth, ProductionCatalogStoreRepository(cache), translations)
        val products = repository.refreshProducts()
        assertTrue(products.isNotEmpty())
        val reopened = RsiLiveStoreRepository(context, auth, ProductionCatalogStoreRepository(cache), translations)
        val restored = reopened.awaitCachedProducts()
        assertTrue("Reopened storefront must preserve the refreshed catalog",
            products.map { it.id } == restored.map { it.id })
        val audience = reopened.catalogAudience()
        val sameScope = (auth.currentAccountSnapshotKey() ?: "public") == audience
        assertTrue("Recent check must survive an Activity recreation for the same scope only",
            reopened.recentlyChecked() == sameScope)
    }

    @Test fun readQuoteForAnEligibleUpgradeEdition() = runBlocking {
        assumeTrue("This device needs an RSI session", auth.session() != null)
        val repository = RsiLiveCcuPurchaseRepository(context, auth)
        val ships = repository.catalog().getJSONObject("data").getJSONArray("ships")
        val target = (0 until ships.length()).map { ships.getJSONObject(it) }
            .sortedByDescending { it.optInt("msrp") }
            .first { ship -> ship.objects("skus").any { it.optBoolean("available") &&
                (it.optBoolean("unlimitedStock") || it.optInt("availableStock") > 0) } }
        val sku = target.objects("skus").first { it.optBoolean("available") &&
            (it.optBoolean("unlimitedStock") || it.optInt("availableStock") > 0) }.getInt("id")
        val source = repository.sourceIds(sku).first()
        val quote = repository.quote(source, target.getInt("id"), sku)
        assertTrue(quote.upgradePrice > 0)
    }
}
