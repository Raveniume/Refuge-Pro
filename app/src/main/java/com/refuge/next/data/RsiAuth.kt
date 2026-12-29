package com.refuge.next.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject

internal class RsiStoreThrottled : IllegalStateException("商店刷新过于频繁，请稍后再试")

/** Persisted RSI session. The optional encrypted sign-in secret is kept separate. */
data class RsiSession(
    val email: String,
    val device: String,
    val token: String,
    val accountAuth: String = "",
    val csrf: String = "",
    val accountAuthPath: String = "/",
    val accountAuthExpiresAt: Long = Long.MAX_VALUE,
    val generation: Long = 0,
    val tokenRevision: Long = 0,
    val deviceRevision: Long = 0,
    val authRevision: Long = 0,
    val siteCookies: Map<String, RsiSiteCookie> = emptyMap(),
) {
    val isAuthenticated: Boolean get() = token.isNotBlank() && device.isNotBlank()
}

enum class RsiLoginStep { AUTHENTICATED, NEED_CODE, NEED_CAPTCHA, FAILED }

data class RsiLoginResult(
    val step: RsiLoginStep,
    val message: String,
    val session: RsiSession? = null,
    val retryCaptcha: Boolean = false,
) {
    val success: Boolean get() = step == RsiLoginStep.AUTHENTICATED
}

interface RsiAuthRepository {
    fun session(): RsiSession?
    suspend fun login(email: String, password: String, captcha: String? = null): RsiLoginResult
    suspend fun verifyCode(code: String): RsiLoginResult
    suspend fun captcha(): ByteArray?
    fun logout()
}

/**
 * Small, dependency-light port of RefugeNext's RsiApiClient login contract.
 * It keeps the original endpoints and cookie/token semantics while leaving
 * all purchase/mutation requests behind explicit production UI confirmation.
 */
class RsiAuthDataSource(context: Context) : RsiAuthRepository, CatalogCartGateway {
    private val prefs = context.getSharedPreferences("refuge_rsi_session", Context.MODE_PRIVATE)

    private val vault = RsiRememberedLogin()
    private var pendingEnvelope: String? = null
    private var pendingGeneration = -1L
    private var restoring: RsiSession? = null
    @Volatile var recoveryStep: RsiLoginStep? = null
        private set

    fun remembersPassword() = prefs.contains(KEY_SECRET) && session() != null
    internal fun rememberedReclaimPassword(account: String, generation: Long): String? {
        val active = session()?.takeIf { it.isAuthenticated && it.generation == generation &&
            accountSnapshotKey(it.email) == account } ?: return null
        val envelope = prefs.getString(KEY_SECRET, null) ?: return null
        val value = try { vault.open(active.email, envelope) } catch (_: Exception) { return null }
        return value.takeIf { it.isNotBlank() && session()?.generation == generation &&
            currentAccountSnapshotKey() == account && prefs.getString(KEY_SECRET, null) == envelope }
    }

    fun rememberForDraft(): Boolean = remembersPassword() &&
        session()?.email?.equals(loginEmailDraft(), ignoreCase = true) == true

    internal suspend fun signOut() = signInLock.withLock { logout() }

    fun loginEmailDraft(): String = if (recoveryStep != null) session()?.email.orEmpty()
        else prefs.getString(KEY_LOGIN_EMAIL_DRAFT, "").orEmpty().ifBlank { session()?.email.orEmpty() }

    suspend fun forgetPassword() = signInLock.withLock {
        clearChallenge()
        check(prefs.edit().remove(KEY_SECRET).remove(KEY_RETRY_AT).commit())
    }

    suspend fun cancelChallenge() = signInLock.withLock { clearChallenge() }

    private fun clearChallenge() {
        recoveryStep = null
        restoring = null
        pendingEnvelope = null
        pendingGeneration = -1L
        challengeJar.clear()
        pendingEmail = ""
        pendingDevice = ""
        pendingToken = ""
        cookieToken = ""
        cookieDevice = ""
        loginSiteCookies.clear()
    }

    fun saveLoginEmailDraft(email: String) {
        prefs.edit().putString(KEY_LOGIN_EMAIL_DRAFT, email.trim()).apply()
    }
    /**
     * RSI's image-CAPTCHA flow is stateful: the CAPTCHA response establishes a
     * short-lived challenge cookie that must be sent with the following sign-in
     * request. Keep those cookies in the same in-memory client session rather
     * than relying on a new request having no cookie context.
     */
    private val cookieJar = RsiCookieJar(sessionProvider = ::session)
    private val challengeJar = RsiCookieJar(keepChallengeCredentials = true) { null }
    // Reading the local account to draw the first frame does not need a TLS client.
    private val client by lazy { OkHttpClient.Builder().recordNetwork()
        .cookieJar(cookieJar)
        .addNetworkInterceptor { chain ->
            val request = chain.request()
            val captured = request.tag(RsiSession::class.java)
            val outgoing = when {
                !isRsiOrigin(request.url) -> request.newBuilder()
                    .removeHeader("Cookie").removeHeader("x-rsi-token").removeHeader("x-rsi-device")
                    .removeHeader("x-csrf-token").build()
                captured != null -> {
                    if (session()?.generation != captured.generation) throw java.io.IOException("RSI 账户已切换")
                    val cookies = cookieJar.forSession(request.url, captured)
                    request.newBuilder().header("Cookie", cookies.joinToString("; ") { "${it.name}=${it.value}" }).build()
                }
                else -> request
            }
            chain.proceed(outgoing)
        }
        .build() }
    private val challengeClient by lazy { client.newBuilder().cookieJar(challengeJar)
        .followRedirects(false).followSslRedirects(false).retryOnConnectionFailure(false).build() }
    private val anonymousStoreClient by lazy { client.newBuilder().cookieJar(CookieJar.NO_COOKIES).build() }
    private val jsonType = "application/json; charset=utf-8".toMediaType()
    private val upgradeMutation = Mutex()
    @Volatile internal var lastWebExchangeStatus: String = "not-attempted"
        private set

    suspend fun applyOwnedUpgrade(request: ApplyOwnedUpgradeRequest, password: String): UpgradeActionResult =
        upgradeMutation.withLock {
            val body = request.body(password)
            withContext(Dispatchers.IO + kotlinx.coroutines.NonCancellable) {
                val key = "upgrade_pending:${request.expectedAccount}:${request.upgradeId}"
                submitUpgradeOnce(
                    validate = {
                        check(currentAccountSnapshotKey() == request.expectedAccount) { "账户已变更，请重新确认" }
                        check(!prefs.contains(key)) { "该升级已有提交记录，请先核对机库" }
                        refreshCsrfToken()
                    },
                    markPending = { check(prefs.edit().putString(key, "pending").commit()) },
                    send = { upgradeAcknowledgement(mutationPost("api/account/applyUpgrade", JSONObject(body), request.expectedAccount).optInt("success", Int.MIN_VALUE)) },
                    markConfirmed = { check(prefs.edit().putString(key, "confirmed").commit()) },
                    clearRejected = { check(prefs.edit().remove(key).commit()) },
                )
            }
        }

    /** Adds one confirmed CCU. Never clears unrelated cart items or submits payment. */
    internal suspend fun upgradeCartQuantity(quote: UpgradePriceQuote, owner: String): Int = withContext(Dispatchers.IO) {
        check(currentAccountSnapshotKey() == owner) { "账户已变更，请重新选择升级" }
        val active = refreshCsrfToken()
        val response = accountReadWithRenewal(active, """
            query UpgradeCartContents {
              account { isAnonymous ... on RsiAuthenticatedAccount { email nickname username } }
              store(name: "pledge") { cart { lineItems { qty ... on ShipUpgradeLineItem {
                upgrade { fromShipId toShipId toSkuId }
              } } } }
            }
        """.trimIndent())
        check((response.optJSONArray("errors")?.length() ?: 0) == 0) { "官网购物车暂时无法读取" }
        check(currentAccountSnapshotKey() == owner && authenticatedAccountRead(response, active)) { "无法读取购物车，请重新登录 RSI" }
        val rows = response.getJSONObject("data").getJSONObject("store").getJSONObject("cart").getJSONArray("lineItems")
        (0 until rows.length()).sumOf { index ->
            val row = rows.getJSONObject(index)
            val item = row.optJSONObject("upgrade")
            if (item != null && item.optInt("fromShipId") == quote.sourceShipId &&
                item.optInt("toShipId") == quote.targetShipId && item.optInt("toSkuId") == quote.skuId) row.getInt("qty") else 0
        }
    }

    private fun pendingUpgradeKey(quote: UpgradePriceQuote, owner: String) =
        "upgrade_cart_pending:$owner:${quote.sourceShipId}:${quote.skuId}"

    internal fun upgradeNeedsCartReview(quote: UpgradePriceQuote, owner: String) =
        prefs.contains(pendingUpgradeKey(quote, owner))

    internal suspend fun acknowledgeUpgradeReview(quote: UpgradePriceQuote, owner: String) = upgradeMutation.withLock {
        upgradeCartQuantity(quote, owner)
        check(prefs.edit().remove(pendingUpgradeKey(quote, owner)).commit())
    }

