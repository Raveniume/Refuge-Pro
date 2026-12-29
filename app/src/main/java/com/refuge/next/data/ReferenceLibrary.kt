package com.refuge.next.data

import android.content.Context
import java.text.Normalizer
import java.util.Locale
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

private val wordBoundary = Regex("\\s+")

/** A lookup key is never a join key. Keep source identifiers for navigation. */
internal fun searchFold(value: String): String {
    val lower = value.lowercase(Locale.ROOT)
    val normalized =
        if (lower.any { it.code in 0x80..0x2ff || it.code in 0xff00..0xffef })
            Normalizer.normalize(lower, Normalizer.Form.NFKD)
        else lower
    return normalized.filter(Char::isLetterOrDigit)
}

internal class ReferenceEntry(
    val kind: String,
    val id: String,
    private val name: String,
    private val translation: String,
    private val category: String = "",
    private val subtitle: String = "",
    private val subtitleCn: String = "",
    private val photo: String? = null,
    private val image: String? = null,
    aliases: List<String?> = emptyList(),
    val rating: EquipmentRating? = null,
    private val group: String? = null,
    val standard: Boolean = true,
    prepared: String? = null,
) {
    val key
        get() = kind + "/" + id

    val family
        get() = group ?: key

    val bucket
        get() = if (kind == "terminal") category else kind

    // Preserve word boundaries: Avenger Titan must outrank Titanium for "Titan".
    private val exactWords by
        lazy(LazyThreadSafetyMode.PUBLICATION) {
            (name + " " + translation)
                .split(wordBoundary)
                .map(::searchFold)
                .filter(String::isNotBlank)
        }
    private val original = searchFold(name)
    private val chinese = searchFold(translation)
    private val index =
        prepared
            ?: (listOf(original, chinese) +
                    (listOf(subtitle, subtitleCn, rating?.terms) + aliases)
                        .filterNotNull()
                        .map(::searchFold))
                .filter(String::isNotBlank)
                .distinct()
                .joinToString("\n")

    fun relevance(tokens: List<String>, compact: String): Int {
        if (!tokens.all(index::contains)) return -1
        return when {
            compact.isEmpty() -> 0
            original == compact || chinese == compact -> 0
            compact in exactWords -> 1
            original.startsWith(compact) || chinese.startsWith(compact) -> 2
            compact in original || compact in chinese -> 3
            tokens.all { it in original || it in chinese } -> 4
            else -> 5
        }
    }

    /**
     * Versioned search rows contain public matching text and navigation metadata only. No
     * inventory, browsing history, player names, server addresses or account state.
     */
    fun packed(): String =
        listOf(
                index.replace('\n', ' '),
                key,
                name,
                translation,
                category,
                subtitle,
                subtitleCn,
                photo.orEmpty(),
                image.orEmpty(),
                group.orEmpty(),
                if (standard) "1" else "0",
                rating?.kind?.name ?: "-",
                rating?.grade ?: "-",
            )
            .joinToString("\t") {
                it.replace("%", "%25")
                    .replace("\t", "%09")
                    .replace("\r", "%0D")
                    .replace("\n", "%0A")
            }

    companion object {
        fun unpack(row: String): ReferenceEntry {
            val fields =
                row.split('\t').map { text ->
                    if ('%' !in text) text
                    else
                        text
                            .replace("%09", "\t")
                            .replace("%0D", "\r")
                            .replace("%0A", "\n")
                            .replace("%25", "%")
                }
            require(fields.size == 13)
            val key = fields[1]
            return ReferenceEntry(
                key.substringBefore('/'),
                key.substringAfter('/'),
                fields[2],
                fields[3],
                fields[4],
                fields[5],
                fields[6],
                fields[7].ifEmpty { null },
                fields[8].ifEmpty { null },
                rating = EquipmentClass.from(fields[11])?.let { EquipmentRating(it, fields[12]) },
                group = fields[9].ifEmpty { null },
                standard = fields[10] == "1",
                prepared = fields[0],
            )
        }
    }

    fun display(zh: Boolean): Map<String, Any?> =
        mapOf(
            "kind" to kind,
            "id" to id,
            "category" to category,
            "name" to if (zh) translation.ifBlank { name } else name.ifBlank { translation },
            "originalName" to name,
            "subtitle" to if (zh) subtitleCn.ifBlank { subtitle } else subtitle,
            "photo" to photo,
            "imageUrl" to image?.takeIf(String::isNotBlank),
        )
}

