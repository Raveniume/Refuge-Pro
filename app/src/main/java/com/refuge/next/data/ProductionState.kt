package com.refuge.next.data

import android.content.Context
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.nio.file.Files
import java.nio.file.LinkOption

/**
 * The production build is deliberately offline-first. This manifest identifies
 * the bundled, versioned legacy-cache import used by the repositories, so the
 * UI never needs to know whether a future network refresh was available.
 */
data class ProductionCacheManifest(
    val version: String,
    val source: String,
    val refreshedAt: String,
) {
    val label: String
        get() = "$version  $refreshedAt"
}

val productionCacheManifest = ProductionCacheManifest(
    version = "legacy-cache-v1",
    source = "RefugeNext legacy API/cache contract",
    refreshedAt = "2026-08-20",
)

data class AppSettings(
    val darkTheme: Boolean = true,
    val translationEnabled: Boolean = true,
    val doubleLayerGlass: Boolean = false,
    val motionEnabled: Boolean = true,
    val opticalGlass: Boolean = true,
    val accent: String = "blue",
    val english: Boolean = false,
    val followSystem: Boolean = false,
    val pureBlack: Boolean = true,
    val customColors: List<String> = emptyList(),
)

private val accentHex = Regex("#[A-Fa-f0-9]{6}")
internal fun parseAccentPalette(raw: Any?, fallback: List<String> = emptyList()): List<String> {
    val values = raw as? List<*> ?: return fallback
    val colors = linkedSetOf<String>()
    for (value in values) {
        if (value is String && accentHex.matches(value)) colors.add(value.uppercase(java.util.Locale.ROOT))
    }
    return colors.toList()
}

internal data class AppSettingsMigration(
    val settings: AppSettings,
    val obsoleteKeys: Set<String>,
)

internal fun migrateAppSettings(values: Map<String, *>): AppSettingsMigration = AppSettingsMigration(
    settings = AppSettings(
        darkTheme = values[KEY_DARK_THEME] as? Boolean ?: true,
        translationEnabled = values[KEY_TRANSLATION_ENABLED] as? Boolean ?: true,
        doubleLayerGlass = values[KEY_DOUBLE_LAYER_GLASS] as? Boolean ?: false,
        motionEnabled = values[KEY_MOTION_ENABLED] as? Boolean ?: true,
        english = values["english_interface"] == true,
        pureBlack = values["pure_black"] as? Boolean ?: true,
        customColors = parseAccentPalette((values["custom_colors"] as? String)?.split(',')),
        followSystem = values["appearance_system"] == true,
        accent = values["theme_accent"] as? String ?: "blue",
        opticalGlass = values[KEY_OPTICAL_GLASS] as? Boolean ?: true,
    ),
    obsoleteKeys = LEGACY_SETTINGS_KEYS.filterTo(linkedSetOf()) { it in values },
)

interface SettingsRepository {
    fun load(): AppSettings
    fun save(settings: AppSettings)
    suspend fun clearLocalCache()
}

/** Small SharedPreferences adapter; account and hangar records are never removed. */
class PreferencesSettingsRepository(context: Context) : SettingsRepository {
    private val appContext = context.applicationContext
    private val preferences = context.getSharedPreferences("refuge_settings", Context.MODE_PRIVATE)

    override fun load(): AppSettings {
        val migration = migrateAppSettings(preferences.all)
        if (migration.obsoleteKeys.isNotEmpty()) {
            preferences.edit().also { editor ->
                migration.obsoleteKeys.forEach(editor::remove)
            }.apply()
        }
        return migration.settings
    }

    override fun save(settings: AppSettings) {
        preferences.edit()
            .putString("theme_accent", settings.accent)
            .putBoolean("english_interface", settings.english)
            .putBoolean("appearance_system", settings.followSystem)
            .putBoolean("pure_black", settings.pureBlack)
            .putString("custom_colors", settings.customColors.joinToString(","))
            .putBoolean(KEY_DARK_THEME, settings.darkTheme)
            .putBoolean(KEY_TRANSLATION_ENABLED, settings.translationEnabled)
            .putBoolean(KEY_DOUBLE_LAYER_GLASS, settings.doubleLayerGlass)
            .putBoolean(KEY_MOTION_ENABLED, settings.motionEnabled)
            .putBoolean(KEY_OPTICAL_GLASS, settings.opticalGlass)
            .remove(KEY_SYNC_LOGS)
            .remove(KEY_LOCAL_ONLY)
            .apply()
    }