    suspend fun addUpgradeToCart(quote: UpgradePriceQuote, expectedAccount: String): UpgradeActionResult =
        upgradeMutation.withLock { withContext(Dispatchers.IO + kotlinx.coroutines.NonCancellable) {
            require(quote.sourceShipId > 0 && quote.skuId > 0 && quote.upgradePrice > 0)
            val key = pendingUpgradeKey(quote, expectedAccount)
            if (upgradeCartQuantity(quote, expectedAccount) > 0) {
                prefs.edit().remove(key).apply()
                return@withContext UpgradeActionResult(UpgradeActionStatus.CONFIRMED, "官网购物车中已有此升级")
            }
            check(!prefs.contains(key)) { "再加一次前，请先查看官网购物车" }
            prepareUpgradeContext()
            val root = mutationPost("pledge-store/api/upgrade/graphql", JSONObject()
                .put("query", "mutation addToCart(\$from: Int!, \$to: Int!) { addToCart(from: \$from, to: \$to) { jwt } }")
                .put("variables", JSONObject().put("from", quote.sourceShipId).put("to", quote.skuId)), expectedAccount)
            val token = root.optJSONObject("data")?.optJSONObject("addToCart")?.optString("jwt").orEmpty()
            check(token.isNotBlank()) { "RSI 未签发这项升级的加购凭据，请重新报价" }
            submitUpgradeOnce(
                validate = { check(currentAccountSnapshotKey() == expectedAccount) { "账户已变更" } },
                markPending = { check(prefs.edit().putString(key, "pending").commit()) },
                send = {
                    upgradeAcknowledgement(mutationPost("api/store/v2/cart/token", JSONObject().put("jwt", token), expectedAccount).optInt("success", Int.MIN_VALUE))
                },
                markConfirmed = { check(prefs.edit().remove(key).commit()) },
                clearRejected = { check(prefs.edit().remove(key).commit()) },
            )
        } }

    override fun catalogCartAccount(): String? = currentAccountSnapshotKey()

    override suspend fun catalogCartOffer(account: String, sku: String): CatalogCartOffer = withContext(Dispatchers.IO) {
        val variables = catalogCartVariables(sku)
        check(currentAccountSnapshotKey() == account) { "账户已变更，请重新登录" }
        val active = refreshCsrfToken()
        val response = accountReadWithRenewal(active, catalogCartOfferQuery, variables)
        check(currentAccountSnapshotKey() == account) { "账户已变更，请重新打开商品" }
        check(authenticatedAccountRead(response, active)) { "无法读取购物车，请重新登录 RSI" }
        parseCatalogCartOffer(response, account, sku).copy(needsCartReview = prefs.contains("catalog_cart_pending:$account:$sku"))
    }

    override suspend fun acknowledgeCatalogCartReview(account: String, sku: String) = upgradeMutation.withLock {
        withContext(Dispatchers.IO) {
            // The caller has explicitly compared the official cart. Verify its current contents
            // can still be read for this same account before allowing a new request.
            catalogCartOffer(account, sku)
            check(prefs.edit().remove("catalog_cart_pending:$account:$sku").commit())
        }
    }

    override suspend fun addCatalogSku(offer: CatalogCartOffer, quantity: Int): UpgradeActionResult =
        upgradeMutation.withLock {
            withContext(Dispatchers.IO + kotlinx.coroutines.NonCancellable) {
                val key = "catalog_cart_pending:${offer.account}:${offer.sku}"
                submitUpgradeOnce(
                    validate = {
                        check(!prefs.contains(key)) { "再加一次前，请先查看官网购物车" }
                        validateCatalogCartAdd(offer, catalogCartOffer(offer.account, offer.sku), quantity)
                    },
                    markPending = { check(prefs.edit().putBoolean(key, true).commit()) },
                    send = {
                        val body = JSONObject().put("query", catalogCartAddMutation)
                            .put("variables", JSONObject().put("skuId", offer.sku).put("qty", quantity))
                        catalogCartAcknowledgement(mutationPost("graphql", body, offer.account, "store/pledge/cart"))
                    },
                    markConfirmed = { check(prefs.edit().remove(key).commit()) },
                    clearRejected = { check(prefs.edit().remove(key).commit()) },
                )
            }
        }

    /** Called only by the in-app RSI checkout; values never enter logs or saved UI state. */
    internal suspend fun checkoutCookies(expectedAccount: String): List<String> = withContext(Dispatchers.IO) {
        check(currentAccountSnapshotKey() == expectedAccount) { "账户已变更，请重新打开结算" }
        getPage("store/pledge/cart")
        check(currentAccountSnapshotKey() == expectedAccount) { "账户已变更，请重新打开结算" }
        listOf("store/pledge/cart", "graphql", "api/store/v2/cart/token", "pledge-store/api/upgrade/graphql")
            .flatMap { path -> cookieJar.loadForRequest((BASE_URL + path).toHttpUrl()) }
            .distinctBy { Triple(it.name, it.path, it.domain) }.map { it.toString() }
    }

    private fun mutationPost(endpoint: String, body: JSONObject, expectedAccount: String,
        referer: String = "pledge-store/ship-upgrades", generation: Long? = null): JSONObject {
        check(currentAccountSnapshotKey() == expectedAccount) { "账户已变更，请重新确认" }
        val active = session() ?: error("请先登录 RSI")
        check(accountSnapshotKey(active.email) == expectedAccount && (generation == null || active.generation == generation)) { "账户已变更，请重新确认" }
        val request = Request.Builder().url(BASE_URL + endpoint).tag(RsiSession::class.java, active)
            .post(singleUseRsiBody(body.toString().toRequestBody(jsonType)))
            .header("User-Agent", USER_AGENT)
            .header("Referer", BASE_URL + referer)
            .header("x-rsi-token", active.token).header("x-rsi-device", active.device)
            .header("x-csrf-token", active.csrf).build()
        return client.newBuilder().retryOnConnectionFailure(false).followRedirects(false).followSslRedirects(false)
            .build().newCall(request).execute().use { response ->
                check(response.isSuccessful) { "RSI 请求出错（HTTP ${response.code}）" }
                JSONObject(response.body?.string().orEmpty())
            }
    }
    private var pendingEmail: String = prefs.getString(KEY_PENDING_EMAIL, "") ?: ""
    private var pendingDevice: String = ""
    private var pendingToken: String = ""

    init {
        // A challenge token without its in-memory cookies can never be
        // completed after a process restart. Keep only the draft email.
        prefs.edit()
            .remove(KEY_PENDING_DEVICE)
            .remove(KEY_PENDING_TOKEN)
            .remove(KEY_PENDING_AUTH)
            .apply()
    }
    /**
     * The hangar, local CCU planner and purchase selector all consume the
     * same read-only ship catalogue. Keep one in-flight/result window per
     * account so opening those surfaces together does not issue duplicate
     * initShipUpgrade requests (and re-run the context-token handshake).
     */
    private val shipUpgradeCatalogRefresh = RepositoryRefresh<JSONObject>(minimumIntervalMillis = 1_000L)

    override fun session(): RsiSession? = synchronized(prefs) {
        val email = prefs.getString(KEY_EMAIL, "") ?: ""
        val device = prefs.getString(KEY_DEVICE, "") ?: ""
        val token = prefs.getString(KEY_TOKEN, "") ?: ""
        if (email.isBlank() || device.isBlank() || token.isBlank()) return@synchronized null
        RsiSession(
            email = email,
            device = device,
            token = token,
            accountAuth = prefs.getString(KEY_AUTH, "") ?: "",
            accountAuthPath = prefs.getString(KEY_AUTH_PATH, "/") ?: "/",
            accountAuthExpiresAt = prefs.getLong(KEY_AUTH_EXPIRY, Long.MAX_VALUE),
            csrf = prefs.getString(KEY_CSRF, "") ?: "",
            generation = prefs.getLong(KEY_GENERATION, 0),
            tokenRevision = prefs.getLong(KEY_TOKEN_REVISION, 0),
            deviceRevision = prefs.getLong(KEY_DEVICE_REVISION, 0),
            authRevision = prefs.getLong(KEY_AUTH_REVISION, 0),
            siteCookies = decodeSiteCookies(prefs.getString(KEY_SITE_COOKIES, null)),
        )
    }

    override suspend fun login(email: String, password: String, captcha: String?): RsiLoginResult =
        signIn(email, password, captcha, remember = false)

    internal suspend fun signIn(email: String, password: String, captcha: String?, remember: Boolean): RsiLoginResult =
        withContext(Dispatchers.IO) {
            signInLock.withLock {
                if (email.isBlank() || password.isBlank())
                    return@withLock RsiLoginResult(RsiLoginStep.FAILED, "请输入邮箱和密码")
                if (captcha.isNullOrBlank()) beginSignIn(email)
                check(restoring == null && pendingEmail == email) { "请重新登录 RSI" }
                pendingEnvelope = if (remember) try {
                    vault.seal(email, password)
                } catch (_: Exception) {
                    return@withLock RsiLoginResult(RsiLoginStep.FAILED, "无法加密保存密码，请关闭自动登录后重试")
                } else null
                sendPassword(password, captcha)
            }
        }

    private fun beginSignIn(email: String) {
        clearChallenge()
        pendingGeneration = prefs.getLong(KEY_GENERATION, 0)
        pendingEmail = email
        // Reuse a real trusted device for this account only. Never invent a device ID.
        pendingDevice = session()?.takeIf { it.email.equals(email, true) }?.device.orEmpty()
        if (pendingDevice.isNotBlank()) {
            val url = BASE_URL.toHttpUrl()
            Cookie.parse(url, "_rsi_device=$pendingDevice; Path=/; Secure")?.let {
                challengeJar.saveFromResponse(url, listOf(it))
            }
        }
        savePending()
    }

    private fun sendPassword(password: String, captcha: String?): RsiLoginResult {
        val body = JSONObject().put("username", pendingEmail).put("password", password)
            .put("captcha", captcha).put("remember", true)
        return parseLogin(request("api/launcher/v3/signin", body), pendingEmail, pendingDevice)
    }

    internal suspend fun answerCaptcha(captcha: String) = withContext(Dispatchers.IO) {
        signInLock.withLock {
            val origin = restoring ?: throw RsiWebSessionExpired()
            check(recoveryStep == RsiLoginStep.NEED_CAPTCHA && captcha.isNotBlank() &&
                session()?.generation == origin.generation) { "请重新登录 RSI" }
            sendPassword(vault.open(origin.email, checkNotNull(pendingEnvelope)), captcha)
        }
    }

