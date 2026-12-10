package com.refuge.next.flutter

import android.app.Activity
import android.app.KeyguardManager
import android.content.Intent
import android.net.Uri
import androidx.activity.result.ActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import com.refuge.next.BuildConfig
import com.refuge.next.R
import com.refuge.next.data.*
import io.flutter.embedding.android.FlutterFragmentActivity
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal class RefugeData(val activity: FlutterFragmentActivity) {
    val context = activity.applicationContext
    val auth = RsiAuthDataSource(context)
    val settings = PreferencesSettingsRepository(context)
    private val cache by lazy { ProductionCacheDataSource(context) }
    val translation by lazy { ProductionTranslationRepository(context).also { it.checkForUpdates() } }
    private val placeholder = R.drawable.ship_placeholder
    private val hero = R.drawable.m80_hero
    val hangar by lazy { RsiLiveHangarRepository(context, auth, ProductionHangarRepository(placeholder, hero, cache), placeholder, hero, translation) }
    val buyback by lazy { RsiLiveBuybackRepository(context, auth, ProductionBuybackRepository(hero, placeholder, cache), placeholder, translation) }
    val logs by lazy { RsiLiveHangarLogRepository(context, auth, translation, ProductionHangarLogRepository(cache)) }
    val ccu by lazy { RsiLiveCcuRepository(context, auth, hangar, ProductionCcuRepository(cache, hero, placeholder), placeholder) }
    val store by lazy { RsiLiveStoreRepository(context, auth, ProductionCatalogStoreRepository(cache), translation) }
    val purchases by lazy { RsiLiveCcuPurchaseRepository(context, auth) }
    val terminal by lazy { WikiTerminalRepository(context, translation, ProductionTerminalRepository(cache)) }
    val profile by lazy { RsiLiveProfileRepository(context, auth, ProductionProfileRepository(cache), hangar) }
    val tools by lazy { RsiLiveUtilityRepository(auth, ProductionUtilityRepository(cache)) }
    val presence by lazy { UserStatusSource(context) }
    private var cartAccount: String? = null
    private var cartValue = InMemoryCartRepository()
    val cart: InMemoryCartRepository get() = synchronized(this) {
        val account = auth.currentAccountSnapshotKey()
        if (cartAccount != account) {
            cartAccount = account
            cartValue = InMemoryCartRepository()
        }
        cartValue
    }
    private val hangarUi by lazy { HangarUiBridge(this) }
    private val storeUi by lazy { StoreUiBridge(this) }
    private val secondary by lazy { SecondaryUiBridge(this) }
    private var pending: CompletableDeferred<ActivityResult>? = null
    private val systemUi = activity.registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        pending?.complete(it)
    }

    private suspend fun launch(intent: Intent): ActivityResult = withContext(Dispatchers.Main.immediate) {
        check(pending == null) { "请先完成当前操作" }
        val request = CompletableDeferred<ActivityResult>()
        pending = request
        try { systemUi.launch(intent); request.await() } finally { pending = null }
    }
    suspend fun createDocument(mime: String, name: String): Uri? = launch(
        Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(mime).putExtra(Intent.EXTRA_TITLE, name)
    ).takeIf { it.resultCode == Activity.RESULT_OK }?.data?.data

    suspend fun openDocument(mime: String): Uri? = launch(
        Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(mime)
    ).takeIf { it.resultCode == Activity.RESULT_OK }?.data?.data

    @Suppress("DEPRECATION")
    suspend fun authorizePledge(): Boolean {
        val guard = context.getSystemService(KeyguardManager::class.java)
        check(guard.isDeviceSecure) { "请先设置设备锁屏密码" }
        val intent = guard.createConfirmDeviceCredentialIntent("确认机库操作", null) ?: return false
        return launch(intent).resultCode == Activity.RESULT_OK
    }

    fun initial(): Map<String, Any?> {
        val s = settings.load()
        return mapOf("authenticated" to (auth.session()?.isAuthenticated == true),
            "localFontDirectory" to context.filesDir.resolve("typefaces").absolutePath,
            "accent" to s.accent, "dark" to s.darkTheme, "glass" to s.opticalGlass, "doubleGlass" to s.doubleLayerGlass,
            "followSystem" to s.followSystem, "english" to s.english, "motion" to s.motionEnabled, "translation" to s.translationEnabled, "emailDraft" to auth.loginEmailDraft())
    }

    private fun updateSettings(a: Map<String, Any?>): Map<String, Any?> = synchronized(settings) {
        val s = settings.load()
        if (a.isNotEmpty()) settings.save(s.copy(
            followSystem = a["followSystem"] as? Boolean ?: s.followSystem,
            english = a["english"] as? Boolean ?: s.english, accent = a["accent"] as? String ?: s.accent, darkTheme = a["dark"] as? Boolean ?: s.darkTheme, opticalGlass = a["glass"] as? Boolean ?: s.opticalGlass,
            doubleLayerGlass = a["doubleGlass"] as? Boolean ?: s.doubleLayerGlass, motionEnabled = a["motion"] as? Boolean ?: s.motionEnabled,
            translationEnabled = a["translation"] as? Boolean ?: s.translationEnabled))
        initial()
    }

    suspend fun call(method: String, a: Map<String, Any?>): Any? {
        if (method in setOf("hangar.list", "store.products", "terminal.list", "profile.get")) translation.checkForUpdates()
        return dispatch(method, a)
    }

    private suspend fun dispatch(method: String, a: Map<String, Any?>): Any? = when (method) {
        "app.settings", "settings.update" -> updateSettings(a)
        "settings.info" -> mapOf("version" to BuildConfig.VERSION_NAME, "fontInstalled" to context.filesDir.resolve("typefaces/active").isFile)
        "settings.licenses" -> mapOf("licenses" to context.assets.list("licenses").orEmpty().sorted().map { file ->
            mapOf("name" to file.removeSuffix(".txt"), "text" to context.assets.open("licenses/"+file).bufferedReader().use { it.readText() })
        })
        "settings.importTypefaces" -> {
            val choice = launch(Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                .setType("*/*").putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true))
            val picked = choice.data
            val files = if (choice.resultCode != Activity.RESULT_OK || picked == null) emptyList()
                else picked.clipData?.let { clips -> (0 until clips.itemCount).map { clips.getItemAt(it).uri } }
                    ?: listOfNotNull(picked.data)
            if (files.isNotEmpty()) withContext(Dispatchers.IO) { com.refuge.next.ImportedTypefaces.install(context, files) }
            files.isNotEmpty()
        }
        "settings.clearCache" -> { settings.clearLocalCache(); true }
        "app.logout" -> { auth.logout(); cart; true }
        "app.login", "app.verify" -> {
            val response = if (method == "app.verify") auth.verifyCode(a["code"] as String) else {
                val email = (a["email"] as String).trim()
                auth.saveLoginEmailDraft(email)
                auth.login(email, a["password"] as String, a["captcha"] as? String)
            }
            mapOf("step" to response.step.name, "message" to response.message, "retryCaptcha" to response.retryCaptcha)
        }
        "app.captcha" -> auth.captcha()
        "app.emailDraft" -> { auth.saveLoginEmailDraft(a["email"] as String); true }
        "app.openUrl" -> {
            val address = Uri.parse(a["url"] as String)
            require(address.scheme.equals("https", true) && !address.host.isNullOrBlank()) { "链接无效" }
            withContext(Dispatchers.Main) { activity.startActivity(Intent(Intent.ACTION_VIEW, address)) }; true
        }
        else -> when (method.substringBefore('.')) {
            "hangar" -> hangarUi.call(method, a)
            "store" -> storeUi.call(method, a)
            else -> secondary.call(method, a)
        }
    }
}
