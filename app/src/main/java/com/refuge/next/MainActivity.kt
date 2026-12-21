package com.refuge.next

import android.os.SystemClock
import android.util.Log
import com.refuge.next.flutter.RefugeData
import com.refuge.next.data.RsiStoreThrottled
import com.refuge.next.data.RsiWebSessionExpired
import com.refuge.next.flutter.RsiCheckoutViewFactory
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.ensureActive
import androidx.lifecycle.lifecycleScope
import org.json.JSONObject

class MainActivity : FlutterFragmentActivity() {
    private val benchmark get() = BuildConfig.BUILD_TYPE != "release" && intent.getBooleanExtra("refuge.benchmark", false)
    private val timingBatch = Regex("[0-9,;\\-]{1,3700}")
    private val data by lazy {
        RefugeData(this,
            onDictionaryUpdated = { version -> runOnUiThread { api?.invokeMethod("dictionary.updated", version) } },
            onPublicCatalog = { owner -> runOnUiThread { api?.invokeMethod("store.publicCatalog", owner) } })
    }
    private var scene: com.refuge.next.flutter.ShipSurface? = null
    private var api: MethodChannel? = null

    override fun getDartEntrypointArgs(): List<String> {
        val initial = data.initial()
        // Initializing the repository starts its account snapshot and dictionary
        // preloads. Overlap them with Dart startup instead of the first list call.
        if (initial["authenticated"] == true) lifecycleScope.launch(Dispatchers.IO) { data.hangar }
        return listOf(JSONObject(initial).apply { if (benchmark) put("benchmark", true) }.toString())
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory("refuge/rsi-checkout", RsiCheckoutViewFactory(data))
        api = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "refuge/app").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "app.firstContent") {
                    reportFullyDrawn()
                    if (BuildConfig.BUILD_TYPE == "review" || benchmark) android.util.Log.i("RefugeStartup", "processToContentMs=" +
                        (android.os.SystemClock.uptimeMillis() - android.os.Process.getStartUptimeMillis()))
                    result.success(null)
                    return@setMethodCallHandler
                }
                if (call.method == "app.frameTimings") {
                    val samples = call.argument<String>("samples")
                    if (benchmark && samples != null && timingBatch.matches(samples)) android.util.Log.i("RefugeFrameTiming", samples)
                    result.success(null)
                    return@setMethodCallHandler
                }
                val arguments = call.arguments<Map<String, Any?>>() ?: emptyMap()
                if (call.method.startsWith("terminal.model")) {
                    val view = scene ?: com.refuge.next.flutter.ShipSurface(applicationContext, flutterEngine.renderer)
                        .also { scene = it }
                    fun arg(k: String) = arguments[k] as Number
                    when (call.method) {
                        "terminal.model.prepare" -> {
                            view.prepare(arg("id").toInt(),arg("color").toInt(),arg("aspect").toFloat())
                            result.success(null)
                        }
                        "terminal.model.invalidate" -> { view.trimIdle(); result.success(null) }
                        "terminal.model" -> view.open(arg("id").toInt(),arg("color").toInt(),arg("aspect").toFloat(),result)
                        "terminal.model.turn" -> {
                            view.rotate(arg("texture").toLong(),arg("yaw").toFloat(),arg("pitch").toFloat(),arg("zoom").toFloat(),arg("aspect").toFloat(),
                                arg("dx").toFloat(),arg("dy").toFloat())
                            result.success(null)
                        }
                        "terminal.model.close" -> { view.close(arg("texture").toLong()); result.success(null) }
                        else -> result.notImplemented()
                    }
                    return@setMethodCallHandler
                }
                val timeCache = benchmark && call.method == "hangar.list" && arguments["cacheOnly"] == true
                val received = if (timeCache) SystemClock.elapsedRealtime() else 0L
                lifecycleScope.launch(Dispatchers.IO) {
                    try {
                        val payload = data.call(call.method, arguments)
                        ensureActive()
                        val ready = if (timeCache) SystemClock.elapsedRealtime() else 0L
                        // Result is thread-safe. Encoding a large inventory belongs
                        // on this worker so the Android UI thread can dispatch input.
                        result.success(payload)
                        if (timeCache) {
                            val encoded = SystemClock.elapsedRealtime()
                            Log.i("RefugeStartup", "cacheLoadMs=${ready - received} replyMs=${encoded - ready}")
                        }
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (error: Exception) {
                        val code = when (error) {
                            is RsiWebSessionExpired -> "rsi_session_expired"
                            is RsiStoreThrottled -> "rsi_store_throttled"
                            else -> "request_failed"
                        }
                        result.error(code, error.localizedMessage ?: "请求失败", null)
                    }
                }
            }
        }
    }

    override fun onStop() { scene?.trimIdle(); super.onStop() }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        scene?.dispose()
        scene = null
        api?.setMethodCallHandler(null)
        api = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
