package com.refuge.next.data

import android.content.Context
import android.util.AtomicFile
import android.util.Log
import java.io.File
import java.util.UUID
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.util.Locale

interface TranslationRepository {
    fun translate(value: String): String
    fun translateGameItem(value: String): String
}

/** Only explicit source fields may recover old localized snapshots; never reverse-translate. */
internal fun sourceName(value: String, originalName: String? = null): String =
    originalName?.takeIf { it.isNotBlank() && it != "—" } ?: value

internal fun displayName(
    value: String,
    enabled: Boolean,
    repository: TranslationRepository?,
    gameItem: Boolean = false,
    className: String? = null,
): String {
    if (!enabled || repository == null) return value
    if (!gameItem) return repository.translate(value)
    val key = className?.takeIf(String::isNotBlank)
    // These are jump modules. A global lookup for Explorer also finds a 600i.
    if (key?.startsWith("jdrv_", true) == true) return when (key.lowercase(Locale.US)) {
        "jdrv_tars_s01_explorer_scitem" -> "探索者"
        else -> value
    }
    if (key != null) {
        val translated = repository.translateGameItem(key)
        if (translated != key) return translated
    }
    val translated = repository.translateGameItem(value)
    if (translated != value) return translated
    when (value) {
        "Flight Blade" -> return "飞控刀片"
        "Manned Turret" -> return "有人炮塔"
        "Remote Turret" -> return "遥控炮塔"
        "RSI Medusa Cannon" -> return "RSI 美杜莎加农炮"
        "M2C \"Swarm\"" -> return "M2C “蜂群”"
    }
    if (key.equals("rsi_ballisticcannon_s5_meteor_bespoke", true) && value == "Leonids Cannon")
        return "狮子座加农炮"
    if (key?.startsWith("mount_gimbal_s", true) == true && value.startsWith("VariPuck S") &&
        value.endsWith(" Gimbal Mount")) {
        val size = value.removePrefix("VariPuck S").removeSuffix(" Gimbal Mount").toIntOrNull()
        if (size != null && size > 0) return "变化圆盘 S$size 可动挂点"
    }
    return value
}

/**
 * Direct port of the original Flutter TranslationRepo lookup rules.
 * The source asset is the same versioned translation table advertised by the
 * RefugeNext version endpoint; missing keys always fall back to the source text.
 */
class ProductionTranslationRepository(context: Context, private val onUpdated: (Int) -> Unit = {}) : TranslationRepository {
    private val appContext = context.applicationContext
    // Keep table parsing off the UI thread; display-name lookups also run on IO.
    private val translations by lazy(LazyThreadSafetyMode.SYNCHRONIZED) {
        loadMap(appContext, "data/translation.1.2.6.json")
    }
    private val gameNames by lazy(LazyThreadSafetyMode.SYNCHRONIZED) {
        runCatching {
            val root = JSONObject(appContext.assets.open("data/game_local_names.json").bufferedReader().use { it.readText() })
            fun readGroup(name: String): Map<String, String> = root.optJSONObject(name)?.let { objectValue ->
                buildMap {
                    objectValue.keys().forEach { key ->
                        objectValue.optString(key).takeIf(String::isNotBlank)?.let { put(key, it) }
                    }
                }
            }.orEmpty()
            readGroup("ships") to readGroup("items")
        }.onFailure { Log.w("RefugeTranslation", "Failed to load game localization additions", it) }
            .getOrDefault(emptyMap<String, String>() to emptyMap())
    }
    private val cache = AtomicFile(File(appContext.filesDir, "refuge-dictionary.json"))
    private val preferences = appContext.getSharedPreferences("refuge_dictionary", Context.MODE_PRIVATE)
    private val client = OkHttpClient()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var checkedHour = -1L
    private var checking = false
    private data class Dictionary(val version: Int, val translator: LegacyNameTranslator)
    @Volatile private var downloaded: Dictionary? = null
    private fun dictionary(version: Int, entries: Map<String, String>) = Dictionary(version,
        LegacyNameTranslator(translations, gameNames.first, gameNames.second, entries) {
            loadMap(appContext, "data/item_names.json")
        })
    private fun readDictionary(root: JSONObject): Dictionary {
        val rows = root.getJSONObject("entries")
        require(rows.length() > 0)
        return dictionary(root.getInt("version"), rows.keys().asSequence().associateWith { rows.getString(it) })
    }
    private val saved by lazy {
        runCatching { JSONObject(cache.openRead().bufferedReader().use { it.readText() }) }
            .getOrNull()?.takeIf { it.optInt("version") > bundledTranslationVersion }
            ?.let { runCatching { readDictionary(it) }.getOrNull() }
            ?: dictionary(bundledTranslationVersion, emptyMap())
    }