internal class ReferenceIndex(
    val entries: List<ReferenceEntry>,
    private val compact: List<String> = emptyList(),
) {
    private val byKey by lazy { entries.associateBy { it.key } }

    // Keep packed labels intact until they are requested. Scanning the folded
    // column for a query does not parse item details or mission descriptions.
    private val position by lazy {
        compact.associateBy {
            val begin = it.indexOf('\t') + 1
            it.substring(begin, it.indexOf('\t', begin))
        }
    }

    private fun record(key: String) = byKey[key] ?: position[key]?.let(ReferenceEntry::unpack)

    private fun candidates(
        parts: List<String>,
        rating: EquipmentRating?,
    ): Sequence<ReferenceEntry> {
        if (compact.isEmpty()) return entries.asSequence()
        val suffix = rating?.let { "\t${it.kind.name}\t${it.grade}" }
        return compact
            .asSequence()
            .filter { line ->
                val end = line.indexOf('\t')
                (suffix == null || line.endsWith(suffix)) &&
                    parts.all { line.indexOf(it) in 0 until end }
            }
            .map(ReferenceEntry::unpack)
    }

    companion object {
        fun read(input: java.io.InputStream, build: String): ReferenceIndex {
            val lines =
                input.reader().buffered(32768).use { reader ->
                    check(reader.readLine() == "refuge-1\t$build")
                    reader.readLines()
                }
            require(lines.isNotEmpty())
            return ReferenceIndex(emptyList(), lines)
        }
    }

    // Shop records that also exist in the Wiki share one search hit.
    // A bookmark still opens the specific page where it was created.
    fun resolve(key: String, zh: Boolean): Map<String, Any?>? {
        record(key)?.let {
            return it.display(zh)
        }
        if (!key.startsWith("retail/")) return null
        val id = key.substringAfter('/')
        val record = record("terminal/$id") ?: return null
        return record.display(zh) +
            mapOf(
                "kind" to "retail",
                "category" to "",
                "vehicle" to (record.bucket == "VEHICLES"),
            )
    }

    fun search(text: String): List<ReferenceEntry> {
        val ratingQuery = RatingQuery(text)
        val parts =
            ratingQuery.remainder
                .trim()
                .split(wordBoundary)
                .map(::searchFold)
                .filter(String::isNotEmpty)
                .distinct()
        if (parts.isEmpty() && ratingQuery.rating == null) return emptyList()
        val compact = parts.joinToString("")
        return candidates(parts, ratingQuery.rating)
            .filter { ratingQuery.rating == null || it.rating == ratingQuery.rating }
            .mapNotNull { entry ->
                entry.relevance(parts, compact).takeIf { it >= 0 }?.let { it to entry }
            }
            .sortedWith(compareBy<Pair<Int, ReferenceEntry>>({ it.first }, { !it.second.standard }))
            .map { it.second }
            .distinctBy { it.family }
            .toList()
    }
}

/** Store only public reference IDs. Never persist typed searches or account data. */
internal data class ReferenceHistory(
    val saved: List<String> = emptyList(),
    val recent: List<String> = emptyList(),
) {
    fun visit(key: String) = copy(recent = (listOf(key) + recent.filterNot { it == key }).take(24))

    fun bookmark(key: String, value: Boolean) =
        copy(saved = if (value) (listOf(key) + saved).distinct() else saved - key)

    fun json() =
        JSONObject().put("saved", JSONArray(saved)).put("recent", JSONArray(recent)).toString()

    companion object {
        fun parse(raw: String?): ReferenceHistory =
            try {
                val value = JSONObject(raw ?: "{}")
                ReferenceHistory(
                    value.strings("saved").distinct(),
                    value.strings("recent").distinct().take(24),
                )
            } catch (_: JSONException) {
                ReferenceHistory()
            }
    }
}

internal class ReferenceLibrary(context: Context) {
    private val store =
        context.getSharedPreferences("public-reference-library", Context.MODE_PRIVATE)

    fun update(owner: String, change: (ReferenceHistory) -> ReferenceHistory): ReferenceHistory =
        synchronized(store) {
            val before = ReferenceHistory.parse(store.getString(owner, null))
            val after = change(before)
            if (after != before)
                check(store.edit().putString(owner, after.json()).commit()) { "保存失败，请重试" }
            after
        }
}