    override suspend fun clearLocalCache() = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
        // Coil 3 used this flat DiskLruCache before the Flutter migration.
        val images = appContext.cacheDir.toPath().resolve("coil3_disk_cache")
        if (Files.isDirectory(images, LinkOption.NOFOLLOW_LINKS)) {
            Files.newDirectoryStream(images).use { entries ->
                entries.filter { Files.isRegularFile(it, LinkOption.NOFOLLOW_LINKS) }
                    .forEach { Files.deleteIfExists(it) }
            }
        }
        preferences.edit().remove(KEY_LAST_CLEAR).putLong(KEY_LAST_CLEAR, System.currentTimeMillis()).apply()
    }

    companion object {
        private const val KEY_LAST_CLEAR = "last_cache_clear"
    }
}

private const val KEY_DARK_THEME = "dark_theme"
private const val KEY_TRANSLATION_ENABLED = "translation_enabled"
private const val KEY_DOUBLE_LAYER_GLASS = "double_layer_glass"
private const val KEY_MOTION_ENABLED = "motion_enabled"
private const val KEY_OPTICAL_GLASS = "optical_glass"
private const val KEY_SYNC_LOGS = "sync_logs"
private const val KEY_LOCAL_ONLY = "local_only"
private val LEGACY_SETTINGS_KEYS = setOf(KEY_SYNC_LOGS, KEY_LOCAL_ONLY)

enum class UserPresence(
    val label: String,
    /** Value accepted by RSI Spectrum's member presence endpoint. */
    val remoteValue: String,
) {
    ONLINE("在线", "online"),
    AWAY("离开", "away"),
    DO_NOT_DISTURB("请勿打扰", "do_not_disturb"),
    PLAYING("游戏中", "playing"),
    INVISIBLE("隐身", "invisible");

    companion object {
        fun fromRemote(value: String?): UserPresence? = when (value?.trim()?.lowercase()) {
            "online", "available" -> ONLINE
            "away", "afk" -> AWAY
            "do_not_disturb", "dnd" -> DO_NOT_DISTURB
            "playing", "in_game" -> PLAYING
            "invisible", "offline" -> INVISIBLE
            else -> null
        }
    }
}

internal fun spectrumPreference(response: org.json.JSONObject): UserPresence? {
    val data = response.optJSONObject("data") ?: return null
    if (response.optInt("success") != 1 || data.optJSONObject("member")?.isNull("id") != false) return null
    return UserPresence.fromRemote(data.optJSONObject("settings")?.optString("presence_status"))
}

internal data class PresenceSnapshot(val value: UserPresence, val revision: Long, val pending: Boolean)

/** Scope cached selections and retries to the RSI account that made the choice. */
internal class UserStatusSource(context: Context) {
    private val prefs = context.getSharedPreferences("refuge_presence", Context.MODE_PRIVATE)
    private val lock = Mutex()

    fun cached(owner: String?): PresenceSnapshot = synchronized(prefs) {
        val value = owner?.let { prefs.getString("status:$it", null) } ?: prefs.getString("presence", null)
        PresenceSnapshot(UserPresence.entries.find { it.name == value } ?: UserPresence.ONLINE,
            prefs.getLong("revision:$owner", 0), prefs.getBoolean("pending:$owner", false))
    }

    private fun store(owner: String, value: UserPresence, pending: Boolean): PresenceSnapshot = synchronized(prefs) {
        val previous = cached(owner)
        if (previous.value == value && previous.pending == pending && prefs.contains("status:$owner")) return previous
        val revision = previous.revision + 1
        prefs.edit().putString("status:$owner", value.name).putLong("revision:$owner", revision)
            .putBoolean("pending:$owner", pending).remove("presence").remove("pending_sync").apply()
        PresenceSnapshot(value, revision, pending)
    }

    suspend fun refresh(auth: RsiAuthDataSource, selection: UserPresence? = null): PresenceSnapshot {
        val session = auth.session() ?: error("请先登录 RSI")
        val owner = accountSnapshotKey(session.email)
        return lock.withLock {
            fun sameAccount() = check(auth.session()?.generation == session.generation &&
                auth.currentAccountSnapshotKey() == owner) { "账户已切换" }
            sameAccount()
            var current = if (selection != null) store(owner, selection, true) else cached(owner)
            try {
                val read = spectrumPreference(auth.spectrumIdentify())
                sameAccount()
                when {
                    current.pending && read != current.value -> {
                        val accepted = auth.setSpectrumPresenceStatus(current.value.remoteValue, session.generation)
                        sameAccount()
                        if (accepted && spectrumPreference(auth.spectrumIdentify()) == current.value) {
                            sameAccount()
                            current = store(owner, current.value, false)
                        }
                    }
                    read != null -> current = store(owner, read, false)
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                sameAccount()
            }
            current
        }
    }
}