    override suspend fun verifyCode(code: String): RsiLoginResult = withContext(Dispatchers.IO) {
        signInLock.withLock {
            if (code.isBlank()) return@withLock RsiLoginResult(RsiLoginStep.FAILED, "请输入验证码")
            check(prefs.getLong(KEY_GENERATION, 0) == pendingGeneration) { "请重新登录 RSI" }
            val body = JSONObject()
                .put("code", code)
                .put("device_name", "Refuge")
                .put("device_type", "computer")
                .put("duration", "year")
            parseLogin(request("api/launcher/v3/signin/multiStep", body), pendingEmail, pendingDevice)
        }
    }

    override suspend fun captcha(): ByteArray? = withContext(Dispatchers.IO) {
        signInLock.withLock {
            if (prefs.getLong(KEY_GENERATION, 0) == pendingGeneration) readCaptcha() else null
        }
    }

    private fun readCaptcha(): ByteArray? {
        val builder = Request.Builder()
            .url(BASE_URL + "api/launcher/v3/signin/captcha")
            .post("{}".toRequestBody(jsonType))
            .header("User-Agent", USER_AGENT)
            .header("Referer", BASE_URL)
        // The launcher client sends the challenge token with captcha requests.
        // Without it RSI can return a visually valid image that is not bound to
        // the pending sign-in challenge, so every answer is rejected.
        if (pendingToken.isNotBlank()) builder.header("x-rsi-token", pendingToken)
        if (pendingDevice.isNotBlank()) builder.header("x-rsi-device", pendingDevice)
        return runCatching {
            challengeClient.newCall(builder.build()).execute().use { response ->
                if (!response.isSuccessful) return@use null
                // Some RSI responses carry a generic MIME type. The image decoder
                // checks the actual bytes before anything is shown in the form.
                response.body?.bytes()
            }
        }.getOrNull()
    }

    override fun logout() {
        cookieJar.clear()
        clearChallenge()
        synchronized(prefs) {
            prefs.edit().putLong(KEY_GENERATION, prefs.getLong(KEY_GENERATION, 0) + 1)
                .remove(KEY_EMAIL).remove(KEY_DEVICE).remove(KEY_TOKEN).remove(KEY_SECRET).remove(KEY_RETRY_AT)
                .remove(KEY_AUTH).remove(KEY_AUTH_PATH).remove(KEY_AUTH_EXPIRY).remove(KEY_SITE_COOKIES).remove(KEY_CSRF).apply()
        }
    }

    suspend fun getPage(endpoint: String): String {
        val protectedPage = endpoint.substringBefore('?').trim('/') in setOf("account/pledges", "account/buy-back-pledges")
        return if (protectedPage) readProtectedPage(endpoint, session()?.generation ?: error("需要先登录 RSI"))
            else getPageOnce(endpoint, false)
    }

    private suspend fun getPageOnce(endpoint: String, protectedPage: Boolean): String = withPageResponse(endpoint) { response, requested ->
        val html = response.body?.string().orEmpty()
        val url = response.request.url
        val original = (BASE_URL + endpoint.trimStart('/')).toHttpUrl()
        val route = rsiPageRoute(original)
        val expectedPage = route != null && rsiPageRoute(url) == route
        if (protectedPage && isRsiOrigin(url) && response.header("cf-mitigated") != "challenge") {
            val directedToLogin = url.pathSegments.any { it.equals("login", true) || it.equals("sign-in", true) }
            if (directedToLogin || (expectedPage && (response.code == 401 ||
                (response.code == 403 || html.contains("Restricted Area", true) || html.contains("Access denied", true))
                    && isRestrictedRsiPage(org.jsoup.Jsoup.parse(html))))) throw RsiHangarRestricted()
        }
        check(response.isSuccessful) { "RSI 请求失败：${response.code}" }
        if (expectedPage) {
            acceptReadCredentials(requested, response) { authenticatedRsiPage(route!!, html) }
        }
        html
    }

    internal suspend fun hangarPage(page: Int, generation: Long): String =
        readProtectedPage("account/pledges?page=$page", generation)

    // Only used for idempotent reads. On Android the first connection after a network
    // change can close during TLS negotiation before any HTTP response is available.
    private suspend fun <T> retryInterruptedRead(read: suspend () -> T): T = try {
        read()
    } catch (failure: java.io.IOException) {
        val interrupted = failure is java.net.SocketException || failure is java.io.EOFException ||
            (failure is javax.net.ssl.SSLHandshakeException && failure.cause is java.io.EOFException)
        if (!interrupted) throw failure
        kotlinx.coroutines.delay(1000)
        read()
    }

    internal suspend fun hangarIndexPageCount(generation: Long): Int =
        hangarPageCount(hangarPage(0, generation))

    private suspend fun readProtectedPage(endpoint: String, generation: Long): String = withContext(Dispatchers.IO) {
        readHangarIndex(
            read = {
                retryInterruptedRead {
                    check(session()?.generation == generation) { "RSI 账户已变更，请重试" }
                    getPageOnce(endpoint, true).also { check(session()?.generation == generation) { "账户已切换" } }
                }
            },
            renew = { renewReadSession(generation) },
            isAnonymous = {
                val response = graphql(refreshCsrfToken(), "query { account { isAnonymous } }")
                check(session()?.generation == generation) { "账户已切换" }
                response.confirmsAnonymousAccount()
            },
        )
    }

    /** Diagnostics expose only fixed categories. Never include URLs, headers, HTML, or item attributes. */
    internal suspend fun accountReadStatus(): String = withContext(Dispatchers.IO) {
        try {
            val current = refreshCsrfToken()
            val answer = graphql(current, "query { account { isAnonymous ... on RsiAuthenticatedAccount { email nickname username } } }")
            when {
                answer.confirmsAnonymousAccount() -> "anonymous"
                authenticatedAccountRead(answer, current) -> "authenticated"
                (answer.optJSONArray("errors")?.length() ?: 0) > 0 -> "query-rejected"
                else -> "unconfirmed"
            }
        } catch (_: RsiGraphqlUnauthorized) { "unauthorized" }
        catch (_: java.io.IOException) { "network-unavailable" }
        catch (_: org.json.JSONException) { "non-json" }
        catch (_: RsiStoreThrottled) { "rate-limited" }
    }

    internal suspend fun hangarPageStatus(page: Int): String = withPageResponse("account/pledges?page=$page") { response, requested ->
        val url = response.request.url
        val path = url.encodedPath.trimEnd('/')
        val route = when {
            url.host !in setOf("robertsspaceindustries.com", "www.robertsspaceindustries.com") -> "external"
            path.endsWith("/account/pledges") -> "hangar"
            path.contains(Regex("(?i)sign[-_]?in|login|/auth")) -> "login"
            else -> "other"
        }
        val doc = org.jsoup.Jsoup.parse(response.body?.string().orEmpty())
        val hasChallenge = response.header("cf-mitigated") == "challenge" ||
            doc.selectFirst("#challenge-form, script[src*=/cdn-cgi/challenge-platform/]") != null
        val hasLogin = doc.selectFirst("input[type=password], form[action*=signin], form[action*=login]") != null
        val hasList = doc.selectFirst(".list-items") != null
        val hasRows = doc.selectFirst(".js-pledge-name, .js-pledge-id") != null
        val hasPager = doc.selectFirst(".raquo.btn, a[href*='pledges?page=']") != null
        val hasHangarHeading = doc.select("title,h1,h2").any { it.text().contains("hangar", ignoreCase = true) }
        val grantApplies = rsiRequestCookies(url, requested, emptyList()).any { it.name == "Rsi-Account-Auth" }
        "HTTP=${response.code}, route=$route, grantApplies=$grantApplies, restricted=${isRestrictedRsiPage(doc)}, challenge=$hasChallenge, loginForm=$hasLogin, " +
            "list=$hasList, pledgeFields=$hasRows, pager=$hasPager, hangarHeading=$hasHangarHeading"
    }

    private suspend fun <T> withPageResponse(endpoint: String, read: (okhttp3.Response, RsiSession) -> T): T = withContext(Dispatchers.IO) {
        val session = session() ?: error("需要先登录 RSI")
        val request = Request.Builder()
            .tag(RsiSession::class.java, session)
            .url(BASE_URL + endpoint.trimStart('/'))
            .get()
            .headers(okhttp3.Headers.headersOf(
                "User-Agent", USER_AGENT,
                "Referer", BASE_URL,
                "x-rsi-token", session.token,
                "x-rsi-device", session.device,
                "x-csrf-token", session.csrf,
            ))
            .build()
        client.newCall(request).execute().use { response -> read(response, session) }
    }

    suspend fun accountGraphql(): JSONObject = withContext(Dispatchers.IO) {
        val session = refreshCsrfToken()
        val query = """
            query account { account { isAnonymous ... on RsiAuthenticatedAccount {
              avatar displayname email hasGamePackage nickname profileUrl referral_code
              createdAt username status hasReferred referrerReferralCode
              badgeIcons {
                organization { icon name url }
              }
            } } }
        """.trimIndent()
        accountReadWithRenewal(session, query)
    }

    suspend fun creditGraphql(): JSONObject = withContext(Dispatchers.IO) {
        val session = refreshCsrfToken()
        val query = """
            query credit { account { isAnonymous ... on RsiAuthenticatedAccount { email nickname username } } customer {
              ledgerCredit: ledger(ledgerCode: "credit") { amount { value currency { code symbol } } }
              ledgerUec: ledger(ledgerCode: "uec") { amount { value currency { code symbol } } }
              ledgerRec: ledger(ledgerCode: "rec") { amount { value currency { code symbol } } }
            } }
        """.trimIndent()
        accountReadWithRenewal(session, query)
    }

