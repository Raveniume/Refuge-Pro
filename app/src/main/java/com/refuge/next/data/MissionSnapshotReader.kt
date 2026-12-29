package com.refuge.next.data

import android.util.JsonReader
import android.util.JsonToken
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

// The raw SCMDB dump contains several databases and historical missions. Parse only
// the contract fields used for searching, details, localization and blueprint links.
private val contractFields = setOf(
    "id", "debugName", "contractDefinitionIds", "title", "description", "contractorName",
    "missionType", "availableSystems", "rewardUEC", "illegal", "canBeShared",
    "maxStanding", "category", "onceOnly", "canReacceptAfterAbandoning", "canReacceptAfterFailing",
    "hasPersonalCooldown", "personalCooldownTime", "abandonedCooldownTime", "pyroRegion", "buyIn",
    "timeToComplete", "minStanding", "prerequisites", "locations", "destinations", "blueprintRewards",
    "tokenSubstitutions", "requiredIntros", "haulingOrders", "itemRewards", "additionalStandings",
    "propertyValues", "shipEncounters",
    "titleLocKey", "titleKey", "descriptionLocKey", "descriptionKey", "contractorNameLocKey",
    "contractorNameKey", "missionTypeKey", "missionTypeLocKey",
)

internal fun readMissionSource(file: File, version: String): JSONObject =
    JsonReader(file.bufferedReader()).use { reader ->
        val result = JSONObject()
        reader.beginObject()
        while (reader.hasNext()) {
            when (val key = reader.nextName()) {
                "version" -> result.put(key, reader.nextString())
                "contracts" -> {
                    val contracts = JSONArray()
                    reader.beginArray()
                    while (reader.hasNext()) contracts.put(reader.readFields(contractFields))
                    reader.endArray()
                    result.put(key, contracts)
                }
                "locationPools", "blueprintPools", "resourcePools", "shipPools" -> result.put(key, reader.readValue())
                else -> reader.skipValue()
            }
        }
        reader.endObject()
        check(result.getString("version").equals(version, true)) { "任务资料版本不一致" }
        result.getJSONArray("contracts")
        result
    }

internal fun readMissionLanguage(file: File): JSONObject? =
    JsonReader(file.bufferedReader()).use { reader ->
        val result = JSONObject()
        reader.beginObject()
        while (reader.hasNext()) {
            when (val field = reader.nextName()) {
                "version" -> {
                    val selected = reader.nextString()
                    if (selected.isBlank()) return@use null
                    result.put(field, selected)
                }
                "keys" -> {
                    val translations = JSONObject()
                    reader.beginObject()
                    while (reader.hasNext()) translations.put(reader.nextName(), reader.readFields(setOf("en", "tr")))
                    reader.endObject()
                    result.put(field, translations)
                }
                else -> reader.skipValue()
            }
        }
        reader.endObject()
        result.takeIf { it.has("version") && it.has("keys") }
    }

internal fun JsonReader.readFields(fields: Set<String>? = null): JSONObject {
    val result = JSONObject()
    beginObject()
    while (hasNext()) {
        val key = nextName()
        if (fields == null || key in fields) result.put(key, readValue()) else skipValue()
    }
    endObject()
    return result
}

internal fun JsonReader.readValue(): Any = when (peek()) {
    JsonToken.BEGIN_OBJECT -> readFields()
    JsonToken.BEGIN_ARRAY -> {
        val rows = JSONArray()
        beginArray()
        while (hasNext()) rows.put(readValue())
        endArray()
        rows
    }
    JsonToken.STRING -> nextString()
    JsonToken.NUMBER -> nextString().let { it.toLongOrNull() ?: it.toDouble() }
    JsonToken.BOOLEAN -> nextBoolean()
    JsonToken.NULL -> { nextNull(); JSONObject.NULL }
    else -> error("任务资料格式无效")
}
