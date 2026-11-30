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
            fallbackImage = R.drawable.ship_placeholder,
            m80Image = R.drawable.m80_hero,
            source = cache,
        )
        val repository = RsiLiveHangarRepository(context, auth, fallback,
            R.drawable.ship_placeholder, R.drawable.m80_hero, translations)
        val items = try {
            repository.refreshInventory()
        } catch (failure: Exception) {
            val account = runCatching {
                val node = auth.accountGraphql().getJSONObject("data").getJSONObject("account")
                when (node.opt("isAnonymous")) { true -> "anonymous"; false -> "authenticated"; else -> "unavailable" }
            }.getOrDefault("unavailable")
            val pages = (0..1).map { page ->
                val status = runCatching { auth.hangarPageStatus(page) }.getOrDefault("unavailable")
                "page$page=[$status]"
            }.joinToString()
            throw AssertionError("RSI hangar refresh failed; account=$account; web=[${auth.lastWebExchangeStatus}]; $pages", failure)
        }
        assertTrue(items.all { it.id > 0 })
        assertTrue(items.map { it.id }.distinct().size == items.size)
        val variants = items.filter { it.isUpgrade && it.originalName.contains("Prowler", true) && it.originalName.contains("600i", true) }
        val extras = variants.flatMap { it.includedItems + it.includedEntries.map { entry -> entry.title } }
            .filter { it.contains("paint", true) || it.contains("flag", true) || it.contains("banner", true) || it.contains("pennant", true) }
            .distinct()
        evidenceFile("hangar-refresh.txt").writeText(listOf("Online pledges: ${items.size}", "All pledge IDs unique: true",
            "Prowler to 600i: ${variants.size}; stacks: ${stackHangarItems(variants).size}; cover images: ${variants.mapNotNull { it.displayImageUrl }.distinct().size}",
            "Listed paint or banner titles: ${extras.joinToString()}").joinToString("\n"))

    }

    @Test fun refreshStoreFromRsi() = runBlocking {
        val repository = RsiLiveStoreRepository(context, auth, ProductionCatalogStoreRepository(cache), translations)
        assertTrue(repository.refreshProducts().isNotEmpty())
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
