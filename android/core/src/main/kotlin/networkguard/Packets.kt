package networkguard

/** Sanal ağ kartından gelen paketin işe yarayan bölümü. Adresler ham baytlardır. */
sealed interface Packet {
    /** 53 numaralı kapıya UDP sorgusu. */
    class Dns(val from: ByteArray, val fromPort: Int, val to: ByteArray, val toPort: Int, val query: ByteArray) : Packet

    /** Bağlantı isteği; hemen reddedilir ki program beklemesin. */
    class Tcp(val reset: ByteArray) : Packet
}

private const val UDP = 17
private const val TCP = 6

private fun ByteArray.u8(i: Int) = this[i].toInt() and 0xff
private fun ByteArray.u16(i: Int) = u8(i) shl 8 or u8(i + 1)
private fun ByteArray.u32(i: Int) = u16(i).toLong() shl 16 or u16(i + 2).toLong()
private fun ByteArray.put16(i: Int, v: Int) {
    this[i] = (v shr 8).toByte()
    this[i + 1] = v.toByte()
}
private fun ByteArray.put32(i: Int, v: Long) {
    put16(i, (v shr 16).toInt() and 0xffff)
    put16(i + 2, v.toInt() and 0xffff)
}

/** Paketi çözer; ilgilenilmeyen ya da bozuk paket null. Bölünmüş paket ve IPv6 ek başlığı okunmaz. */
fun parsePacket(b: ByteArray, len: Int): Packet? {
    if (len < 20) return null
    val head: Int
    val proto: Int
    val end: Int
    val addr: Int
    val src: Int
    when (b.u8(0) shr 4) {
        4 -> {
            head = (b.u8(0) and 0xf) * 4
            end = b.u16(2)
            if (head < 20 || b.u16(6) and 0x3fff != 0) return null
            proto = b.u8(9)
            src = 12
            addr = 4
        }
        6 -> {
            head = 40
            if (len < head) return null
            end = head + b.u16(4)
            proto = b.u8(6)
            src = 8
            addr = 16
        }
        else -> return null
    }
    if (end > len || end < head) return null
    val from = b.copyOfRange(src, src + addr)
    val to = b.copyOfRange(src + addr, src + 2 * addr)
    return when (proto) {
        UDP -> {
            if (end < head + 8) return null
            val n = b.u16(head + 4)
            if (n < 8 || head + n > end || b.u16(head + 2) != 53) return null
            Packet.Dns(from, b.u16(head), to, 53, b.copyOfRange(head + 8, head + n))
        }
        TCP -> {
            if (end < head + 20) return null
            val flags = b.u8(head + 13)
            if (flags and 0x04 != 0) return null // RST'ye yanıt verilmez
            val data = end - head - (b.u8(head + 12) shr 4) * 4
            if (data < 0) return null
            // SYN ve FIN birer bayt sayılır.
            val ack = b.u32(head + 4) + data + (flags shr 1 and 1) + (flags and 1)
            val t = ByteArray(20)
            t.put16(0, b.u16(head + 2))
            t.put16(2, b.u16(head))
            if (flags and 0x10 != 0) {
                t.put32(4, b.u32(head + 8))
                t[13] = 0x04
            } else {
                t.put32(8, ack and 0xffffffff)
                t[13] = 0x14 // RST, ACK
            }
            t[12] = (5 shl 4).toByte()
            Packet.Tcp(ip(to, from, TCP, t, 16))
        }
        else -> null
    }
}

/** Sorgunun yanıt paketi. */
fun dnsReply(p: Packet.Dns, answer: ByteArray): ByteArray? {
    val n = 8 + answer.size
    if (n > 65000) return null
    val u = ByteArray(n)
    u.put16(0, p.toPort)
    u.put16(2, p.fromPort)
    u.put16(4, n)
    answer.copyInto(u, 8)
    return ip(p.to, p.from, UDP, u, 6)
}

/** IP başlığını ve sağlama toplamlarını yazar; [sumAt] üst katman toplamının yeridir. */
private fun ip(from: ByteArray, to: ByteArray, proto: Int, body: ByteArray, sumAt: Int): ByteArray {
    val v4 = from.size == 4
    val head = if (v4) 20 else 40
    val b = ByteArray(head + body.size)
    if (v4) {
        b[0] = 0x45
        b.put16(2, b.size)
        b.put16(6, 0x4000) // bölünmesin
        b[8] = 64
        b[9] = proto.toByte()
        from.copyInto(b, 12)
        to.copyInto(b, 16)
        b.put16(10, fold(sum(b, 0, 20)))
    } else {
        b[0] = 0x60
        b.put16(4, body.size)
        b[6] = proto.toByte()
        b[7] = 64
        from.copyInto(b, 8)
        to.copyInto(b, 24)
    }
    body.copyInto(b, head)
    val s = fold(sum(from, 0, from.size) + sum(to, 0, to.size) + proto + body.size + sum(body, 0, body.size))
    b.put16(head + sumAt, if (s == 0 && proto == UDP) 0xffff else s)
    return b
}

private fun sum(b: ByteArray, from: Int, to: Int): Long {
    var s = 0L
    var i = from
    while (i + 1 < to) {
        s += b.u16(i)
        i += 2
    }
    if (i < to) s += b.u8(i) shl 8
    return s
}

private fun fold(v: Long): Int {
    var s = v
    while (s shr 16 != 0L) s = (s and 0xffff) + (s shr 16)
    return s.toInt().inv() and 0xffff
}