    /** Read-only referral list query ported from the original Flutter app. */
    suspend fun referralRecruits(
        converted: Boolean,
        campaignId: String,
        page: Int = 1,
        limit: Int = 25,
    ): JSONObject = withContext(Dispatchers.IO) {
        val session = refreshCsrfToken()
        val query = """
            query GetReferralRecruitsList(${ '$' }converted: Boolean!, ${ '$' }limit: Int!, ${ '$' }page: Int!, ${ '$' }campaignId: ID!) {
              account { isAnonymous ... on RsiAuthenticatedAccount { email nickname username } }
              referralRecruitsList(query: {converted: ${ '$' }converted, limit: ${ '$' }limit, page: ${ '$' }page, campaignId: ${ '$' }campaignId}) {
                recruitsCount prospectsCount data { id displayName nickname avatar enlistedOn convertedOn }
              }
              referralCountByCampaign(campaignId: ${ '$' }campaignId)
            }
        """.trimIndent()
        executeGraphql(
            query,
            JSONObject()
                .put("converted", converted)
                .put("limit", limit)
                .put("page", page)
                .put("campaignId", campaignId),
            session,
        )
    }

    /** Initial Spectrum friend state. This endpoint is read-only despite using POST. */
    internal suspend fun sendFriendRequest(member: String, owner: String, generation: Long) = withContext(Dispatchers.IO) {
        val active = refreshCsrfToken()
        check(active.generation == generation && accountSnapshotKey(active.email) == owner) { "账户已切换" }
        mutationPost("api/spectrum/v2/relationship/friend-request/create", JSONObject().put("member_id", member),
            owner, "spectrum/community/SC", generation)
    }

    suspend fun spectrumIdentify(): JSONObject = withContext(Dispatchers.IO) {
        val initial = refreshCsrfToken()
        val first = try {
            authenticatedPost("api/spectrum/auth/identify", JSONObject(), initial)
        } catch (_: RsiGraphqlUnauthorized) { null }
        if (first != null && (first.optInt("success") != 1 || first.optJSONObject("data")?.optJSONObject("member")?.isNull("id") == false)) {
            return@withContext first
        }
        renewReadSession(initial.generation)
        val current = refreshCsrfToken()
        check(current.generation == initial.generation) { "账户已切换" }
        authenticatedPost("api/spectrum/auth/identify", JSONObject(), current)
    }

    /**
     * Writes the same presence value used by the official Spectrum client.
     * The app updates its local indicator first, then retries this boundary
     * from the shared status source when RSI is temporarily unavailable.
     */
    suspend fun setSpectrumPresenceStatus(status: String, generation: Long): Boolean = withContext(Dispatchers.IO) {
        val normalized = status.trim().lowercase()
        require(normalized in setOf("online", "away", "do_not_disturb", "playing", "invisible")) {
            "无效的 RSI Spectrum 状态"
        }
        val session = refreshCsrfToken()
        check(session.generation == generation) { "账户已切换" }
        val url = (BASE_URL + "api/spectrum/member/presence/setStatus").toHttpUrl()
        val cookies = cookieJar.loadForRequest(url).joinToString("; ") { "${it.name}=${it.value}" }
        check(this@RsiAuthDataSource.session()?.generation == generation) { "账户已切换" }
        val request = Request.Builder().url(url)
            .header("Cookie", cookies).header("User-Agent", USER_AGENT).header("Referer", BASE_URL + "spectrum/")
            .header("x-rsi-token", session.token).header("x-rsi-device", session.device)
            .header("x-csrf-token", session.csrf)
            .post(JSONObject().put("status", normalized).toString().toRequestBody(jsonType)).build()
        val response = client.newBuilder().cookieJar(CookieJar.NO_COOKIES).followRedirects(false)
            .retryOnConnectionFailure(false).build().newCall(request).execute().use {
                if (!it.isSuccessful) return@withContext false
                JSONObject(it.body?.string().orEmpty())
            }
        val success = response.optInt("success", 0) == 1 ||
            response.optBoolean("success", false) ||
            response.optString("success").equals("1", ignoreCase = true) ||
            response.optString("success").equals("true", ignoreCase = true)
        android.util.Log.i(
            "RefugePresence",
            "Spectrum setStatus response success=$success value=${response.opt("success")}",
        )
        success
    }

    suspend fun storeCatalogPage(page: Int, productIds: List<String>, owner: String, skuId: String? = null): JSONObject = withContext(Dispatchers.IO) {
        val query = """
            query StoreCatalogue(${ '$' }storeFront: String, ${ '$' }query: SearchQuery!) {
              account { isAnonymous ... on RsiAuthenticatedAccount { email nickname username } }
              store(name: ${ '$' }storeFront) { listing: search(query: ${ '$' }query) {
                resources { id name title subtitle excerpt body type stock { unlimited available }
                  media { thumbnail { storeSmall slideshow } }
                  nativePrice { amount discounted }
                  price { amount discounted }
                  tags { name }
                  ... on TySku { productId isWarbond isPackage isVip }
                  ... on TyProduct { isVip }
                  ... on TyBundle { isVip }
                }
              } }
            }
        """.trimIndent()
        val variables = JSONObject()
            .put("storeFront", "pledge")
            .put("query", JSONObject()
                .put("page", page)
                .put("sort", JSONObject().put("field", "weight").put("direction", "desc"))
                .put("skus", if (skuId == null) JSONObject().put("products", org.json.JSONArray(productIds))
                    else JSONObject().put("ids", org.json.JSONArray().put(skuId))))
        val active = session()?.takeIf { it.isAuthenticated }
        if (owner == "public") {
            retryInterruptedRead { publicGraphql(query, variables) }.also {
                check(it.optJSONObject("data")?.optJSONObject("account")?.opt("isAnonymous") == true) { "商店账户状态已变更" }
            }
        } else {
            check(active != null && accountSnapshotKey(active.email) == owner) { "账户已变更，请刷新商店" }
            val response = readRsiCatalogOrAccountWithRenewal(
                renew = { renewReadSession(active.generation) },
                read = {
                    retryInterruptedRead {
                        val current = session() ?: error("需要先登录 RSI")
                        check(current.generation == active.generation) { "账户已变更，请刷新商店" }
                        if (System.currentTimeMillis() < publicGraphqlRetryAt.get()) throw RsiStoreThrottled()
                        executeGraphql(query, variables, current).also {
                            check(session()?.generation == active.generation) { "账户已变更，请刷新商店" }
                        }
                    }
                },
            )
            if (!authenticatedAccountRead(response, active)) {
                if ((response.optJSONArray("errors")?.length() ?: 0) > 0) error("官网商店目录暂不可用")
                throw StoreIdentityUnconfirmed()
            }
            response
        }
    }

    /** Read-only ship-upgrade catalogue used for MSRP and selector parity. */
    private class ExpiredUpgradeContext : IllegalStateException("RSI 升级会话已过期")
    private fun checkUpgradeThrottle() {
        if (System.currentTimeMillis() < prefs.getLong("upgrade_read_retry_until", 0L)) throw RsiStoreThrottled()
    }

    private val readUpgradeContext = RepositoryRefresh<Unit>(60_000)
    private suspend fun readUpgradeGraphql(query: String, variables: JSONObject): JSONObject {
        val active = session() ?: error("需要先登录 RSI")
        val key = active.generation.toString()
        checkUpgradeThrottle()
        suspend fun prepare(force: Boolean) = readUpgradeContext.await(key, force) {
            check(session()?.generation == active.generation) { "账户已变更" }
            prepareUpgradeContext()
        }
        prepare(false)
        return try {
            upgradeGraphql(query, variables)
        } catch (e: ExpiredUpgradeContext) {
            checkUpgradeThrottle()
            prepare(true)
            upgradeGraphql(query, variables)
        }.also { check(session()?.generation == active.generation) { "账户已变更" } }
    }

    suspend fun shipUpgradeCatalog(): JSONObject {
        // currentAccountSnapshotKey is account-scoped and therefore prevents
        // a prior user's catalogue from being reused after logout/login.
        val key = currentAccountSnapshotKey()
            ?: session()?.email?.let(::accountSnapshotKey)
            ?: "anonymous"
        return shipUpgradeCatalogRefresh.await(key) {
            withContext(Dispatchers.IO) {

                val query = """
                    query initShipUpgrade {
                      app { pricing { currencyCode isTaxInclusive } }
                      ships {
                      id name focus type flyableStatus owned msrp link
                      medias { productThumbMediumAndSmall slideShow }
                      manufacturer { id name }
                      skus { id title available price body unlimitedStock availableStock }
                    } }
                """.trimIndent()
                readUpgradeGraphql(query, JSONObject())
            }
        }
    }

    suspend fun filterShipUpgrades(fromId: Int? = null, toId: Int? = null): JSONObject = withContext(Dispatchers.IO) {

        val query = """
            query filterShips(${ '$' }fromId: Int, ${ '$' }toId: Int) {
              app { pricing { currencyCode isTaxInclusive } }
              from(to: ${ '$' }toId) { ships { id } }
              to(from: ${ '$' }fromId) { ships { id skus {
                id price title upgradePrice unlimitedStock showStock available availableStock
              } } }
            }
        """.trimIndent()
        val variables = JSONObject().put("fromId", fromId).put("toId", toId)
        readUpgradeGraphql(query, variables)
    }

    internal fun preparePledgeSession(expectedAccount: String) {
        check(currentAccountSnapshotKey() == expectedAccount) { "账户已变更，请重新确认" }
        refreshCsrfToken()
        check(currentAccountSnapshotKey() == expectedAccount) { "账户已变更，请重新确认" }
    }

    internal fun reclaimPledge(body: Map<String, String>, expectedAccount: String): JSONObject =
        postPledge("api/account/reclaimPledge", body, expectedAccount)

