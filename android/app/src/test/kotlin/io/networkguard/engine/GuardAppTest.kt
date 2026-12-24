package io.networkguard.engine

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Looper
import android.os.ParcelFileDescriptor
import java.time.Duration
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.annotation.RealObject
import org.robolectric.shadows.ShadowNetwork
import org.robolectric.shadows.ShadowNetworkCapabilities
import org.robolectric.shadows.ShadowService

/** İzni verilmiş VPN; gerçeğinde prepare() açık olan öteki VPN'i kapatır. */
@Implements(VpnService::class)
class ConsentedVpn : ShadowService() {
    companion object {
        var prepared = 0

        @JvmStatic
        @Implementation
        fun prepare(c: Context): Intent? {
            prepared++
            return null
        }
    }
}

/** Kartın ayarları yok sayılır: onları çözen Android işlevleri bilgisayarda yoktur. */
@Implements(VpnService.Builder::class)
class PipeBuilder {
    @RealObject
    private lateinit var real: VpnService.Builder

    @Implementation
    fun addAddress(address: String, prefix: Int) = real

    @Implementation
    fun addDnsServer(address: String) = real

    @Implementation
    fun addRoute(address: String, prefix: Int) = real

    @Implementation
    fun addDisallowedApplication(name: String) = real

    @Implementation
    fun establish(): ParcelFileDescriptor {
        opened++
        return ParcelFileDescriptor.createPipe()[0]
    }

    companion object {
        var opened = 0
    }
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], shadows = [ConsentedVpn::class, PipeBuilder::class])
class GuardAppTest {
    private val app get() = RuntimeEnvironment.getApplication() as GuardApp
    private val main get() = shadowOf(Looper.getMainLooper())
    private var seq = 0

    @Before
    fun reset() {
        ConsentedVpn.prepared = 0
        PipeBuilder.opened = 0
    }

    private fun mode(m: String) {
        if (seq == 0) {
            app.engine.handle("""{"v":1,"method":"netguard.managers.set","from":{"local":true,"proof":true},"params":{"id":"m","name":"T"}}""")
        }
        val r = app.engine.handle(
            """{"v":1,"method":"netguard.rules.put","from":{"id":"m","proof":true},"params":{"list":{"seq":${++seq},"mode":"$m","sites":[]}}}""",
        )
        assertFalse(r, "\"error\"" in r)
        main.idle()
    }

    private fun active() =
        "\"active\":true" in app.engine.handle("""{"v":1,"method":"netguard.status","from":{"id":"m"}}""")

    private fun started(): Intent? = shadowOf(app).nextStartedService

    /** Süreç açılırken bildirim gelmeden önce de öteki VPN görülür; prepare() çağrılıp kapatılmaz. */
    @Test
    fun keepsOtherVpnOnStart() {
        val cm = app.getSystemService(ConnectivityManager::class.java)
        val n = ShadowNetwork.newInstance(77)
        val c = ShadowNetworkCapabilities.newInstance()
        shadowOf(c).addTransportType(NetworkCapabilities.TRANSPORT_VPN)
        @Suppress("DEPRECATION")
        shadowOf(cm).addNetwork(n, cm.activeNetworkInfo)
        shadowOf(cm).setNetworkCapabilities(n, c)
        main.idle() // açılıştaki ilk sync()
        assertEquals(0, ConsentedVpn.prepared)
        mode("list")
        assertEquals(0, ConsentedVpn.prepared)
        assertNull(started())
        assertFalse(active())
    }

    /** Android kapanan örneği yeniden kullanırsa VPN yine açılır. */
    @Test
    fun closedServiceOpensAgain() {
        main.idle()
        mode("list")
        val s = Robolectric.buildService(GuardVpnService::class.java, checkNotNull(started())).create().startCommand(0, 1)
        // Durum değil açılan kart sayılır: sahte kart boş olduğundan okuyan iş parçacığı onu hemen kapatır.
        assertEquals(1, PipeBuilder.opened)
        mode("free")
        mode("list")
        assertNotNull(started())
        s.startCommand(0, 2)
        assertEquals(2, PipeBuilder.opened)
    }

    /** Karşılıksız kalan başlatma isteği yinelenir; açılınca yinelenmez. */
    @Test
    fun retriesLostStart() {
        main.idle()
        mode("list")
        assertNotNull(started())
        main.idleFor(Duration.ofSeconds(61))
        assertNotNull(started())
        Robolectric.buildService(GuardVpnService::class.java).create().startCommand(0, 1)
        main.idleFor(Duration.ofSeconds(121))
        assertNull(started())
    }

    /** Kendi uygulaması ilk parolayla yönetici olur; kilitlenince kuralları göremez. */
    @Test
    fun ownAppManages() {
        fun ask(method: String, params: String = "{}") = app.gate.handle("""{"v":1,"method":"$method","params":$params}""")
        val r = ask("netguard.password", """{"password":"1234"}""")
        assertTrue(r, "\"unlocked\":true" in r)
        assertFalse("\"error\"" in ask("netguard.rules.get"))
        app.gate.lock()
        assertTrue("proof_required" in ask("netguard.rules.get"))
    }
}
