package com.refuge.next.data

import java.security.MessageDigest
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import org.json.JSONArray
import org.json.JSONObject

/** LIVE can be republished without a new game build number. Cache entries,
 * open editors and picker results must also match the concrete feed. */
internal fun erkulRevision(manifest: JSONObject): String {
    val identity = buildList {
        add(manifest.optString("branch"))
        add(manifest.optString("dataVersion"))
        add(manifest.optString("schemaVersion"))
        add(manifest.optString("generatedAt"))
        add(manifest.obj("source").optString("manifestSha256"))
        for (section in listOf("singles", "groups", "families"))
            manifest.objects(section).sortedBy { it.optString("kind") }.forEach {
                add(it.optString("kind"))
                add(it.optString("indexSha256").ifBlank { it.optString("sha256") })
            }
    }
    return MessageDigest.getInstance("SHA-256").digest(identity.joinToString("|").toByteArray())
        .joinToString("") { "%02x".format(it) }
}

internal data class ErkulFile(val path: String, val digest: String)

/** Build one consistent edition of Erkul's public indices. Class names and
 * filenames come only from this edition. No list of accepted hulls is shipped. */
internal suspend fun readErkulFeed(
    branch: String, manifest: JSONObject, offline: Boolean, legacy: Boolean,
    read: (path: String, digest: String) -> String,
): ErkulCatalog {
    val version = manifest.getString("dataVersion")
    check(manifest.optInt("schemaVersion") in 7..8) { "Erkul 数据格式已更新，请更新应用" }
    check(version.isNotBlank() && branch in setOf("LIVE","PTU") && manifest.optString("branch") == branch) {
        "Erkul 目录分支或版本不一致"
    }
    val main = manifest.objects("singles").singleOrNull { it.optString("kind") == "index" }
        ?: error("Erkul 舰船索引缺失")
    val index = JSONObject(read(main.getString("path"),main.getString("sha256")))
    check(index.optString("dataVersion",version) == version && index.optString("branch",branch) == branch) {
        "Erkul 目录分支或版本不一致"
    }
    val vessels = index.objects("ships")
    check(vessels.isNotEmpty() && vessels.map { it.getString("className").lowercase() }.toSet().size == vessels.size) {
        "Erkul 舰船索引不完整"
    }
    val families = manifest.objects("families")
    check(families.isNotEmpty()) { "Erkul 部件目录为空" }
    val items = coroutineScope {
        families.chunked(4).flatMap { batch -> batch.map { family -> async {
            val rows = JSONArray(read(family.getString("path"),family.getString("sha256"))).objects()
            check(family.optInt("count", rows.size) == rows.size) { "Erkul 部件目录不完整" }
            rows
        } }.awaitAll().flatten() }
    }
    // Older offline caches did not store the two group indexes eagerly.
    // Their existing per-hull lookup remains usable until the next refresh.
    val files = buildMap {
        if (!offline) {
            for (group in manifest.objects("groups")) {
                if (group.optString("kind") !in setOf("ships","groundvehicles")) continue
                val directory = JSONObject(read(group.getString("indexPath"),group.getString("indexSha256")))
                val entries = directory.objects("blobs")
                check(directory.optString("kind") == group.getString("kind") &&
                    entries.size == group.optInt("count",entries.size)) { "Erkul 舰船目录不完整" }
                for (entry in entries) {
                    val id = entry.getString("id")
                    val key = id to entry.getString("ref")
                    check(put(key, ErkulFile(entry.getString("path"), entry.getString("sha256"))) == null) {
                        "Erkul 舰船索引重复"
                    }
                }
            }
            check(vessels.all { (it.getString("className") to it.getString("ref")) in keys }) {
                "Erkul 舰船目录不完整"
            }
        }
    }
    return erkulCatalogFromParts(branch, version, manifest, index, items, offline, legacy).copy(vehicleFiles = files)
}

internal fun verifiedErkulShip(summary: JSONObject, json: String): JSONObject =
    JSONObject(json).also { ship ->
        check(ship.getString("className") == summary.getString("className") &&
            ship.getString("ref") == summary.getString("ref") && ship.optJSONArray("slots") != null) {
            "舰船与当前目录不一致"
        }
    }
