package io.networkguard.engine

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/** VPN iznini ister. Uzaktan kontrol uygulaması ya da bildirim açar. */
class SetupActivity : Activity() {
    private lateinit var text: TextView
    private lateinit var next: Button

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        title = getString(R.string.app_name)
        val pad = (20 * resources.displayMetrics.density).toInt()
        text = TextView(this).apply { textSize = 16f }
        next = Button(this).apply { setOnClickListener { ask() } }
        setContentView(
            ScrollView(this).apply {
                addView(
                    LinearLayout(context).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(pad, pad, pad, pad)
                        addView(text)
                        addView(next, LinearLayout.LayoutParams(-2, -2).apply { gravity = Gravity.END; topMargin = pad })
                    },
                )
            },
        )
        val other = if (GuardApp.of(this).otherVpn) "\n\n" + getString(R.string.setup_other_vpn) else ""
        show(getString(R.string.setup_text) + other, R.string.allow) { ask() }
    }

    private fun show(t: String, button: Int, f: () -> Unit) {
        text.text = t
        next.setText(button)
        next.setOnClickListener { f() }
    }

    private fun ask() {
        val consent = VpnService.prepare(this) ?: return done(true)
        startActivityForResult(consent, REQUEST)
    }

    override fun onActivityResult(request: Int, result: Int, data: Intent?) {
        super.onActivityResult(request, result, data)
        if (request == REQUEST) done(result == RESULT_OK)
    }

    private fun done(ok: Boolean) {
        setResult(if (ok) RESULT_OK else RESULT_CANCELED)
        show(getString(if (ok) R.string.setup_ready else R.string.setup_denied), R.string.close) { finish() }
        GuardApp.of(this).sync()
        if (ok && Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST)
        }
    }

    private companion object {
        const val REQUEST = 1
    }
}
