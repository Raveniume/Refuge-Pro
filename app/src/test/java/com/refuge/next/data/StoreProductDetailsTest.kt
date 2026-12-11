package com.refuge.next.data

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class StoreProductDetailsTest {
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