    internal fun postGiftChange(request: PledgeActionRequest, expectedAccount: String): String? {
        val response = postPledge(request.endpoint, request.body(), expectedAccount)
        return if (response.getInt("success") == 1) null else response.optString("msg").ifBlank { "RSI 拒绝了此次请求" }
    }

    private fun postPledge(endpoint: String, body: Map<String, String>, expectedAccount: String): JSONObject {
        check(currentAccountSnapshotKey() == expectedAccount) { "账户已变更，请重新确认" }
        val active = session() ?: error("请先登录 RSI")
        val url = (BASE_URL + endpoint).toHttpUrl()
        val cookies = cookieJar.loadForRequest(url).joinToString("; ") { "${it.name}=${it.value}" }
        check(currentAccountSnapshotKey() == expectedAccount) { "账户已变更，请重新确认" }
        val payload = JSONObject(body).toString().toRequestBody(jsonType)
        val call = Request.Builder().url(url).post(singleUseRsiBody(payload))
            .header("Cookie", cookies).header("User-Agent", USER_AGENT).header("Referer", BASE_URL + "account/pledges")
            .header("x-rsi-token", active.token).header("x-rsi-device", active.device).header("x-csrf-token", active.csrf)
            .build()
        return client.newBuilder().callTimeout(20, java.util.concurrent.TimeUnit.SECONDS)
            .cookieJar(CookieJar.NO_COOKIES).retryOnConnectionFailure(false)
            .followRedirects(false).followSslRedirects(false).build().newCall(call).execute().use { response ->
                check(response.isSuccessful) { "RSI 请求出错（HTTP ${response.code}）" }
                JSONObject(response.body?.string().orEmpty()).also {
                    val result = (it.opt("success") as? Number)?.toDouble()
                    check(result == 0.0 || result == 1.0) { "RSI 没有返回操作结果" }
                }
            }
    }

    /** Authenticated, read-only account API boundary used by cache refreshers. */
    suspend fun accountPost(endpoint: String, body: JSONObject): JSONObject = withContext(Dispatchers.IO) {
        val active = refreshCsrfToken()
        if (endpoint != "api/account/pledgeLog") return@withContext authenticatedPost(endpoint, body, active)
        val first = try { authenticatedPost(endpoint, body, active) } catch (_: RsiGraphqlUnauthorized) { null }
        if (first?.optJSONObject("data") != null) return@withContext first
        // A missing payload is not evidence of expiry. Confirm before reauthenticating.
        if (first != null && !graphql(active, IDENTITY).confirmsAnonymousAccount()) return@withContext first
        renewReadSession(active.generation)
        val current = refreshCsrfToken()
        check(current.generation == active.generation) { "账户已切换" }
        authenticatedPost(endpoint, body, current)
    }

    private fun prepareUpgradeContext() {
        val active = refreshCsrfToken()
        authenticatedPost("api/ship-upgrades/setContextToken", JSONObject(), active)
    }

    /** RSI exchanges launcher credentials for a site cookie before protected web requests. */
    private val readRenewal = RepositoryRefresh<Unit>()

    private suspend fun renewReadSession(generation: Long) =
        readRenewal.await(generation.toString()) {
            check(session()?.generation == generation) { "RSI 账户已变更" }
            val active = session() ?: error("请登录 RSI")
            try {
                restoreCheckoutRotation(active)
            } catch (_: java.io.IOException) {
                // A browser handoff is optional. The native launcher pair can still renew.
            } catch (_: org.json.JSONException) {
            }
            val rejected = try {
                renewWebSession(generation)
                null
            } catch (e: RsiWebGrantRejected) { e }
              catch (e: RsiWebSessionExpired) { e }
              catch (e: RsiGraphqlUnauthorized) { e }
            // setAuthToken may acknowledge an already anonymous launcher session.
            // As in RefugeNext, only an explicit anonymous identity permits a password attempt.
            if (rejected != null || remembersPassword()) {
                val latest = refreshCsrfToken()
                check(latest.generation == generation) { "账户已切换" }
                val answer = graphql(latest, IDENTITY)
                check(session()?.generation == generation) { "账户已切换" }
                if (answer.confirmsAnonymousAccount()) {
                    restoreRememberedLogin(latest)
                    // The password path has already proved this account on GraphQL.
                    // A missing site grant must not undo that verified session.
                    try { renewWebSession(generation) } catch (_: RsiWebGrantRejected) {
                        val restored = refreshCsrfToken()
                        check(restored.generation == generation)
                        if (!authenticatedAccountRead(graphql(restored, IDENTITY), restored))
                            throw RsiWebSessionExpired()
                    }
                } else if (rejected != null) throw rejected
            }
        }

    private val recovery = RepositoryRefresh<String>()

    // Session expiry can also arrive from a web gate or an older request, after
    // another reader has already renewed the session. Never replay the original
    // operation here, especially a checkout or friend request.
    internal suspend fun recoverForUi(): String {
        val original = session() ?: return "manual"
        return recovery.await(original.generation.toString()) {
            fun pending(): String? = when {
                session()?.generation != original.generation -> "changed"
                recoveryStep != null -> "challenge"
                !remembersPassword() -> "manual"
                prefs.getLong(KEY_RETRY_AT, 0) > System.currentTimeMillis() -> "wait"
                else -> null
            }
            pending()?.let { return@await it }
            try {
                renewReadSession(original.generation)
                val latest = refreshCsrfToken()
                if (latest.generation != original.generation) return@await "changed"
                val identity = graphql(latest, IDENTITY)
                when {
                    session()?.generation != original.generation -> "changed"
                    authenticatedAccountRead(identity, latest) -> "ready"
                    else -> pending() ?: "retry"
                }
            } catch (cancelled: kotlinx.coroutines.CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                pending() ?: "retry"
            }
        }
    }

    private suspend fun restoreRememberedLogin(active: RsiSession) = signInLock.withLock {
        val current = session() ?: throw RsiWebSessionExpired()
        check(current.generation == active.generation) { "账户已切换" }
        if (current.tokenRevision != active.tokenRevision || current.deviceRevision != active.deviceRevision)
            return@withLock
        if (pendingGeneration >= 0 || prefs.getLong(KEY_RETRY_AT, 0) > System.currentTimeMillis())
            throw RsiWebSessionExpired()
        val envelope = prefs.getString(KEY_SECRET, null) ?: throw RsiWebSessionExpired()
        val password = try { vault.open(active.email, envelope) } catch (_: Exception) {
            prefs.edit().remove(KEY_SECRET).apply()
            throw RsiWebSessionExpired()
        }
        // Coalescing handles concurrent readers. Persist a cooldown for repeated refreshes
        // and process restarts so a challenge or throttle cannot create a sign-in loop.
        prefs.edit().putLong(KEY_RETRY_AT, System.currentTimeMillis() + 15 * 60_000L).apply()
        beginSignIn(active.email)
        restoring = active
        pendingEnvelope = envelope
        try {
            val result = try {
                sendPassword(password, null)
            } catch (failure: java.io.IOException) {
                // A dropped connection is not a rejected password. Permit one
                // delayed foreground retry rather than blocking for 15 minutes.
                prefs.edit().putLong(KEY_RETRY_AT,System.currentTimeMillis()+60_000L).apply()
                throw failure
            }
            if (!result.success) throw RsiWebSessionExpired()
        } finally {
            if (recoveryStep == null) clearChallenge()
        }
    }

    internal fun publicGiftStatus(query: String, variables: JSONObject): JSONObject {
        val result = publicGraphql(query, variables)
        check(result.confirmsAnonymousAccount()) { "请刷新礼物列表" }
        return result.getJSONObject("data")
    }

    internal suspend fun giftStatus(query: String, variables: JSONObject, generation: Long): JSONObject {
        val active = refreshCsrfToken()
        check(active.generation == generation) { "账户已切换" }
        val response = accountReadWithRenewal(active, query, variables)
        check(authenticatedAccountRead(response, active)) { "请重新登录 RSI" }
        return response.getJSONObject("data")
    }

    internal suspend fun submitGift(query: String, variables: JSONObject, generation: Long,
        page: String? = null): JSONObject {
        // promotionalCode.validate can award a gift even though the API labels it a query.
        giftStatus(IDENTITY, JSONObject(), generation)
        val active = session() ?: throw RsiWebSessionExpired()
        check(active.generation == generation) { "账户已切换" }
        val result = mutationPost("graphql", JSONObject().put("query", query).put("variables", variables),
            accountSnapshotKey(active.email), page?.let { officialEventPage(it).removePrefix(BASE_URL) }
                ?: "account/pledges", generation)
        check(session()?.generation == generation) { "账户已切换" }
        if ((result.optJSONArray("errors")?.length() ?: 0) != 0) throw java.io.IOException("请刷新礼物列表")
        return result.getJSONObject("data")
    }

    private suspend fun accountReadWithRenewal(active: RsiSession, query: String, variables: JSONObject = JSONObject()): JSONObject {
        var current = active
        return readRsiCatalogOrAccountWithRenewal(renew = {
            renewReadSession(active.generation)
            current = refreshCsrfToken()
        }, read = {
            check(current.generation == active.generation && session()?.generation == active.generation) { "账户已切换" }
            executeGraphql(query, variables, current).also { check(session()?.generation == active.generation) { "账户已切换" } }
        })
    }

    /** The WebView cookie store outlives the Activity and may rotate the launcher pair.
     * Only probe it for the login that seeded it and only after a protected read failed.
     * The identity probe has no CookieJar, redirects or token-writing interceptor.
     */
    internal fun markCheckoutSeeded(active: RsiSession) = synchronized(prefs) {
        if (session()?.generation == active.generation) prefs.edit()
            .putLong("checkout_generation", active.generation)
            .putLong("checkout_token_revision", active.tokenRevision)
            .putLong("checkout_device_revision", active.deviceRevision).apply()
        Unit
    }

    private val identityClient by lazy {
        OkHttpClient.Builder().recordNetwork().followRedirects(false).followSslRedirects(false).build()
    }

