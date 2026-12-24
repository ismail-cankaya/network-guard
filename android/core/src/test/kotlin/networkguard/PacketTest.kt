package networkguard

import java.io.DataInputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.ServerSocket
import kotlin.concurrent.thread
import org.junit.jupiter.api.Assertions.assertArrayEquals
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

private fun hex(s: String) = s.filter { !it.isWhitespace() }.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
private fun u16(b: ByteArray, i: Int) = (b[i].toInt() and 0xff shl 8) or (b[i + 1].toInt() and 0xff)

/** Bağımsız hesap: başlık ve üst katman toplamı 0xffff olmalı. */
private fun check(b: ByteArray): Boolean {
    fun total(vararg parts: ByteArray): Int {
        val all = parts.flatMap { it.toList() }.toByteArray().let { if (it.size % 2 == 1) it + 0 else it }
        var s = 0L
        for (i in all.indices step 2) s += u16(all, i)
        while (s > 0xffff) s = (s and 0xffff) + (s shr 16)
        return s.toInt()
    }
    val v4 = b[0].toInt() shr 4 == 4
    val head = if (v4) 20 else 40
    val addr = if (v4) b.copyOfRange(12, 20) else b.copyOfRange(8, 40)
    val proto = b[if (v4) 9 else 6]
    val body = b.copyOfRange(head, b.size)
    val pseudo = byteArrayOf(0, proto, (body.size shr 8).toByte(), body.size.toByte())
    return (!v4 || total(b.copyOf(20)) == 0xffff) && total(addr, pseudo, body) == 0xffff
}

private fun query(id: Int, name: String): ByteArray {
    val labels = name.split('.').flatMap { listOf(it.length.toByte()) + it.toByteArray().toList() }
    return byteArrayOf((id shr 8).toByte(), id.toByte(), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0) + labels + byteArrayOf(0, 0, 1, 0, 1)
}

class PacketTest {
    private val q = query(0x4242, "a.com")

    private fun udp4(port: Int = 53, frag: Int = 0): ByteArray {
        val n = 28 + q.size
        return hex("4500") + byteArrayOf(0, n.toByte()) + hex("0001") + byteArrayOf((frag shr 8).toByte(), frag.toByte()) +
            hex("4011 0000 0a6f3501 0a6f3502 9c40") + byteArrayOf(0, port.toByte(), 0, (8 + q.size).toByte(), 0, 0) + q
    }

    @Test
    fun dns4() {
        val b = udp4()
        val p = parsePacket(b.copyOf(200), b.size) as Packet.Dns
        assertArrayEquals(q, p.query)
        val r = dnsReply(p, reply(q, RCODE_NXDOMAIN)!!)!!
        assertTrue(check(r))
        assertArrayEquals(hex("0a6f3502 0a6f3501 0035 9c40"), r.copyOfRange(12, 24))
        assertEquals(r.size, u16(r, 2))
    }

    @Test
    fun dns6() {
        val n = 8 + q.size
        val b = hex("60000000 00") + byteArrayOf(n.toByte()) + hex("1140") + ByteArray(15) + 1 + ByteArray(15) + 2 +
            hex("9c400035 00") + byteArrayOf(n.toByte(), 0, 0) + q
        val p = parsePacket(b, b.size) as Packet.Dns
        assertArrayEquals(q, p.query)
        assertTrue(check(dnsReply(p, q + 1)!!)) // tek sayıda bayt
    }

    @Test
    fun tcpReset() {
        val syn = hex("45000028 00010000 40060000 0a6f3501 01010101 9c4001bb 00000064 00000000 5002ffff 00000000")
        val r = (parsePacket(syn, syn.size) as Packet.Tcp).reset
        assertTrue(check(r))
        assertArrayEquals(hex("01010101 0a6f3501 01bb9c40 00000000 00000065 5014"), r.copyOfRange(12, 34))
        val ack = hex("45000028 00010000 40060000 0a6f3501 01010101 9c4001bb 00000065 80000001 5010ffff 00000000")
        val a = (parsePacket(ack, ack.size) as Packet.Tcp).reset
        assertArrayEquals(hex("80000001 00000000 5004"), a.copyOfRange(24, 34))
        syn[33] = 4 // RST'ye RST yok
        assertNull(parsePacket(syn, syn.size))
    }

