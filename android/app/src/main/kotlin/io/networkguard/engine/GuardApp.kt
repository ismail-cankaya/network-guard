package io.networkguard.engine

import android.app.Application
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.util.Log
import java.net.InetAddress
import java.util.concurrent.CopyOnWriteArraySet
import networkguard.Engine
import networkguard.Gate
import networkguard.Health

/** Motorun tek örneği ve VPN'in ne zaman açılıp kapanacağı. */
class GuardApp : Application() {
    lateinit var engine: Engine
        private set
    /** Kendi uygulamasının kapısı; kayıt bozuksa açılmaz (parola yeniden sorulmadan konamasın). */
    val gate: Gate by lazy { Gate(engine, filesDir, getString(R.string.gate_name)) }
    val listeners = CopyOnWriteArraySet<(String) -> Unit>()

    private val main = Handler(Looper.getMainLooper())
    private val foreign = mutableSetOf<Network>() // başka uygulamaların VPN'leri; ana iş parçacığı
    private var service: GuardVpnService? = null
    private var starting = false // hizmet istendi, daha açılmadı

    /** Olağan ağın DNS sunucuları. Kendi VPN'imizin dışındayız: varsayılan ağ gerçek ağdır. */
    @Volatile
    var servers: List<InetAddress> = emptyList()
        private set
    private var strictDns = false

    override fun onCreate() {
        super.onCreate()
        engine = Engine(filesDir, BuildConfig.VERSION_NAME, "android", FEATURES, warn = { Log.w(TAG, it) })
        engine.onEvent = { line -> listeners.forEach { it(line) } }
        engine.onRules = { main.post { service?.restart() ?: sync() } }
        getSystemService(NotificationManager::class.java).createNotificationChannels(
            listOf(
                NotificationChannel(CHANNEL, getString(R.string.channel_state), NotificationManager.IMPORTANCE_MIN),
                NotificationChannel(CHANNEL_PROBLEM, getString(R.string.channel_problem), NotificationManager.IMPORTANCE_DEFAULT),
            ),
        )
        watchNetworks()
        val tick = object : Runnable {
            override fun run() {
                engine.tick()
                if (starting) sync() // istek karşılıksız kaldı
                main.postDelayed(this, 60_000)
            }
        }
        main.postDelayed(tick, 60_000)
        main.post { sync() }
    }

    private fun watchNetworks() {
        val cm = getSystemService(ConnectivityManager::class.java)
        cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            override fun onLinkPropertiesChanged(network: Network, p: LinkProperties) {
                servers = p.dnsServers
                strictDns = p.privateDnsServerName != null
                report()
            }

            override fun onLost(network: Network) {
                servers = emptyList()
            }
        }, main)
        val vpn = NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_VPN)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN).build()
        cm.registerNetworkCallback(vpn, object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, c: NetworkCapabilities) {
                if (!own(c) && foreign.add(network)) sync()
            }

            override fun onLost(network: Network) {
                if (foreign.remove(network)) sync()
            }
        }, main)
    }

    private fun own(c: NetworkCapabilities) =
        if (Build.VERSION.SDK_INT >= 30) c.ownerUid == Process.myUid() else service != null

    /**
     * Başka bir VPN açık mı; ana iş parçacığında. Ağlar doğrudan da sorulur: süreç yeni açıldıysa
     * bildirimler daha gelmemiştir.
     */
    val otherVpn: Boolean get() {
        if (service != null) return false
        val cm = getSystemService(ConnectivityManager::class.java)
        @Suppress("DEPRECATION") // bildirim beklemeden soran başka yol yok
        for (n in cm.allNetworks) {
            val c = cm.getNetworkCapabilities(n) ?: continue
            if (c.hasTransport(NetworkCapabilities.TRANSPORT_VPN) && !own(c)) foreign += n
        }
        return foreign.isNotEmpty()
    }

    /** VPN'i istenen duruma getirir; ana iş parçacığında. */
    fun sync() {
        val running = service
        starting = false
        when {
            !engine.engaged -> {
                running?.close()
                notifyProblem(null)
                // Kural yok; izin eksikse kuralı göndermeden önce bilinsin.
                val ready = otherVpn || VpnService.prepare(this) == null
                engine.setHealth(if (ready) Health(true) else Health(false, "vpn_permission"))
            }
            running != null -> report()
            // prepare() izin eskiden verilmişse öteki VPN'i kapatır: önce bakılır.
            otherVpn -> problem("vpn", R.string.problem_vpn)
            VpnService.prepare(this) != null -> problem("vpn_permission", R.string.problem_permission)
            else -> try {
                startForegroundService(Intent(this, GuardVpnService::class.java))
                starting = true
            } catch (e: IllegalStateException) { // arka planda başlatılamadı
                Log.w(TAG, "başlatılamadı", e)
                problem("vpn_permission", R.string.problem_permission)
            }
        }
    }

    fun started(s: GuardVpnService) {
        service = s
        starting = false
        notifyProblem(null)
        report()
    }

    /** [problem] null: istenerek durdu. */
    fun stopped(problem: String?) {
        service = null
        starting = false
        when (problem) {
            null -> {}
            "vpn" -> problem(problem, R.string.problem_vpn)
            else -> problem(problem, R.string.problem_permission)
        }
    }

    private fun report() {
        if (service != null) engine.setHealth(if (strictDns) Health(false, "private_dns") else Health(true))
    }

    private fun problem(what: String, text: Int) {
        engine.setHealth(Health(false, what))
        notifyProblem(getString(text))
    }

    private fun setupIntent() = PendingIntent.getActivity(
        this, 0, Intent(this, SetupActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
    )

    private fun notifyProblem(text: String?) {
        val nm = getSystemService(NotificationManager::class.java)
        if (text == null) return nm.cancel(ID_PROBLEM)
        nm.notify(
            ID_PROBLEM,
            Notification.Builder(this, CHANNEL_PROBLEM).setSmallIcon(R.drawable.ic_shield)
                .setContentTitle(getString(R.string.problem_title)).setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text)).setOnlyAlertOnce(true)
                .setContentIntent(setupIntent()).build(),
        )
    }

    fun stateNotification(): Notification = Notification.Builder(this, CHANNEL).setSmallIcon(R.drawable.ic_shield)
        .setContentTitle(getString(R.string.running)).setOngoing(true).setContentIntent(setupIntent()).build()

    companion object {
        const val TAG = "NetworkGuard"
        const val ID_STATE = 1
        private const val ID_PROBLEM = 2
        private const val CHANNEL = "state"
        private const val CHANNEL_PROBLEM = "problem"

        /** Kişi ve profil yok: Android'de tek kişi vardır (ADR-0015). */
        private val FEATURES = listOf("sites", "log", "allowlist", "schedules", "passes", "check", "protect", "backup")

        fun of(c: Context) = c.applicationContext as GuardApp
    }
}

/** Açılışta ve güncellemeden sonra süreç başlar; gerisini [GuardApp.onCreate] yapar. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = GuardApp.of(context).sync()
}