    // Unlike normal page reads, the isolated client does not follow redirects.
    // RSI redirects / to a locale before the page carrying the CSRF token.
    private fun verifyRecoveredAccount(candidate: RsiSession): RsiSession {
        var probe = candidate
        var url = BASE_URL.toHttpUrl()
        repeat(2) {
            val request = Request.Builder().url(url)
                .header("Cookie", rsiRequestCookies(url, probe, emptyList()).joinToString("; ") { "${it.name}=${it.value}" })
                .header("User-Agent", USER_AGENT).header("x-rsi-token", probe.token)
                .header("x-rsi-device", probe.device).build()
            identityClient.newCall(request).execute().use { response ->
                val rotated = Cookie.parseAll(url, response.headers)
                probe = mergeIssuedRsiCredentials(probe, probe, url, rotated) ?: throw RsiWebSessionExpired()
                if (response.isRedirect) {
                    url = localizedRsiHome(url, response.header("Location")) ?: throw RsiWebSessionExpired()
                } else {
                    if (!response.isSuccessful) throw RsiWebSessionExpired()
                    val csrf = parseRsiCsrfToken(response.body?.string().orEmpty()) ?: throw RsiWebSessionExpired()
                    val issued = verifiedProbeCookies(probe, csrf) ?: throw RsiWebSessionExpired()
                    return mergeIssuedRsiCredentials(probe, probe, (BASE_URL + "graphql").toHttpUrl(), issued)
                        ?: throw RsiWebSessionExpired()
                }
            }
        }
        throw RsiWebSessionExpired()
    }

    private fun verifiedProbeCookies(candidate: RsiSession, csrf: String): List<Cookie>? {
        val url = (BASE_URL + "graphql").toHttpUrl()
        val payload = JSONObject().put("query",
            "query { account { isAnonymous ... on RsiAuthenticatedAccount { email nickname username } } }")
        val request = Request.Builder().url(url)
            .header("User-Agent", USER_AGENT).header("Referer", BASE_URL)
            .header("Cookie", rsiRequestCookies(url, candidate, emptyList()).joinToString("; ") { "${it.name}=${it.value}" })
            .header("x-rsi-token", candidate.token).header("x-rsi-device", candidate.device)
            .header("x-csrf-token", csrf)
            .post(payload.toString().toRequestBody(jsonType)).build()
        return identityClient.newCall(request).execute().use { response ->
            if (response.isSuccessful && authenticatedAccountRead(JSONObject(response.body?.string().orEmpty()), candidate))
                Cookie.parseAll(response.request.url, response.headers) else null
        }
    }

    private suspend fun restoreCheckoutRotation(active: RsiSession): Boolean {
        if (prefs.getLong("checkout_generation", -1) != active.generation ||
            prefs.getLong("checkout_token_revision", -1) != active.tokenRevision ||
            prefs.getLong("checkout_device_revision", -1) != active.deviceRevision) return false
        val url = BASE_URL.toHttpUrl()
        val header = withContext(Dispatchers.Main.immediate) {
            android.webkit.CookieManager.getInstance().getCookie(BASE_URL)
        }
        val issued = checkoutLauncherPair(url, header)
        val rotated = mergeIssuedRsiCredentials(active, active, url, issued) ?: return false
        if (rotated == active) return false
        // Prove ownership using just the browser's pair. A still-valid API site
        // grant could otherwise authenticate the probe on behalf of another pair.
        val probe = verifiedProbeCookies(rotated.copy(accountAuth = "", siteCookies = emptyMap()), active.csrf) ?: return false
        return synchronized(prefs) {
            val current = session() ?: return@synchronized false
            if (current != active) return@synchronized false
            val latest = mergeIssuedRsiCredentials(active, active, url, issued + probe) ?: return@synchronized false
            persistCredentials(latest)
            // The WebView may still hold the pre-probe pair. Seeding it with the
            // newly issued credentials is what establishes the next recovery point.
            if (latest.token == rotated.token && latest.device == rotated.device) markCheckoutSeeded(latest)
            true
        }
    }

    private fun renewWebSession(generation: Long) {
        val active = refreshCsrfToken()
        check(active.generation == generation) { "账户已切换" }
        val exchange = authenticatedPost(WEB_AUTH_ENDPOINT, JSONObject(), active)
        if (exchange.opt("success") == false || exchange.opt("success") == 0) throw RsiWebGrantRejected()
        check(exchange.optInt("success") == 1 || exchange.optBoolean("success")) { "登录续期失败" }
        check(session()?.generation == active.generation) { "RSI 账户已变更，请重试" }
    }

    private fun authenticatedPost(endpoint: String, body: JSONObject, session: RsiSession): JSONObject {
        val request = Request.Builder()
            .tag(RsiSession::class.java, session)
            .url(BASE_URL + endpoint)
            .post(body.toString().toRequestBody(jsonType))
            .header("Content-Type", jsonType.toString())
            .header("User-Agent", USER_AGENT)
            .header("Referer", BASE_URL)
            .header("x-rsi-token", session.token)
            .header("x-rsi-device", session.device)
            .header("x-csrf-token", session.csrf)
            .build()
        client.newCall(request).execute().use { response ->
            if (endpoint == WEB_AUTH_ENDPOINT && response.code == 401) throw RsiWebGrantRejected()
            if ((endpoint == "api/spectrum/auth/identify" || endpoint == "api/account/pledgeLog") && response.code == 401 && !response.header("cf-mitigated").equals("challenge", true)) throw RsiGraphqlUnauthorized()
            if (!response.isSuccessful) error("RSI 上下文请求失败：${response.code}")
            val result = JSONObject(response.body?.string().orEmpty().ifBlank { "{}" })
            if (endpoint == WEB_AUTH_ENDPOINT) {
                check(response.request.url == (BASE_URL + WEB_AUTH_ENDPOINT).toHttpUrl()) { "RSI 网页授权地址异常" }
                val explicitPath = hasExplicitAuthPath(response.headers.values("Set-Cookie"))
                val cookies = Cookie.parseAll(response.request.url, response.headers)
                val authCookie = cookies.lastOrNull { it.name.equals("Rsi-Account-Auth", true) }
                val cookieStatus = when {
                    authCookie == null -> "absent"
                    authCookie.value.isBlank() || authCookie.expiresAt <= System.currentTimeMillis() -> "expired"
                    !explicitPath -> "default-path"
                    authCookie.path.trimEnd('/') == "/account" -> "account-path"
                    authCookie.path != "/" -> "explicit-other-path"
                    else -> "site-wide"
                }
                val success = result.optInt("success") == 1 || result.optBoolean("success")
                val authScope = when {
                    authCookie == null -> "none"
                    authCookie.domain != response.request.url.host -> "other"
                    authCookie.hostOnly -> "host"
                    else -> "parent-domain"
                }
                val dataKind = when (result.opt("data")) {
                    is JSONObject -> "object"
                    is String -> "string"
                    is org.json.JSONArray -> "array"
                    else -> "other"
                }
                val known = listOf("Rsi-Token", "_rsi_device", "Rsi-Account-Auth", "Rsi-ShipUpgrades-Context")
                    .filter { name -> cookies.any { it.name == name } }.joinToString("+").ifEmpty { "none" }
                lastWebExchangeStatus = "HTTP=${response.code}, success=$success, data=$dataKind, accountCookie=$cookieStatus, " +
                    "scope=$authScope, received=$known, setCookie=${response.headers.values("Set-Cookie").size}, " +
                    "savedAuth=${session.scopedSiteCookies().values.any { it.value.isNotBlank() && it.expiresAt > System.currentTimeMillis() }}"
                synchronized(prefs) {
                    val current = this.session() ?: error("需要先登录 RSI")
                    val rotated = if (success) acceptedWebSessionCookies(session, current, response.request.url, cookies) else null
                    if (rotated != null && rotated != current) persistCredentials(rotated)
                }
            }
            return result
        }
    }

    private fun upgradeGraphql(query: String, variables: JSONObject): JSONObject {
        checkUpgradeThrottle()
        val session = session() ?: error("需要先登录 RSI")
        val request = Request.Builder()
            .url("https://robertsspaceindustries.com/pledge-store/api/upgrade/graphql")
            .post(JSONObject().put("query", query).put("variables", variables).toString().toRequestBody(jsonType))
            .header("Content-Type", jsonType.toString())
            .header("User-Agent", USER_AGENT)
            .header("Referer", "https://robertsspaceindustries.com/pledge-store/ship-upgrades")
            .header("x-rsi-token", session.token)
            .header("x-rsi-device", session.device)
            .header("x-csrf-token", session.csrf)
            .build()
        client.newCall(request).execute().use { response ->
            if (response.code == 429) {
                val now = System.currentTimeMillis()
                val until = response.header("Retry-After")?.toLongOrNull()?.takeIf { it in 0..Int.MAX_VALUE }?.let { now + it * 1000 }
                    ?: response.headers.getDate("Retry-After")?.time ?: (now + 60_000)
                synchronized(prefs) {
                    prefs.edit().putLong("upgrade_read_retry_until", maxOf(until, prefs.getLong("upgrade_read_retry_until", 0L))).apply()
                }
                throw RsiStoreThrottled()
            }
            if (response.code == 401) throw ExpiredUpgradeContext()
            if (!response.isSuccessful) error("RSI 升级目录请求失败：${response.code}")
            return JSONObject(response.body?.string().orEmpty()).also {
                check(!it.has("errors") && it.optJSONObject("data") != null) { "RSI 未返回完整升级资料" }
            }
        }
    }

    private fun graphql(session: RsiSession, query: String): JSONObject {
        return executeGraphql(query, JSONObject(), session)
    }

