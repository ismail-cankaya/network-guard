package io.networkguard.engine

import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Güvenlik ağının kendi uygulaması (ADR-0023): ekran Flutter'da, istekler aynı süreçteki kapıya
 * gider. Ekran arkaya geçince kapı kilitlenir.
 */
class MainActivity : FlutterActivity() {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor() // parola doğrulama ekranı bekletmesin
    private var channel: MethodChannel? = null
    private val app get() = GuardApp.of(this)
    private val listener = { _: String -> changed() }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val prefs = getSharedPreferences("app", MODE_PRIVATE)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "netguard/app").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "ask" -> {
                        val line = call.arguments as String
                        worker.execute {
                            val r = runCatching { app.gate.handle(line) }
                            main.post { r.fold(result::success) { result.error("internal", null, null) } }
                        }
                    }
                    "setup" -> {
                        startActivity(Intent(this, SetupActivity::class.java))
                        result.success(null)
                    }
                    "language" -> result.success(prefs.getString("language", null))
                    "setLanguage" -> {
                        prefs.edit().putString("language", call.arguments as String).apply()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        app.listeners += listener
    }

    private fun changed() {
        main.post { channel?.invokeMethod("changed", null) }
    }

    override fun onStart() {
        super.onStart()
        changed()
    }

    override fun onStop() {
        worker.execute { runCatching { app.gate.lock() } }
        super.onStop()
    }

    override fun onDestroy() {
        app.listeners -= listener
        channel?.setMethodCallHandler(null)
        channel = null
        worker.shutdown()
        super.onDestroy()
    }
}
