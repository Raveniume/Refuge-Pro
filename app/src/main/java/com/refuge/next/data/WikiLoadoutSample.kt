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