    /** RSI's authenticated GraphQL endpoint requires a token embedded in the home page. */
    private fun refreshCsrfToken(): RsiSession {
        val active = session() ?: error("需要先登录 RSI")
        return csrfRefresh.read(active) { requestCsrf(active) }.also {
            check(it.generation == session()?.generation) { "账户已切换" }
        }
    }

    private val csrfRefresh = RsiCsrfRefresh()
    private fun requestCsrf(active: RsiSession): RsiSession {
        val request = Request.Builder()
            .tag(RsiSession::class.java, active)
            .url(BASE_URL)
            .get()
            .header("User-Agent", USER_AGENT)
            .header("Referer", BASE_URL)
            .header("x-rsi-token", active.token)
            .header("x-rsi-device", active.device)
            .header("x-csrf-token", active.csrf)
            .build()
        val (csrf, issued) = client.newCall(request).execute().use { response ->
            if (!response.isSuccessful || !isRsiOrigin(response.request.url)) error("RSI CSRF 刷新失败：${response.code}")
            val value = parseRsiCsrfToken(response.body?.string().orEmpty()) ?: error("RSI 未返回 CSRF 令牌")
            value to Cookie.parseAll(response.request.url, response.headers)
        }
        val candidate = mergeIssuedRsiCredentials(active, active, request.url, issued)
        val verified = if (candidate != null && candidate != active) try {
            val probeIdentity = if (candidate.token != active.token || candidate.device != active.device)
                candidate.copy(accountAuth = "", siteCookies = emptyMap()) else candidate
            verifiedProbeCookies(probeIdentity, csrf)
        } catch (_: java.io.IOException) {
            null
        } catch (_: org.json.JSONException) {
            null
        } else null
        return synchronized(prefs) {
            var current = session() ?: error("需要先登录 RSI")
            check(current.email == active.email && current.generation == active.generation) { "RSI 会话已变更，请重试" }
            val sameCredentials = current.tokenRevision == active.tokenRevision && current.deviceRevision == active.deviceRevision
            if (verified != null) {
                val next = mergeIssuedRsiCredentials(active, current, request.url, issued + verified)
                if (next != null && next != current) {
                    persistCredentials(next)
                    current = next
                }
            }
            if (!sameCredentials && current.csrf.isNotBlank()) return@synchronized current
            prefs.edit().putString(KEY_CSRF, csrf).apply()
            current.copy(csrf = csrf)
        }
    }

    private fun publicGraphql(query: String, variables: JSONObject): JSONObject {
        if (System.currentTimeMillis() < publicGraphqlRetryAt.get()) throw RsiStoreThrottled()
        return executeGraphql(query, variables, null)
    }

    private fun executeGraphql(query: String, variables: JSONObject, session: RsiSession?): JSONObject {
        val request = Request.Builder()
            .url(BASE_URL + "graphql")
            .post(JSONObject().put("query", query).put("variables", variables).toString().toRequestBody(jsonType))
            .header("Content-Type", jsonType.toString())
            .header("User-Agent", USER_AGENT)
            .header("Referer", BASE_URL)
        if (session != null) {
            request.tag(RsiSession::class.java, session).header("x-rsi-token", session.token)
                .header("x-rsi-device", session.device)
                .header("x-csrf-token", session.csrf)
        }
        val built = request.build()
        val transport = if (session == null) anonymousStoreClient else client
        transport.newCall(built).execute().use { response ->
            if (response.code == 429) {
                val now = System.currentTimeMillis()
                val retryAt = response.header("Retry-After")?.toLongOrNull()?.takeIf { it in 0..Int.MAX_VALUE }?.let { now + it * 1000 }
                    ?: response.headers.getDate("Retry-After")?.time ?: (now + 60_000)
                publicGraphqlRetryAt.updateAndGet { maxOf(it, retryAt) }
                throw RsiStoreThrottled()
            }
            if (response.code == 401 && session != null && response.request.url == built.url &&
                !response.header("cf-mitigated").equals("challenge", ignoreCase = true)) throw RsiGraphqlUnauthorized()
            if (!response.isSuccessful) error("RSI GraphQL 请求失败：${response.code}")
            val result = JSONObject(response.body?.string().orEmpty())
            if (session != null && response.request.url == built.url) {
                acceptReadCredentials(session, response) { authenticatedAccountRead(result, session) }
            }
            return result
        }
    }

    private fun acceptReadCredentials(requested: RsiSession, response: okhttp3.Response, verified: () -> Boolean) {
        val url = response.request.url
        if (!isRsiOrigin(url) || !response.isSuccessful || response.header("cf-mitigated") == "challenge") return
        val issued = Cookie.parseAll(url, response.headers).filter { it.name in rsiCredentialNames }
        if (issued.isEmpty() || !verified()) return
        synchronized(prefs) {
            val current = session() ?: return
            val next = mergeIssuedRsiCredentials(requested, current, url, issued) ?: return
            if (next != current) persistCredentials(next)
        }
    }

    private fun persistCredentials(value: RsiSession) {
        prefs.edit().putString(KEY_TOKEN, value.token).putString(KEY_DEVICE, value.device)
            .putString(KEY_SITE_COOKIES, encodeSiteCookies(value.scopedSiteCookies()))
            .remove(KEY_AUTH).remove(KEY_AUTH_PATH).remove(KEY_AUTH_EXPIRY)
            .putLong(KEY_TOKEN_REVISION, value.tokenRevision).putLong(KEY_DEVICE_REVISION, value.deviceRevision)
            .putLong(KEY_AUTH_REVISION, value.authRevision).apply()
    }

    private fun request(endpoint: String, body: JSONObject): JSONObject {
        val builder = Request.Builder()
            .url(BASE_URL + endpoint)
            .post(singleUseRsiBody(body.toString().toRequestBody(jsonType)))
            .header("Content-Type", jsonType.toString())
            .header("User-Agent", USER_AGENT)
            .header("Referer", BASE_URL)
        if (endpoint.contains("signin")) {
            // RsiApiClient adds these launcher headers on every request after
            // the first response, including the CAPTCHA retry.
            if (pendingToken.isNotBlank()) builder.header("x-rsi-token", pendingToken)
            if (pendingDevice.isNotBlank()) builder.header("x-rsi-device", pendingDevice)
        }
        if (endpoint.endsWith("signin/multiStep")) {
            if (pendingDevice.isNotBlank()) builder.header("x-rsi-device", pendingDevice)
            if (pendingToken.isNotBlank()) builder.header("x-rsi-token", pendingToken)
            // Leave the Cookie header to OkHttp's CookieJar. The challenge
            // cookie returned by the captcha endpoint must be sent together
            // with any launcher cookies; replacing it with a hand-built list
            // was the reason valid answers were rejected.
        }
        challengeClient.newCall(builder.build()).execute().use { response ->
            val text = response.body?.string().orEmpty()
            if (!response.isSuccessful && text.isBlank()) error("RSI 登录请求失败：${response.code}")
            if (isRsiOrigin(response.request.url)) Cookie.parseAll(response.request.url, response.headers).forEach(::captureCookie)
            // Never propagate an unparsed login response through a platform exception.
            return try { JSONObject(text.ifBlank { "{}" }) } catch (_: org.json.JSONException) {
                error("RSI 登录未完成")
            }
        }
    }

    private fun parseLogin(json: JSONObject, email: String, device: String): RsiLoginResult {
        val code = json.optString("code")
        val message = json.optString("msg").ifBlank { json.optString("message") }.ifBlank { "RSI 登录未完成" }
        val data = json.optJSONObject("data")
        val responseToken = (data?.opt("session_id") as? String).orEmpty().ifBlank { cookieToken }
        val responseDevice = (data?.opt("device_id") as? String).orEmpty()
            .ifBlank { cookieDevice }
            .ifBlank { device }
            .ifBlank { pendingDevice }
        if (code == "ErrMultiStepRequired" || code == "ErrCaptchaRequiredLauncher") {
            pendingEmail = email
            pendingDevice = responseDevice
            pendingToken = responseToken
            savePending()
            if (restoring != null) recoveryStep = if (code == "ErrMultiStepRequired")
                RsiLoginStep.NEED_CODE else RsiLoginStep.NEED_CAPTCHA
            return if (code == "ErrMultiStepRequired") {
                RsiLoginResult(RsiLoginStep.NEED_CODE, "需要输入 RSI 验证码")
            } else {
                RsiLoginResult(RsiLoginStep.NEED_CAPTCHA, "需要输入验证码")
            }
        }
        if (code == "ErrWrongPassword_email") {
            if (restoring != null) prefs.edit().remove(KEY_SECRET).apply()
            return RsiLoginResult(RsiLoginStep.FAILED, "邮箱或密码错误")
        }
        if (code == "ErrMaxThrottleLogin") return RsiLoginResult(RsiLoginStep.FAILED, "登录过于频繁，请稍后再试")
        val retryCaptcha = code.equals("ErrCaptchaInvalid", ignoreCase = true) ||
            code.equals("ErrCaptchaIncorrect", ignoreCase = true) ||
            code.equals("ErrCaptchaFailed", ignoreCase = true) ||
            message.contains("captcha", ignoreCase = true) &&
                (message.contains("invalid", true) || message.contains("incorrect", true) || message.contains("wrong", true))
        val success = when (val value = json.opt("success")) {
            is Number -> value.toInt() == 1
            is Boolean -> value
            is String -> value == "1" || value.equals("true", ignoreCase = true)
            else -> false
        } || code == "ErrNoGamePackage"
        if (retryCaptcha) return RsiLoginResult(
            RsiLoginStep.FAILED,
            "图形验证码无效，请重新输入",
            retryCaptcha = true,
        )
        if (!success || data == null && code != "ErrNoGamePackage") return RsiLoginResult(RsiLoginStep.FAILED, message)
        if (responseToken.isBlank()) return RsiLoginResult(RsiLoginStep.FAILED, "RSI 未返回会话令牌")
        if (responseDevice.isBlank()) return RsiLoginResult(RsiLoginStep.FAILED, "RSI 未返回设备凭据")
        val candidate = RsiSession(email, responseDevice, responseToken, siteCookies = loginSiteCookies.toMap())
        val recovery = restoring
        val verified = if (recovery != null) {
            verifyRecoveredAccount(candidate)
        } else candidate
        val stored = synchronized(prefs) {
            val oldGeneration = prefs.getLong(KEY_GENERATION, 0)
            check(oldGeneration == pendingGeneration && email.isNotBlank()) { "账户已切换" }
            val stored = if (recovery == null) verified.copy(generation = oldGeneration + 1)
            else {
                val current = session() ?: throw RsiWebSessionExpired()
                check(current.generation == recovery.generation && current.tokenRevision == recovery.tokenRevision &&
                    current.deviceRevision == recovery.deviceRevision && remembersPassword()) { "账户已切换" }
                current.reauthenticated(verified)
            }
            val update = prefs.edit().putString(KEY_EMAIL, stored.email).putString(KEY_DEVICE, stored.device)
                .putString(KEY_TOKEN, stored.token).putString(KEY_SITE_COOKIES, encodeSiteCookies(stored.siteCookies))
                .putString(KEY_SECRET, pendingEnvelope)
                .remove(KEY_AUTH).remove(KEY_AUTH_PATH).remove(KEY_AUTH_EXPIRY)
                .putLong(KEY_GENERATION, stored.generation).putLong(KEY_TOKEN_REVISION, stored.tokenRevision)
                .putLong(KEY_DEVICE_REVISION, stored.deviceRevision).putLong(KEY_AUTH_REVISION, stored.authRevision)
                .remove(KEY_CSRF)
            // Cool down failures only. A verified recovery must not block the next expiry.
            update.remove(KEY_RETRY_AT)
            update.apply()
            stored
        }
        clearChallenge()
        cookieJar.clear()
        prefs.edit()
            .remove(KEY_PENDING_EMAIL)
            .remove(KEY_PENDING_DEVICE)
            .remove(KEY_PENDING_TOKEN)
            .remove(KEY_PENDING_AUTH)
            .apply()
        return RsiLoginResult(RsiLoginStep.AUTHENTICATED, "登录成功", stored)
    }

