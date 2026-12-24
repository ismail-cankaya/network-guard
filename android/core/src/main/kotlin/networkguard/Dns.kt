package networkguard

// Go karşılığı: internal/dns/message.go. İletinin yalnız soru bölümü okunur.

const val RCODE_FORMAT = 1
const val RCODE_FAILURE = 2
const val RCODE_NXDOMAIN = 3
const val RCODE_NOT_IMPLEMENTED = 4
private const val HEADER = 12

class Question(val name: String, val type: Int, val end: Int)

private fun ByteArray.u8(i: Int) = this[i].toInt() and 0xff
private fun ByteArray.u16(i: Int) = u8(i) shl 8 or u8(i + 1)

/** Sorguyu çözer; çözülemezse null. */
fun parseQuestion(m: ByteArray): Question? {
    if (m.size < HEADER || m.u16(4) != 1) return null
    val sb = StringBuilder()
    var i = HEADER
    while (true) {
        if (i >= m.size) return null
        val n = m.u8(i++)
        if (n == 0) break
        if (n > 63 || i + n > m.size || sb.length + n + 1 > 254) return null
        if (sb.isNotEmpty()) sb.append('.')
        for (k in i until i + n) {
            val c = m.u8(k).toChar()
            if (c == '.') return null // etiketin içindeki nokta, adı başka bir ada benzetirdi
            sb.append(if (c in 'A'..'Z') c + 32 else c)
        }
        i += n
    }
    if (i + 4 > m.size) return null
    return Question(sb.toString(), m.u16(i), i + 4)
}

fun isQuery(m: ByteArray) = m.size >= HEADER && m.u8(2) and 0x80 == 0
fun opcode(m: ByteArray) = m.u8(2) shr 3 and 0xf
fun truncated(m: ByteArray) = m.size >= HEADER && m.u8(2) and 0x02 != 0

/** Kayıtsız, [rcode]'lu yanıt; soru çözülemezse yalnız başlık. */
fun reply(query: ByteArray, rcode: Int): ByteArray? {
    if (query.size < HEADER) return null
    val q = parseQuestion(query)
    val r = query.copyOf(q?.end ?: HEADER)
    r[2] = (0x80 or (query.u8(2) and 0x79)).toByte()
    r[3] = (0x80 or rcode).toByte()
    r.fill(0, 4, HEADER)
    if (q != null) r[5] = 1
    return r
}

/** [r], [q] sorgusunun yanıtı: kimlik ve soru aynı. */
fun answers(r: ByteArray, q: ByteArray): Boolean {
    if (r.size < HEADER || q.size < HEADER || r.u8(2) and 0x80 == 0 || r[0] != q[0] || r[1] != q[1]) return false
    val a = parseQuestion(r) ?: return r.u16(4) == 0 && r.u8(3) and 0xf != 0
    val b = parseQuestion(q) ?: return false
    return a.name == b.name && a.type == b.type
}
