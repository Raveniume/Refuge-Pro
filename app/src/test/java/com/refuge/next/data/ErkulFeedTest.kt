package com.refuge.next.data

import kotlinx.coroutines.runBlocking
import java.util.zip.ZipFile
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class ErkulFeedTest {
    @Test fun sameVersionReissueDiscoversAHullAndUsesItsNewSocketTreeOffline() = runBlocking {
        ZipFile("src/main/assets/data/stock_fittings.zip").use { zip ->
            val stock = StockFittings(zip)
            val before = stock.catalog
            assertEquals(stock.revision, before.revision)
            // Simulate an additional record published after app installation.
            val id = "test_new_hull"
            val ref = "6efdb44e-6285-490e-828f-aed5966d19da"
            val ship = stock.vessel("rsi_perseus").put("className",id).put("ref",ref)
            val summary = JSONObject().put("ref",ref).put("className",id)
                .put("name","New hull").put("category","AssembledShip")
            val files = mutableMapOf<String,String>()
            val entries = JSONArray().put(JSONObject().put("id",id).put("ref",ref)
                .put("path","ships/added.bin").put("sha256","1".repeat(64)))
            val main = JSONObject().put("dataVersion",stock.version).put("branch","LIVE")
                .put("ships",JSONArray().put(summary))
            files["new.bin"] = main.toString()
            files["ships.bin"] = JSONObject().put("kind","ships").put("blobs",entries).toString()
            files["guns.bin"] = JSONArray(stock.weapons).toString()
            val manifest = JSONObject().put("branch","LIVE").put("schemaVersion",8)
                .put("dataVersion",stock.version).put("generatedAt","same-time")
                .put("singles", JSONArray().put(JSONObject().put("kind","index").put("path","new.bin").put("sha256","a".repeat(64))))
                .put("families", JSONArray().put(JSONObject().put("kind","weapons").put("count",stock.weapons.size)
                    .put("path","guns.bin").put("sha256","b".repeat(64))))
                .put("groups", JSONArray().put(JSONObject().put("kind","ships").put("count",1)
                    .put("indexPath","ships.bin").put("indexSha256","c".repeat(64))))
            fun read(path: String, hash: String): String {
                require(hash.length == 64)
                return files.getValue(path)
            }
            val published = readErkulFeed("LIVE",manifest,false,false,::read)
            assertFalse(before.ships.any { it.optString("className") == id })
            assertEquals(id,published.ships.single().getString("className"))
            assertEquals("ships/added.bin",published.vehicleFiles.getValue(id to ref).path)
            val vehicle = verifiedErkulShip(summary,ship.toString())
            assertEquals(stock.version,published.version)
            val initial = resolveErkulSlots(vehicle,published,JSONObject())
            val pair = fittingRows(initial, JSONObject()).single {
                it.members.first().path.contains("manned_top") &&
                it.members.first().item?.optString("className") == "gats_ballisticgatling_s3"
            }
            val part = published.components.getValue("klwe_laserrepeater_s3")
            val edit = changeFitting(vehicle, initial, JSONObject(), pair.members, "equip",part)
            val offline = readErkulFeed("LIVE",JSONObject(manifest.toString()),true,false,::read)
            assertEquals(published.revision,offline.revision)
            val actual = resolveErkulSlots(vehicle,offline,edit.obj("overrides"))
            assertEquals(35888.0, calculateErkulMetrics(vehicle,actual,edit).sustained,.501)
            val newer = JSONObject(manifest.toString())
            newer.objects("groups").single().put("indexSha256","d".repeat(64))
            assertNotEquals(published.revision,erkulRevision(newer))
            assertThrows(IllegalStateException::class.java) { verifiedErkulShip(summary,ship.put("ref","other").toString()) }
            files["new.bin"] = main.put("dataVersion","older").toString()
            assertThrows(IllegalStateException::class.java) { runBlocking { readErkulFeed("LIVE",manifest,false,false,::read) } }
            files["new.bin"] = main.put("dataVersion",stock.version).toString()
            files["ships.bin"] = JSONObject().put("kind","ships").put("blobs",JSONArray()).toString()
            assertThrows(IllegalStateException::class.java) { runBlocking { readErkulFeed("LIVE",manifest,false,false,::read) } }
        }
        Unit
    }
}