    private var cookieToken: String = ""
    private val loginSiteCookies = linkedMapOf<String, RsiSiteCookie>()
    private var cookieDevice: String = ""
    private fun captureCookie(cookie: Cookie) {
        if (cookie.domain != "robertsspaceindustries.com") return
        if (cookie.expiresAt <= System.currentTimeMillis()) {
            if (cookie.name == "Rsi-Account-Auth") loginSiteCookies.remove(cookie.path)
            return
        }
        if (cookie.value.isBlank()) return
        when (cookie.name) {
            "Rsi-Token" -> cookieToken = cookie.value
            "Rsi-Account-Auth" -> {
                loginSiteCookies[cookie.path] = RsiSiteCookie(cookie.value, cookie.expiresAt, 0)
            }
            "_rsi_device" -> cookieDevice = cookie.value
        }
    }

    private fun savePending() = prefs.edit()
        .putString(KEY_PENDING_EMAIL, pendingEmail)
        .apply()

    companion object {
        // Reopening an Activity must not reset RSI's Retry-After for catalog reads.
        private val publicGraphqlRetryAt = java.util.concurrent.atomic.AtomicLong()

        // Old screen jobs can finish after Activity recreation. All hosts in this
        // process must serialize challenges, account removal and credential recovery.
        private val signInLock = Mutex()
        private const val IDENTITY = "query { account { isAnonymous ... on RsiAuthenticatedAccount { email nickname username } } }"
        private const val BASE_URL = "https://robertsspaceindustries.com/"
        private const val WEB_AUTH_ENDPOINT = "api/account/v2/setAuthToken"
        private const val USER_AGENT = "Mozilla/5.0 (Android) AppleWebKit/537.36 Chrome/122 Safari/537.36"
        private const val KEY_SECRET = "remembered_login_v1"
        private const val KEY_RETRY_AT = "login_retry_at"
        private const val KEY_EMAIL = "email"
        private const val KEY_LOGIN_EMAIL_DRAFT = "login_email_draft"
        private const val KEY_DEVICE = "device"
        private const val KEY_TOKEN = "token"
        private const val KEY_AUTH = "account_auth"
        private const val KEY_AUTH_PATH = "account_auth_path"
        private const val KEY_AUTH_EXPIRY = "account_auth_expiry"
        private const val KEY_SITE_COOKIES = "site_cookies_by_path_v1"
        private const val KEY_CSRF = "csrf"
        private const val KEY_GENERATION = "session_generation"
        private const val KEY_TOKEN_REVISION = "token_revision"
        private const val KEY_DEVICE_REVISION = "device_revision"
        private const val KEY_AUTH_REVISION = "site_cookie_revision"
        private const val KEY_PENDING_EMAIL = "pending_email"
        private const val KEY_PENDING_DEVICE = "pending_device"
        private const val KEY_PENDING_TOKEN = "pending_token"
        private const val KEY_PENDING_AUTH = "pending_auth"
    }
}

internal fun isRsiOrigin(url: HttpUrl) = url.isHttps && url.port == 443 && url.host == "robertsspaceindustries.com"

internal fun hasExplicitAuthPath(headers: List<String>): Boolean {
    val header = headers.lastOrNull { it.substringBefore('=').trim() == "Rsi-Account-Auth" } ?: return false
    return header.split(';').drop(1).any { it.substringBefore('=').trim().equals("Path", ignoreCase = true) }
}

/** A cookie path applies to later requests, not the endpoint that issued the cookie. */
internal fun singleUseRsiBody(payload: okhttp3.RequestBody): okhttp3.RequestBody = object : okhttp3.RequestBody() {
    override fun contentType() = payload.contentType()
    override fun contentLength() = payload.contentLength()
    override fun isOneShot() = true
    override fun writeTo(sink: okio.BufferedSink) = payload.writeTo(sink)
}

internal fun acceptedWebSessionCookies(
    requested: RsiSession, current: RsiSession, url: HttpUrl, cookies: List<Cookie>,
): RsiSession? {
    if (requested.email != current.email || requested.device != current.device || requested.token != current.token) return null
    if (!isRsiOrigin(url) || url.encodedPath != "/api/account/v2/setAuthToken") return null
    return mergeIssuedRsiCredentials(requested, current, url, cookies)
}

internal class RsiCookieJar(
    private val keepChallengeCredentials: Boolean = false,
    private val sessionProvider: () -> RsiSession?,
) : CookieJar {
    private val jar = linkedMapOf<String, Cookie>()

    @Synchronized
    override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
        if (!isRsiOrigin(url)) return
        cookies.forEach { cookie ->
            if (!keepChallengeCredentials && cookie.name in rsiCredentialNames) return@forEach
            val key = "${cookie.domain};${cookie.path};${cookie.name.lowercase()}"
            if (cookie.expiresAt < System.currentTimeMillis()) jar.remove(key)
            else jar[key] = cookie
        }
    }

    @Synchronized
    override fun loadForRequest(url: HttpUrl): List<Cookie> =
        rsiRequestCookies(url, sessionProvider(), jar.values.toList())

    /** OkHttp's bridge may have loaded newer cookies since this request built its auth headers. */
    @Synchronized fun forSession(url: HttpUrl, captured: RsiSession): List<Cookie> =
        rsiRequestCookies(url, captured, jar.values.toList())

    @Synchronized
    fun clear() = jar.clear()
}

/** OkHttp replaces an explicit Cookie header when CookieJar returns any cookies.
 * Include persisted authentication here so a CSRF/challenge cookie cannot hide it. */
internal fun rsiRequestCookies(url: HttpUrl, session: RsiSession?, received: List<Cookie>): List<Cookie> {
    if (!isRsiOrigin(url)) return emptyList()
    val now = System.currentTimeMillis()
    val matched = received.filter { it.matches(url) && it.expiresAt > now }
    if (session == null) return matched.sortedByDescending { it.path.length }
    val cookies = matched.filterNot { it.name in rsiCredentialNames }.toMutableList()
    mapOf("_rsi_device" to session.device, "Rsi-Token" to session.token)
        .filterValues { it.isNotBlank() }.forEach { (name, token) ->
            Cookie.parse(url, "$name=$token; Path=/; Secure")?.let(cookies::add)
        }
    for ((path, grant) in session.scopedSiteCookies()) {
        if (grant.value.isBlank() || grant.expiresAt <= now) continue
        val site = Cookie.Builder().name("Rsi-Account-Auth").value(grant.value).hostOnlyDomain(url.host)
            .path(path).secure().httpOnly().expiresAt(grant.expiresAt).build()
        if (site.matches(url)) cookies += site
    }
    return cookies.sortedByDescending { it.path.length }
}

internal fun parseRsiCsrfToken(html: String): String? {
    val metaTags = Regex("(?is)<meta\\b[^>]*>").findAll(html)
    for (tag in metaTags) {
        val attributes = Regex(
            """(?is)([a-z_:][-a-z0-9_:.]*)\s*=\s*(["'])(.*?)\2""",
        ).findAll(tag.value).associate { match ->
            match.groupValues[1].lowercase() to decodeRsiHtmlAttribute(match.groupValues[3])
        }
        if (attributes["name"]?.equals("csrf-token", ignoreCase = true) == true) {
            return attributes["content"]?.trim()?.takeIf(String::isNotBlank)
        }
    }
    return null
}

private fun decodeRsiHtmlAttribute(value: String): String = value
    .replace("&quot;", "\"", ignoreCase = true)
    .replace("&#39;", "'", ignoreCase = true)
    .replace("&apos;", "'", ignoreCase = true)
    .replace("&amp;", "&", ignoreCase = true)
