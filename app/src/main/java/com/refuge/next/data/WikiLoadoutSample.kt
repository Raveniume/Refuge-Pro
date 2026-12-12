package com.refuge.next.data

import org.json.JSONObject

/** Same Wiki schema and compatibility checks as the downloaded directory. */
internal fun parseWikiLoadoutSample(root: JSONObject): List<TerminalItem> = buildList {
    for (key in listOf("vehicles", "items")) {
        val entries = root.getJSONArray(key)
        for (index in 0 until entries.length()) {
            val row = entries.getJSONObject(index)
            val category = if (key == "vehicles") TerminalCategory.VEHICLES
                else requireNotNull(terminalTypeCategory(row.getString("type")))
            val base = TerminalItem(
                id = row.getString("uuid"), name = row.getString("name"),
                manufacturer = row.optJSONObject("manufacturer")?.optString("name").orEmpty(),
                category = category, tags = emptyList(), value = "—", usd = "—",
                description = "", className = row.getString("class_name"),
            )
            add(TerminalWikiParser.enrich(base, row.terminalMap(), fullPorts = key == "vehicles"))
        }
    }
}

/** Downloaded UUIDs take priority, while a sparse index can still use the
 * offline alternatives from the selected ship's exact game build. */
internal fun wikiFittingDirectory(downloaded: List<TerminalItem>, bundled: List<TerminalItem>, version: String?) =
    (downloaded.asSequence() + bundled.asSequence())
        .filter { version != null && it.sourceVersion == version }
        .distinctBy { it.id }.toList()

internal fun wikiMountPosition(pathSegment: String, chinese: Boolean): String? {
    val words = pathSegment.substringAfter(':').lowercase(java.util.Locale.ROOT).split('_')
    val side = when {
        "left" in words -> "左" to "Left"
        "right" in words -> "右" to "Right"
        "front" in words || "fore" in words -> "前" to "Front"
        "aft" in words || "rear" in words -> "后" to "Rear"
        else -> null
    }
    val mount = when {
        "turret" in words -> "炮塔" to "turret"
        "wing" in words -> "翼" to "wing"
        "nose" in words -> "机鼻" to "nose"
        else -> null
    }
    if (chinese) return if (mount != null) side?.first.orEmpty() + mount.first else side?.first?.plus("侧")
    return listOfNotNull(side?.second, mount?.second).joinToString(" ").ifEmpty { null }
}