    /** Revalidate on foreground reads, keeping the active table usable during transfer. */
    @Synchronized fun checkForUpdates() {
        val hour = System.currentTimeMillis() / 3_600_000
        if (checking || checkedHour == hour) return
        checkedHour = hour
        checking = true
        scope.launch {
            try {
                val current = downloaded ?: saved
                val clientId = preferences.getString("client", null) ?: UUID.randomUUID().toString().also {
                    preferences.edit().putString("client", it).apply()
                }
                val payload = JSONObject().put("version", com.refuge.next.BuildConfig.VERSION_NAME)
                    .put("androidVersion", android.os.Build.VERSION.SDK_INT.toString()).put("systemModel", "Android")
                val manifest = Request.Builder().url("https://biaoju.site:6188/v2/version")
                    .header("cirno-token", clientId).post(payload.toString().toRequestBody("application/json".toMediaType())).build()
                val info = jsonResponse(manifest)
                val version = info.getInt("translationVersionCode")
                if (version <= current.version) return@launch
                val request = Request.Builder().url(info.getString("translationUrl")).build()
                require(request.url.isHttps)
                val snapshot = JSONObject().put("version", version).put("entries", jsonResponse(request))
                val next = readDictionary(snapshot)
                val out = cache.startWrite()
                try {
                    out.write(snapshot.toString().toByteArray(Charsets.UTF_8))
                    cache.finishWrite(out)
                } catch (e: Exception) {
                    cache.failWrite(out)
                    throw e
                }
                downloaded = next
                onUpdated(version)
            } catch (e: Exception) {
                Log.w("RefugeTranslation", "Dictionary update unavailable", e)
            } finally {
                synchronized(this@ProductionTranslationRepository) { checking = false }
            }
        }
    }

    private fun jsonResponse(request: Request): JSONObject = client.newCall(request).execute().use {
        check(it.isSuccessful)
        JSONObject(requireNotNull(it.body).string())
    }

    internal val revision get() = (downloaded ?: saved).version
    override fun translate(value: String): String = (downloaded ?: saved).translator.translate(value)
    internal fun translatePassage(value: String): String = (downloaded ?: saved).translator.translatePassage(value)
    override fun translateGameItem(value: String): String = (downloaded ?: saved).translator.translateGameItem(value)

    private fun loadMap(context: Context, path: String): Map<String, String> = runCatching {
        val json = JSONObject(context.assets.open(path).bufferedReader().use { it.readText() })
        buildMap {
            json.keys().forEach { key -> json.optString(key).takeIf { it.isNotBlank() }?.let { put(key, it) } }
        }
    }.onFailure { Log.w("RefugeTranslation", "Failed to load $path", it) }.getOrDefault(emptyMap())
}

internal const val bundledTranslationVersion = 62

