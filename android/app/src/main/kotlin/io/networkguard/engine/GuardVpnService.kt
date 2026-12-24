package io.networkguard.engine

import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.system.OsConstants
import android.util.Log
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.net.Inet4Address
import java.net.InetAddress
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import networkguard.Lists
import networkguard.Packet
import networkguard.Resolver
import networkguard.dnsReply
import networkguard.parsePacket

/**
 * Yalnız DNS'i kendine yönlendiren yerel VPN (ADR-0020): öteki trafik buraya hiç uğramaz. Bilinen
 * şifreli DNS sunucularının adresleri de gelir; onlara bağlantı reddedilir.
 */
class GuardVpnService : VpnService() {
    private val app get() = GuardApp.of(this)
    private var tun: ParcelFileDescriptor? = null
    private var closed = false

    private val workers = ThreadPoolExecutor(THREADS, THREADS, 30, TimeUnit.SECONDS, LinkedBlockingQueue(QUEUE)) { _, _ -> }
        .apply { allowCoreThreadTimeOut(true) } // kuyruk doluysa sorgu düşer, program yeniden sorar

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = app.stateNotification()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(GuardApp.ID_STATE, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SYSTEM_EXEMPTED)
        } else {
            startForeground(GuardApp.ID_STATE, n)
        }
        // Android kapanan örneği yeniden kullanabilir: yeni istek onu yeniden açar.
        closed = false
        if (!app.engine.engaged) {
            close()
            return START_NOT_STICKY
        }
        if (tun == null) {
            if (!open()) {
                end("vpn_permission")
                return START_NOT_STICKY
            }
            app.started(this)
        }
        return START_STICKY
    }

    /** Yeni kart açıp eskisini kapatır: Android'in DNS önbelleği de böylece boşalır. */
    fun restart() {
        if (!app.engine.engaged) return app.sync()
        if (!open()) end("vpn_permission")
    }

    private fun open(): Boolean {
        val b = Builder().setSession(getString(R.string.app_name)).setMtu(MTU).setBlocking(true)
            .addAddress(ADDRESS4, 32).addAddress(ADDRESS6, 128).addDnsServer(DNS).addRoute(DNS, 32)
            // Rotası olmayan trafik olağan ağdan gider.
            .allowFamily(OsConstants.AF_INET).allowFamily(OsConstants.AF_INET6)
            .setMetered(false)
            .addDisallowedApplication(packageName) // kendi sorgularımız gerçek ağa gitsin
        for (s in Lists.secureDns) {
            val a = InetAddress.getByName(s) // yalın adres: ağa sorulmaz
            b.addRoute(a, if (a is Inet4Address) 32 else 128)
        }
        val next = try {
            b.establish()
        } catch (e: RuntimeException) { // izin geri alınmış ya da sistem reddetti
            Log.w(GuardApp.TAG, "VPN açılamadı", e)
            null
        } ?: return false
        val old = tun
        tun = next
        read(next)
        old?.close()
        return true
    }

    private fun read(fd: ParcelFileDescriptor) {
        val resolver = Resolver(app.engine::blocked, { app.servers })
        thread(name = "netguard-tun", isDaemon = true) {
            val input = FileInputStream(fd.fileDescriptor)
            val output = FileOutputStream(fd.fileDescriptor)
            fun send(b: ByteArray) = try {
                synchronized(output) { output.write(b) }
            } catch (_: IOException) {
                // kart kapandı
            }
            val buf = ByteArray(MTU)
            try {
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    when (val p = parsePacket(buf, n)) {
                        is Packet.Tcp -> send(p.reset)
                        is Packet.Dns -> workers.execute {
                            resolver.resolve(p.query)?.let { a -> dnsReply(p, a) }?.takeIf { it.size <= MTU }?.let(::send)
                        }
                        null -> {}
                    }
                }
            } catch (_: IOException) {
                // kart kapandı
            }
            Handler(Looper.getMainLooper()).post { if (tun === fd) end("vpn_permission") }
        }
    }

    /** Başka bir VPN açıldı ya da izin Ayarlar'dan geri alındı. */
    override fun onRevoke() {
        Handler(Looper.getMainLooper()).post { end("vpn") }
    }

    /** İstenerek durdurma. */
    fun close() = end(null)

    private fun end(problem: String?) {
        if (closed) return
        closed = true
        tun.also { tun = null }?.close()
        app.stopped(problem)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        if (!closed) end("vpn_permission")
        workers.shutdownNow()
        super.onDestroy()
    }

    private companion object {
        const val ADDRESS4 = "10.111.53.1"
        const val ADDRESS6 = "fd6e:6574:6775::1"
        const val DNS = "10.111.53.2"
        const val MTU = 16384 // büyük yanıtlar tek pakette
        const val THREADS = 32
        const val QUEUE = 512
    }
}
