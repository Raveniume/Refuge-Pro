package com.refuge.next.data

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class StoreProductDetailsTest {
    private fun sku(id: String, title: String, category: StoreCategory, body: String = "") =
        StoreProduct(id, title, category, if (category == StoreCategory.PAINTS) "Paints" else "Standalone Ships", 0, "", body)

    @Test fun missingArtworkPreservesOnlyTheSameSkuPresentation() {
        val old = sku("22","100i",StoreCategory.SHIPS,"Intro").copy(
            priceCents=8000, imageUrl="image", heroImageUrl="hero", available=true)
        val current = sku("22","100i",StoreCategory.SHIPS).copy(priceCents=7900)
        val fresh = listOf(current, current.copy(id="24"))
        val rows = mergeStoreArtwork(listOf(old,old.copy(id="23")), fresh)
        assertEquals(listOf("22","24"),rows.map{it.id})
        assertEquals(current.copy(imageUrl="image",heroImageUrl="hero",description="Intro"),rows.first())
        assertEquals(fresh.last(),rows.last())
        assertEquals("100i",mergeStoreArtwork(listOf(old),listOf(current.copy(description="100i"))).single().description)
    }

    @Test fun allTenLiveExcerptsKeepTheirOwnSkuVariantAndOfferRestrictions() {
        val source = JSONObject(java.io.File("src/main/assets/data/store_descriptions.json").readText())
        val paints = mapOf("19903" to "霄天", "19729" to "星等", "19754" to "海蓝", "19771" to "英灵殿",
            "19850" to "星等", "19852" to "星等", "19854" to "星等", "19856" to "星等", "19832" to "星等", "19631" to "蓝钢")
        for ((id, paint) in paints) {
            val row = source.getJSONObject(id)
            assertTrue(row.getString("sourceSha256").matches(Regex("[a-f0-9]{64}")))
            assertFalse(row.has("excerpt"))
            val copy = row.getString("zh_CN")
            assertTrue(copy.contains(paint))
            assertTrue(copy.contains("主席俱乐部"))
            assertEquals(id in setOf("19850", "19856"), copy.contains("将在后续补丁中交付"))
            if (id == "19771") assertTrue(copy.contains("飞行服"))
            if (id == "19854") assertTrue(copy.contains("医院"))
        }
        // Public tests cover the same digest contract without redistributing members' shop copy.
        val fake = JSONObject().put("title", "Test ship").put("zh_CN", "有条件的报价")
            .put("sourceSha256", "158e98225c2c66ad0dffe218760a4945f4afcc6e8d4f79ac978061bff943e625")
        val item = sku("42","Test ship", StoreCategory.SHIPS, "<p>Pilot’s   offer.</p>")
        val table = JSONObject().put("42",fake)
        assertEquals("有条件的报价",verifiedStoreTranslation(table,item))
        assertNull(verifiedStoreTranslation(table,item.copy(title="Other ship")))
        assertNull(verifiedStoreTranslation(table,item.copy(description="Pilot's revised offer.")))
        // Optional locally supplied evidence exercises every live SKU without embedding the response.
        System.getenv("REFUGE_STORE_COPY_FIXTURE")?.let { path ->
            val samples = JSONArray(java.io.File(path).readText().removePrefix("\uFEFF"))
            assertEquals(paints.keys, samples.objects().map { it.getString("id") }.toSet())
            for (record in samples.objects()) {
                val live = sku(record.getString("id"), record.getString("title"), StoreCategory.SHIPS, record.getString("description"))
                assertEquals(source.getJSONObject(live.id).getString("zh_CN"),verifiedStoreTranslation(source,live))
            }
        }
    }

    @Test fun publicStoreCopyCoverage() {
        val extra = JSONObject(java.io.File("src/main/assets/data/store_descriptions.json").readText())
        for (id in extra.keys()) {
            val entry = extra.getJSONObject(id)
            assertTrue(entry.getString("zh_CN").any { it in '㐀'..'鿿' })
            assertTrue(entry.getString("sourceSha256").matches(Regex("[a-f0-9]{64}")))
        }
        val file = System.getenv("REFUGE_PUBLIC_STORE_LISTING") ?: return
        val missing = JSONArray(java.io.File(file).readText()).objects().mapNotNull { row ->
            val item = sku(row.getString("id"), row.getString("title"), StoreCategory.SHIPS, storeSkuDescription(row))
            val translation = verifiedStoreTranslation(extra, item)
                ?: return@mapNotNull item.id
            item.id.takeIf { translation.none { it in '㐀'..'鿿' } || translation.contains("tribute 到") }
        }
        assertTrue("Untranslated IDs $missing", missing.isEmpty())
    }

    @Test fun productProseCannotBecomeAnUpgradeAndKeepsItsOwnTranslation() {
        val dictionary = JSONObject(java.io.File("src/main/assets/data/store_descriptions.json").readText())
        val english = "Created as part of the ‘Masters of Flight’ series in conjunction with the flight-sim Arena Commander, the Renegade pays tribute to famed pilot Danny Solomon for his notable work with the Advocacy to bring justice to Bremen. This Avenger Titan comes equipped with a dogfighting focused loadout and a special-edition livery honoring his iconic ship."
        val item = sku("9212", "Avenger Titan Renegade", StoreCategory.SHIPS, english)
        val translator = LegacyNameTranslator(mapOf("Titan" to "泰坦"))
        assertEquals(english, translator.translate(english))
        assertEquals(english, translator.translatePassage(english))
        assertEquals("Titan to Titan Standard Edition", translator.translatePassage("Titan to Titan Standard Edition"))
        assertEquals("泰坦 到 泰坦 标准版", translator.translate("Titan to Titan Standard Edition"))
        val localized = verifiedStoreTranslation(dictionary, item)!!
        assertTrue(localized.contains("所罗门") && localized.contains("涂装"))
        assertFalse(localized.contains("tribute"))
        assertEquals(localized, verifiedStoreTranslation(dictionary, item.copy(description = "<p>" + english.replace('‘','’') + "</p>")))
        assertNull(verifiedStoreTranslation(dictionary, item.copy(description = english + " Includes extra gear.")))
        assertEquals(english, storeProductCopy(item,null,null,translator::translate,false).text)
    }

    @Test fun liveSkuExcerptUsesTheRefugeDictionaryAndPreservesUntranslatedOfferTerms() {
        val json = JSONObject(java.io.File("src/main/assets/data/translation.1.2.6.json").readText())
        val translator = LegacyNameTranslator(json.keys().asSequence().associateWith { json.getString(it) })
        val excerpt = json.keys().asSequence().single { it.startsWith("An ex-police cruiser spacecraft, the Avenger") }
        val row = JSONObject().put("id", "199").put("body", JSONObject.NULL).put("excerpt", excerpt)
        val item = sku("199", "Avenger Stalker", StoreCategory.SHIPS, storeSkuDescription(row))
        assertEquals(json.getString(excerpt), storeProductCopy(item, null, null, translator::translate, true).text)
        assertEquals(excerpt, storeProductCopy(item, null, null, translator::translate, false).text)
        val disclaimer = "Offer ends on Monday."
        val amended = item.copy(description = "<p>$excerpt</p><p>$disclaimer</p>")
        assertEquals(json.getString(excerpt) + " " + disclaimer, storeProductCopy(amended, null, null, translator::translate, true).text)
    }

    @Test fun boatLiveryCombinationsAndStandalonePaintNeverBorrowShipProse() {
        val models = mapOf("Marauder" to "劫掠者", "Aquamarine Paint" to "海蓝涂装", "Hyaotan Paint" to "霄天涂装",
            "Galaxy Complete plus Magnitude Paint" to "银河完整版及星等涂装", "Sabre" to "军刀", "Blue Steel Paint" to "蓝钢涂装")
        val samples = listOf(
            Triple("19903", "Hyūn plus Hyaotan Paint", "包含Hyūn与霄天涂装。"),
            Triple("19754", "Marauder plus Aquamarine Paint", "包含劫掠者与海蓝涂装。"),
            Triple("19850", "Galaxy Complete plus Magnitude Paint - 2 Year", "包含银河完整版及星等涂装。 商品版本：2 年。"),
            Triple("19631", "Sabre - Blue Steel Paint", null),
        )
        for ((id, title, expected) in samples) {
            for (category in listOf(StoreCategory.SHIPS, StoreCategory.PAINTS)) {
                val item = sku(id, title, category, "null")
                val unrelated = ShipReference("Sabre","Aegis","Generic fighter description",emptyList(),emptyList())
                assertNull(item.singleModel())
                val copy = storeProductCopy(item, unrelated, null, { models[it] ?: it }, true)
                val finish = verifiedStorePaint(item)!!.chinese
                assertEquals(if (expected == null) finish else "$expected\n\n$finish", copy.text)
                assertEquals(if (expected == null) "涂装资料" else "商品内容与涂装资料", copy.heading)
                assertFalse(copy.text.contains(unrelated.description))
                assertNull(verifiedStorePaint(item.copy(id = "new-sku")))
                val english = storeProductCopy(item, unrelated, null, { models[it] ?: it }, false)
                assertTrue(english.text.contains(verifiedStorePaint(item)!!.english))
            }
        }
    }

    @Test fun sharedPaintNamesRequireTheExactShipAndWikiItemIdentity() {
        val registration = sku("test", "Hyūn plus Hyaotan Paint", StoreCategory.SHIPS).paintIdentity()!!
        fun row(id: String, name: String, cls: String) = JSONObject().put("type","Paints")
            .put("uuid",id).put("name",name).put("class_name",cls)
            .put("description",JSONObject().put("zh_CN","正确的外观说明。").put("en_EN","Verified finish."))
        val hyun = row("586ab8b3-755e-4731-8ea1-786683b0e167", "Hyun Hyaotan Livery", "Paint_Hyun_Black_Black_Black")
        val railen = row("other-ship","Railen Hyaotan Livery","Paint_Railen_Black_Black_Black_Stencil_1")
        fun response(vararg rows: JSONObject) = JSONObject().put("data",JSONArray(rows.toList()))
        assertEquals("Hyun Hyaotan Livery",registration.wikiPaintName())
        assertNull(registration.matchWikiPaint(response(railen)))
        assertNull(registration.matchWikiPaint(response(hyun,JSONObject(hyun.toString()).put("uuid","duplicate"))))
        assertEquals("正确的外观说明。",registration.matchWikiPaint(response(railen,hyun))!!.chinese)
    }

    @Test fun wikiIsLimitedToExactSingleVehiclesAndKeepsDistinctRsiConditions() {
        val wiki = TerminalItem("uuid", "100i", "Origin", TerminalCategory.VEHICLES, emptyList(), "", "", "一百系列舰船。", englishDescription = "100 series ship.")
        val offer = sku("9","Origin 100i - 10 Year",StoreCategory.SHIPS,"Limited offer for subscribers.")
        val copy = storeProductCopy(offer,null,wiki,{it},true)
        assertEquals(wiki.description,copy.text)
        assertEquals("舰船资料（Wiki）",copy.heading)
        assertEquals(offer.description,copy.originalOffer)
        assertEquals(offer.description,storeProductCopy(offer,null,wiki,{it},false).text)
        assertEquals(offer.description,storeProductCopy(offer.copy(title="125a"),null,wiki,{it},true).text)
        assertEquals(offer.description,storeProductCopy(offer.copy(isPackage=true),null,wiki,{it},true).text)
    }
    @Test fun matchingAnUpgradeRequiresOneExactSaleModel() {
        fun row(id: Int, name: String, sale: Boolean) = JSONObject().put("id", id).put("name", name).put("skus",
            JSONArray().put(JSONObject().put("id", 9).put("price", 6000).put("available", sale).put("unlimitedStock", true)))
        val ships = JSONArray().put(row(1, "Avenger Stalker", true)).put(row(2, "Avenger Titan", false))
        val catalog = JSONObject().put("currentSaleSchema", 1).put("data", JSONObject().put("ships", ships))
        assertEquals(1, productUpgradeTarget("Avenger Stalker", catalog))
        assertNull(productUpgradeTarget("Avenger", catalog))
        assertNull(productUpgradeTarget("Avenger Titan", catalog))
        ships.put(row(3, "AEGIS Avenger Stalker", true))
        assertNull(productUpgradeTarget("Avenger Stalker", catalog))
    }

    @Test fun stripMarkupButRetainFootnotesAndUnknownSourceText() {
        val sentence = "This is the standard Avenger chassis with the Stalker Prisoner Transport module pre-installed."
        val body = "<p>*$sentence*</p><p>Keep 3*4 and marker 1*.</p>"
        assertEquals("$sentence Keep 3*4 and marker 1*.", productDescription(body, { it }, false))
        assertEquals("该舰采用标准复仇者船体，出厂时已安装追猎型囚犯运输模块。 Keep 3*4 and marker 1*.",
            productDescription(body, { it }, true))
        assertEquals("", productDescription("null", { it }, true))
        assertEquals("同步译文", productDescription(body, { "同步译文" }, true))
    }
}