    @Test
    fun ignoresOthers() {
        assertNull(udp4(port = 54).let { parsePacket(it, it.size) })
        assertNull(udp4(frag = 0x2000).let { parsePacket(it, it.size) })
        val b = udp4()
        for (n in 0 until b.size) assertNull(parsePacket(b, n)) // yarım paket
        val r = java.util.Random(1)
        repeat(200_000) {
            val x = ByteArray(r.nextInt(80)).also(r::nextBytes)
            if (x.isNotEmpty() && r.nextBoolean()) x[0] = if (r.nextBoolean()) 0x45 else 0x60
            parsePacket(x, x.size)
            parseQuestion(x)
        }
    }
}

class ResolverTest {
    /** Olağan sunucunun yerine geçer; [tc] ise UDP'de "sığmadı" der, TCP'de yanıtlar. */
    private class Upstream(tc: Boolean = false, before: (DatagramSocket, DatagramPacket) -> Unit = { _, _ -> }) : AutoCloseable {
        val udp = DatagramSocket(0, InetAddress.getLoopbackAddress())
        val tcp = ServerSocket(udp.localPort, 5, InetAddress.getLoopbackAddress())

        init {
            thread(isDaemon = true) {
                runCatching {
                    while (true) {
                        val p = DatagramPacket(ByteArray(2000), 2000)
                        udp.receive(p)
                        before(udp, p)
                        val q = p.data.copyOf(p.length)
                        val a = reply(q, 0)!! + 7
                        if (tc) a[2] = (a[2].toInt() or 2).toByte()
                        udp.send(DatagramPacket(a, a.size, p.socketAddress))
                    }
                }
            }
            thread(isDaemon = true) {
                runCatching {
                    while (true) tcp.accept().use { s ->
                        val d = DataInputStream(s.getInputStream())
                        val q = ByteArray(d.readUnsignedShort()).also(d::readFully)
                        val a = reply(q, 0)!! + 9
                        s.getOutputStream().write(byteArrayOf(0, a.size.toByte()) + a)
                    }
                }
            }
        }

        override fun close() {
            udp.close()
            tcp.close()
        }
    }

    private fun resolver(u: Upstream, vararg first: InetAddress) =
        Resolver({ it == "kapali.com" }, { first.toList() + InetAddress.getLoopbackAddress() }, u.udp.localPort)

    @Test
    fun openAndClosed() = Upstream().use { u ->
        val q = query(1, "acik.com")
        assertArrayEquals(reply(q, 0)!! + 7, resolver(u).resolve(q))
        val k = query(2, "KAPALI.com")
        assertArrayEquals(reply(k, RCODE_NXDOMAIN), resolver(u).resolve(k))
        assertNull(resolver(u).resolve(ByteArray(3)))
        assertNotNull(resolver(u).resolve(ByteArray(12)))
    }

    @Test
    fun truncatedGoesToTcp() = Upstream(tc = true).use { u ->
        assertEquals(9, resolver(u).resolve(query(1, "acik.com"))!!.last())
    }

    @Test
    fun nextServerAndForeignReply() = Upstream(before = { s, p ->
        val wrong = reply(p.data.copyOf(p.length), 0)!! + 66
        wrong[0] = (wrong[0].toInt() xor 0xff).toByte()
        s.send(DatagramPacket(wrong, wrong.size, p.socketAddress))
    }).use { u ->
        val dead = InetAddress.getByName("127.0.0.9")
        assertEquals(7, resolver(u, dead).resolve(query(1, "acik.com"))!!.last())
    }

    @Test
    fun noServer() {
        val r = Resolver({ false }, { emptyList() }).resolve(query(1, "acik.com"))!!
        assertEquals(RCODE_FAILURE, r[3].toInt() and 0xf)
    }
}
