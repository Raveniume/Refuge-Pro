package com.refuge.next.data

import android.util.JsonReader
import java.io.InputStream
import org.json.JSONArray
import org.json.JSONObject

/**
 * Each array in the bundled directory is on a single line. Skip whole arrays without tokenizing
 * undisplayed categories. The first group is vehicles. The build check reads the same format as
 * Android.
 */
internal fun InputStream.readWikiGroups(
    selection: Map<String, TerminalCategory>,
    parse: (JSONObject, TerminalCategory) -> TerminalItem?,
): List<TerminalItem> =
    reader().buffered(32768).use { reader ->
        val pending = selection.toMutableMap()
        val rows = mutableListOf<TerminalItem>()
        while (pending.isNotEmpty()) {
            val line = reader.readLine() ?: break
            if (!line.startsWith('"')) continue
            val delimiter = line.indexOf(':')
            val category = pending.remove(line.substring(1, delimiter - 1)) ?: continue
            val batch = JSONArray(line.substring(delimiter + 1).removeSuffix(","))
            for (i in 0 until batch.length()) {
                parse(batch.getJSONObject(i), category)?.let(rows::add)
            }
        }
        check(pending.isEmpty()) { "本地目录缺少分类" }
        rows
    }

/**
 * Historical files have a single flat array and put category before the large nested payload. Skip
 * that payload when loading a different tab.
 */
internal fun InputStream.readWikiRows(
    selection: Set<TerminalCategory>,
    parse: (JSONObject, TerminalCategory) -> TerminalItem,
): List<TerminalItem> =
    JsonReader(bufferedReader()).use { stream ->
        val included = selection.associateBy { it.name }
        val remaining = selection.toMutableSet()
        var previous: TerminalCategory? = null
        val rows = mutableListOf<TerminalItem>()
        stream.beginArray()
        while (stream.hasNext()) {
            stream.beginObject()
            val entry = JSONObject()
            var category: TerminalCategory? = null
            var skip = false
            while (stream.hasNext()) {
                when (val key = stream.nextName()) {
                    "category" -> {
                        category = included[stream.nextString()]
                        // The previous writer flattened complete category batches in order.
                        // Stop at the first boundary after the requested groups, not at EOF.
                        if (category != previous) {
                            previous?.let(remaining::remove)
                            if (remaining.isEmpty()) return@use rows
                            previous = category
                        }
                        skip = category == null
                    }
                    else -> if (skip) stream.skipValue() else entry.put(key, stream.readValue())
                }
            }
            stream.endObject()
            category?.let { if (entry.optString("id").isNotBlank()) rows.add(parse(entry, it)) }
        }
        stream.endArray()
        rows
    }
