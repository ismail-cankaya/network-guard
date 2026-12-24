package networkguard

import java.io.DataInputStream
import java.io.IOException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.net.SocketTimeoutException

/** Kapalı siteye "yok" der, ötekini olağan DNS sunucusuna sorar. Go karşılığı: internal/dns/server.go. */
class Resolver(
    private val blocked: (String) -> Boolean,
    /** Olağan sunucular; her sorguda okunur. */
    private val servers: () -> List<InetAddress>,
    private val port: Int = 53,
) {
    /** Yanıt; sorgu değilse null. */
    fun resolve(q: ByteArray): ByteArray? {
        if (!isQuery(q)) return null
        if (opcode(q) != 0) return reply(q, RCODE_NOT_IMPLEMENTED)
        val question = parseQuestion(q) ?: return reply(q, RCODE_FORMAT)
        if (blocked(question.name)) return reply(q, RCODE_NXDOMAIN)
        val until = System.nanoTime() + ALL_MS * 1_000_000L
        for (s in servers()) {
            if (System.nanoTime() > until) break
            try {
                ask(s, q)?.let { return it }
            } catch (_: IOException) {
                // sıradaki sunucu
            } catch (_: RuntimeException) {
                // adres kullanılamıyor ya da ağ izni yok: tek sorgu motoru düşürmesin
            }
        }
        return reply(q, RCODE_FAILURE)
    }

    private fun ask(server: InetAddress, q: ByteArray): ByteArray? {
        val to = InetSocketAddress(server, port)
        val r = DatagramSocket().use { s ->
            s.connect(to) // başka yerden gelen yanıt alınmasın
            s.send(DatagramPacket(q, q.size))
            receive(s, q)
        }
        return if (truncated(r)) askTcp(to, q) else r
    }

    /** Kimliği ya da sorusu tutmayan yanıt (sahte ya da geç) atlanır. */
    private fun receive(s: DatagramSocket, q: ByteArray): ByteArray {
        val end = System.nanoTime() + TRY_MS * 1_000_000L
        val buf = ByteArray(65535)
        while (true) {
            val left = (end - System.nanoTime()) / 1_000_000
            if (left <= 0) throw SocketTimeoutException()
            s.soTimeout = left.toInt()
            val p = DatagramPacket(buf, buf.size)
            s.receive(p)
            val a = buf.copyOf(p.length)
            if (answers(a, q)) return a
        }
    }

    /** Yanıt UDP'ye sığmadı. */
    private fun askTcp(to: InetSocketAddress, q: ByteArray): ByteArray? = Socket().use { s ->
        s.connect(to, TRY_MS)
        s.soTimeout = TRY_MS
        s.getOutputStream().write(byteArrayOf((q.size shr 8).toByte(), q.size.toByte()) + q)
        val input = DataInputStream(s.getInputStream())
        ByteArray(input.readUnsignedShort()).also(input::readFully).takeIf { answers(it, q) }
    }

    private companion object {
        const val TRY_MS = 2000
        const val ALL_MS = 6000
    }
}