/** Pure lookup over the legacy tables. Never write its output back into source models. */
internal class LegacyNameTranslator(
    translations: Map<String, String>,
    gameShipNames: Map<String, String> = emptyMap(),
    gameItemNames: Map<String, String> = emptyMap(),
    updatedNames: Map<String, String> = emptyMap(),
    loadItemNames: () -> Map<String, String> = { emptyMap() },
) : TranslationRepository {
    private val translations = buildMap {
        putAll(corrections)
        translations.forEach { (key, value) -> put(normalize(key), value) }
        updatedNames.forEach { (key, value) -> put(normalize(key), value) }
    }
    private val itemNames by lazy {
        loadItemNames().entries.associate { it.key.lowercase(Locale.US) to it.value }
    }
    private val gameShipNames = gameShipNames.entries.associate {
        compactIdentifier(it.key.replace(shipNamePrefix, "")) to it.value
    }
    private val gameItemNames = gameItemNames.entries.associate {
        compactIdentifier(it.key.replace(itemNamePrefix, "")) to it.value
    }

    // Infer only unambiguous templates from short bilingual equipment names.
    // Keep an unlisted finish (e.g. F7C) verbatim inside the translated model.
    private val equipmentNames by lazy {
        val templates = mutableMapOf<Pair<String, String>, MutableSet<Pair<String, String>>>()
        val finishes = mutableMapOf<String, MutableSet<String>>()
        for ((key, translated) in translations) {
            if (key.length > 100) continue
            val name = quotedModel.matchEntire(key) ?: continue
            val zh = quotedTranslation.matchEntire(translated) ?: continue
            templates.getOrPut(name.groupValues[1] to name.groupValues[3]) { mutableSetOf() }
                .add(zh.groupValues[1] to zh.groupValues[3])
            finishes.getOrPut(name.groupValues[2]) { mutableSetOf() }.add(zh.groupValues[2])
        }
        templates to finishes
    }

    // Free text may contain both "to" and "special-edition". Never apply SKU rules here.
    internal fun translatePassage(value: String): String = translations[normalize(value)] ?: value

    private fun catalogName(key: String): String? {
        if (key.equals("Standalone Ships", true)) return "单船"
        if (key.equals("Constellation Mk V Centaurus", true) || key.equals("Constellation Centaurus", true))
            return "星座 Mk V 半人马座"
        translations[key]?.let { return it }
        if (key.length > 110) return null
        if (key.endsWith(" Paint") && !key.contains(" - ")) {
            val split = key.indexOf(" plus ")
            if (split > 0) {
                val model = key.substring(0, split)
                val finish = key.substring(split + 6)
                val ship = catalogName(model) ?: gameShipNames[compactIdentifier(model)] ?: model
                val paint = translations[finish] ?: (finish.removeSuffix(" Paint") + " 涂装")
                return "${ship}及$paint"
            }
        }
        annualReward.matchEntire(key)?.let { reward ->
            val year = reward.groupValues[1].ifBlank { reward.groupValues[2] }
            translations[key.replace(year, "2955")]?.takeIf { "2955" in it }?.let { return it.replace("2955", year) }
        }
        if ('\'' !in key && '"' !in key) return null
        val name = quotedModel.matchEntire(key) ?: return null
        val (templates, finishes) = equipmentNames
        val (prefix, suffix) = templates[name.groupValues[1] to name.groupValues[3]]?.singleOrNull() ?: return null
        val finish = name.groupValues[2]
        return prefix + "“" + (finishes[finish]?.singleOrNull() ?: finish) + "”" + suffix
    }

    override fun translate(value: String): String {
        val normalized = normalize(value)
        if (normalized.isBlank()) return value
        catalogName(normalized)?.let { return it }
        gameShipNames[compactIdentifier(normalized)]?.let { return it }
        val translated = normalized.split(" - ").joinToString(" - ") { part ->
            if (part.contains(" to ", true) && upgradeEdition.containsMatchIn(part)) translateUpgradePart(part)
            else part.split(" \u00b7 ").joinToString("  ") { segment ->
                catalogName(segment) ?: segment.split(" / ").joinToString(" / ") { term ->
                    catalogName(term) ?: term
                }
            }
        }
        return if (translated == normalized) value else translated
    }

    override fun translateGameItem(value: String): String {
        var key = value.lowercase(Locale.US)
        if (key.endsWith("_scitem")) key = key.dropLast(7)
        return itemNames["item_name$key"]
            ?: itemNames["item_name_$key"]
            ?: gameItemNames[compactIdentifier(key)]
            ?: commodityName(key)
            ?: translate(value)
    }

    private fun commodityName(key: String): String? {
        val slug = key.replace("(", "").replace(")", "").trim().replace(whitespace, "_")
        val entry = "items_commodities_$slug"
        return itemNames[entry] ?: itemNames["$entry,p"]
    }

    private fun compactIdentifier(value: String): String = value
        .lowercase(Locale.US)
        .filter(Char::isLetterOrDigit)

    private fun translateUpgradePart(value: String): String {
        val edition = when {
            value.contains("Warbond Edition", true) -> "战争债券版"
            value.contains("Standard Edition", true) -> "标准版"
            else -> ""
        }
        val core = value.replace(upgradeEdition, "").trim()
        val endpoints = core.split(upgradeSeparator, limit = 2)
        if (endpoints.size != 2) return translations[value] ?: value
        return "${translateShipName(endpoints[0])} 到 ${translateShipName(endpoints[1])}${edition.takeIf { it.isNotBlank() }?.let { " $it" }.orEmpty()}"
    }

    private fun translateShipName(value: String): String {
        val cleaned = value
            .replace(shipManufacturer, "")
            .replace("Mercury Star Runner", "Mercury", ignoreCase = true)
            .replace("ORIGIN 600i Exploration Module", "600i Explorer", ignoreCase = true)
            .replace("ORIGIN 600i Touring Module", "600i Touring", ignoreCase = true)
            .replace("Retaliator Base", "Retaliator", ignoreCase = true)
            .replace("Mole Carbon Edition", "Mole", ignoreCase = true)
            .replace("Genesis Starliner", "Genesis", ignoreCase = true)
            .replace("Hercules Starship", "", ignoreCase = true)
            .replace("Warbond Subscribers Edition", "Warbond Edition", ignoreCase = true)
            .replace("Subscribers Edition", "Standard Edition", ignoreCase = true)
            .replace(whitespace, " ").trim()
        return translations[value] ?: translations[cleaned] ?: value
    }

    private fun normalize(value: String): String {
        // Most catalogue keys already have single spaces and straight quotes.
        // Preserve those strings without creating matchers or replacement copies.
        if (value.isEmpty()) return value
        val needsNormalization = value.indices.any { index ->
            when (val ch = value[index]) {
                ' ' -> index == 0 || index == value.lastIndex || value[index - 1] == ' '
                '*', '‘', '’', '“', '”' -> true
                else -> ch.isWhitespace() || ch == '\u0085'
            }
        }
        if (!needsNormalization) return value
        return value.replace("\n", "").replace("*", "")
            .replace('‘', '\'').replace('’', '\'')
            .replace('“', '"').replace('”', '"')
            .replace(whitespace, " ").trim()
    }

    private companion object {
        val quotedModel = Regex("""([^'"]{2,70}?)\s+['"]([^'"]{1,35})['"]\s+([^'"]{1,35})""")
        val quotedTranslation = Regex("""([^“”"]*?)\s*[“"]([^“”"]+)[”"]\s*([^“”"]*)""")
        val annualReward = Regex("""(?:Luminalia (\d{4}) Day \d{1,2}|(\d{4}) Best in Show (?:Rewards?|Winner Reward|Paint|Pennant|Poster|Collection))""")
        val whitespace = Regex("\\s+")
        val shipNamePrefix = Regex("(?i)^event_shipname_")
        val itemNamePrefix = Regex("(?i)^itemname_")
        val upgradeEdition = Regex("(?i)\\s+(Warbond|Standard) Edition\\s*$")
        val upgradeSeparator = Regex("(?i)\\s+to\\s+")
        val shipManufacturer = Regex("(?i)\\b(Banu|Drake|Crusader|Argo|Esperia|CNOU|Aegis|Anvil|RSI)\\b")
        val corrections = mapOf(
            "Cargo Career Kit" to "货运职业套装",
            "Touring" to "巡游", "Luxury" to "豪华", "Interdiction" to "拦截",
            "Perseus" to "RSI 英仙座",
            "RSI Perseus" to "RSI 英仙座",
            "Polaris" to "RSI 北极星",
            "RSI Polaris" to "RSI 北极星",
            "Beanie Bundle" to "毛线帽套装",
            "Chiron Foundation Armor" to "凯龙奠基节装甲",
            "L-22 Alpha Wolf" to "L-22 阿尔法狼",
            "Dynasty Paint" to "王朝涂装",
            "Origin Jumpworks" to "起源悦动",
            "Aegis Dynamics" to "圣盾动力", "Anvil Aerospace" to "铁砧航空航天",
            "Drake Interplanetary" to "德雷克星际", "Crusader Industries" to "十字军工业",
            "Roberts Space Industries" to "罗伯特太空工业", "ARGO Astronautics" to "阿尔戈航天",
            "Consolidated Outland" to "联合外域", "MISC" to "武藏星航", "Mirai" to "未来",
            "Esperia" to "埃斯佩里亚", "Banu" to "巴努", "Gatac Manufacture" to "盖塔克制造",
            "Interceptor" to "截击机",
            "Roberts Space Industries (RSI)" to "罗伯特太空工业 (RSI)",
            "Package" to "游戏包",
            "Citizen Starter Pack" to "公民新手包",
            "Skin" to "涂装",
            "Exploration" to "探索",
            "Starter / Pathfinder" to "新手 / 探路者",
            "Combat" to "战斗",
            "Light Fighter" to "轻型战斗机",
            "Transporter" to "运输舰",
            "Luxury Touring" to "豪华巡游",
            "Light Freight" to "轻型货运",
            "Medium Freight" to "中型货运",
            "Heavy Freight" to "重型货运",
            "Bubble" to "球形护盾", "Quadrant" to "象限护盾",
            "Competition" to "竞速", "Destroyer" to "驱逐舰", "Ground" to "地面载具",
            "Gunship" to "炮艇", "Industrial" to "工业", "Multi-Role" to "多用途",
            "Snub Fighter" to "短程战斗机", "Starter" to "新手", "Support" to "支援",
            "Small" to "小型", "Medium" to "中型", "Large" to "大型", "Capital" to "主力级",
            "flight-ready" to "可飞行", "in-concept" to "概念设计", "in-production" to "生产中",
            "This is not a GAME PACKAGE. Please note a GAME PACKAGE is required to play the game and fly or access your ships." to "此商品不含游戏资格，进入游戏需要另购游戏包。",
        )
    }
}
