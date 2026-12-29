package com.refuge.next.flutter

import android.app.Activity
import android.app.KeyguardManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume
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

internal class RefugeData(val activity: FlutterFragmentActivity, onDictionaryUpdated: (Int) -> Unit, onPublicCatalog: (String) -> Unit, val reclaimProgress: (Long, Int) -> Unit) {
    val context = activity.applicationContext
    val game = GameTelemetry()
    val auth = RsiAuthDataSource(context)
    val settings = PreferencesSettingsRepository(context)
    private val cache by lazy { ProductionCacheDataSource(context) }
    val translation by lazy { ProductionTranslationRepository(context, onDictionaryUpdated).also { it.checkForUpdates() } }
    private val placeholder = 0
    private val hero = R.drawable.m80_hero
    val hangar by lazy { RsiLiveHangarRepository(context, auth, ProductionHangarRepository(placeholder, hero, cache), placeholder, hero, translation) }
    val buyback by lazy { RsiLiveBuybackRepository(context, auth, ProductionBuybackRepository(hero, placeholder, cache), placeholder, translation) }
    val logs by lazy { RsiLiveHangarLogRepository(context, auth, translation, ProductionHangarLogRepository(cache)) }
    val ccu by lazy { RsiLiveCcuRepository(context, auth, hangar, ProductionCcuRepository(cache, hero, placeholder), placeholder) }
    val store by lazy { RsiLiveStoreRepository(context, auth, ProductionCatalogStoreRepository(cache), translation, onPublicCatalog = onPublicCatalog) }
    val purchases by lazy { RsiLiveCcuPurchaseRepository(context, auth) }
    val market by lazy { MarketRepository(context) }
    val terminal by lazy { WikiTerminalRepository(context, translation, ProductionTerminalRepository(cache)) }
    val profile by lazy { RsiLiveProfileRepository(context, auth, ProductionProfileRepository(cache), hangar) }
    private val friends by lazy { SpectrumFriends(auth) }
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
    private val gifts by lazy { RsiGiftRepository(auth) }
    private val hangarUi by lazy { HangarUiBridge(this) }
    private val storeUi by lazy { StoreUiBridge(this) }
    private val secondary by lazy { SecondaryUiBridge(this) }
    private var pending: CompletableDeferred<ActivityResult>? = null
    private var checkingDevice = false
    private val systemUi = activity.registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        pending?.complete(it)
    }

    private suspend fun launch(intent: Intent): ActivityResult = withContext(Dispatchers.Main.immediate) {
        check(pending == null && !checkingDevice) { "请先完成当前操作" }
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
    suspend fun authorizePledge(reclaim: Boolean = false): Boolean = withContext(Dispatchers.Main.immediate) {
        check(!checkingDevice && pending == null) { "请先完成当前操作" }
        check(context.getSystemService(KeyguardManager::class.java).isDeviceSecure) { "请先设置设备锁屏密码" }
        val en = settings.load().english
        val title = if (reclaim) {
            if (en) "Confirm exchange" else "确认回收"
        } else if (en) "Confirm hangar action" else "确认机库操作"
        val prompt = BiometricPrompt.Builder(activity).setTitle(title).apply {
            if (Build.VERSION.SDK_INT >= 30) {
                setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG or
                    BiometricManager.Authenticators.DEVICE_CREDENTIAL)
            } else {
                setDeviceCredentialAllowed(true)
            }
        }.build()
        checkingDevice = true
        try {
            // A late result belongs only to this attempt, never to a document
            // picker, another pledge, or a subsequent account.
            withTimeoutOrNull(65_000) {
                suspendCancellableCoroutine<Boolean> { reply ->
                    val signal = CancellationSignal()
                    reply.invokeOnCancellation { signal.cancel() }
                    prompt.authenticate(signal, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                            if (reply.isActive) reply.resume(true)
                        }
                        override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                            if (reply.isActive) reply.resume(false)
                        }
                    })
                }
            } ?: false
        } finally {
            checkingDevice = false
        }
    }

    fun initial(): Map<String, Any?> {
        val s = settings.load()
        return mapOf("authenticated" to (auth.session()?.isAuthenticated == true),
            "localFontDirectory" to context.filesDir.resolve("typefaces").absolutePath,
            "bundledTypefaces" to (BuildConfig.BUILD_TYPE == "personal"),
            "accent" to s.accent, "dark" to s.darkTheme, "glass" to s.opticalGlass, "doubleGlass" to s.doubleLayerGlass,
            "pureBlack" to s.pureBlack, "customColors" to s.customColors, "followSystem" to s.followSystem, "english" to s.english, "motion" to s.motionEnabled, "translation" to s.translationEnabled, "emailDraft" to auth.loginEmailDraft(),
            "recoveryStep" to auth.recoveryStep?.name, "remember" to auth.rememberForDraft())
    }

    private fun updateSettings(a: Map<String, Any?>): Map<String, Any?> = synchronized(settings) {
        val s = settings.load()
        if (a.isNotEmpty()) settings.save(s.copy(
            pureBlack = a["pureBlack"] as? Boolean ?: s.pureBlack,
            customColors = parseAccentPalette(a["customColors"], s.customColors),
            followSystem = a["followSystem"] as? Boolean ?: s.followSystem,
            english = a["english"] as? Boolean ?: s.english, accent = a["accent"] as? String ?: s.accent, darkTheme = a["dark"] as? Boolean ?: s.darkTheme, opticalGlass = a["glass"] as? Boolean ?: s.opticalGlass,
            doubleLayerGlass = a["doubleGlass"] as? Boolean ?: s.doubleLayerGlass, motionEnabled = a["motion"] as? Boolean ?: s.motionEnabled,
            translationEnabled = a["translation"] as? Boolean ?: s.translationEnabled))
        initial()
    }

    suspend fun call(method: String, a: Map<String, Any?>): Any? {
        if (method in setOf("hangar.list", "store.products", "terminal.list", "profile.get")) translation.checkForUpdates()
        val generation = if (method.startsWith("hangar.") || method.startsWith("profile.") || method.startsWith("store."))
            auth.session()?.generation else null
        return try {
            dispatch(method, a)
        } catch (expired: RsiWebSessionExpired) {
            NetworkDiagnostics.session(true)
            generation?.let(store::requirePublicCatalog)
            throw expired
        }
    }

    private suspend fun dispatch(method: String, a: Map<String, Any?>): Any? = when (method) {
        "app.settings", "settings.update" -> updateSettings(a)
        "settings.info" -> mapOf("version" to BuildConfig.VERSION_NAME, "remember" to auth.remembersPassword())
        "diagnostics.check" -> NetworkDiagnostics.check()
        "diagnostics.lines" -> NetworkDiagnostics.report(context)
        "diagnostics.clear" -> { NetworkDiagnostics.clear(); true }
        "diagnostics.export" -> createDocument("text/plain","Refuge-network.txt")?.let { uri ->
            checkNotNull(context.contentResolver.openOutputStream(uri,"wt")).bufferedWriter().use {
                it.write(NetworkDiagnostics.report(context))
            }
            true
        } ?: false
        "game.saved" -> context.getSharedPreferences("instruments",0).getString("host","")
        "game.connect" -> {
            val host = a.string("host")
            game.connect(host,a.string("phrase"))
            context.getSharedPreferences("instruments",0).edit().putString("host",host).apply()
            true
        }
        "game.read" -> game.snapshot()
        "game.stop" -> { game.close(); true }
        "game.controls" -> game.controls()
        "game.trigger" -> game.trigger(a.string("name"))
        "app.recoverSession" -> auth.recoverForUi()
        "app.forgetPassword" -> { auth.forgetPassword(); true }
        "app.cancelChallenge" -> { auth.cancelChallenge(); true }
        "tools.friendSearch" -> friends.search(a.string("query"))
        "tools.friendRequest" -> friends.send(a.string("ticket"))
        "tools.gifts" -> gifts.load()
        "tools.claimGift" -> gifts.claim(a.string("id"))
        "settings.licenses" -> mapOf("licenses" to context.assets.list("licenses").orEmpty().sorted().map { file ->
            mapOf("name" to file.removeSuffix(".txt"), "text" to context.assets.open("licenses/"+file).bufferedReader().use { it.readText() })
        })
        "settings.clearCache" -> { settings.clearLocalCache(); true }
        "app.logout" -> { auth.signOut(); cart; true }
        "app.login", "app.verify", "app.recoveryCaptcha" -> {
            val response = if (method == "app.verify") auth.verifyCode(a["code"] as String)
                else if (method == "app.recoveryCaptcha") auth.answerCaptcha(a.string("captcha")) else {
                val email = (a["email"] as String).trim()
                auth.saveLoginEmailDraft(email)
                auth.signIn(email, a["password"] as String, a["captcha"] as? String, a["remember"] == true)
            }
            if (response.step == RsiLoginStep.FAILED) NetworkDiagnostics.session(false)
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
