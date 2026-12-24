package networkguard

import java.net.IDN

/** Yazılan adresi sade alan adına çevirir; site adı değilse null. Go: `rules.Normalize`. */
fun normalizeSite(input: String): String? {
    var s = input.trim()
    s = s.substringAfter("://", s)
    s = s.split('/', '?', '#').first()
    s = s.substringAfterLast('@').substringBefore(':')
    s = s.removePrefix("*.").removeSuffix(".")
    if (s.any { it.code >= 0x80 }) {
        // "İ" yoksa "i" ve ayrı bir nokta olur: başka bir ad.
        s = try {
            IDN.toASCII(s.replace("İ", "i").replace("I\u0307", "i"))
        } catch (_: IllegalArgumentException) {
            return null
        }
    }
    s = lowerAscii(s)
    // Bitene kadar: sonuç yeniden sadeleştirilince değişmemeli.
    while (s.startsWith("www.") && '.' in s.removePrefix("www.")) s = s.removePrefix("www.")
    return s.takeIf(::validName)
}

/** Yalnız A–Z; dilin büyük/küçük harf kuralları (I/ı) karışmaz. */
fun lowerAscii(s: String): String = buildString(s.length) {
    for (c in s) append(if (c in 'A'..'Z') c + 32 else c)
}

private fun validName(s: String): Boolean {
    val labels = s.split('.')
    return s.length <= 253 && labels.size >= 2 && labels.all { l ->
        l.length in 1..63 && l.first() != '-' && l.last() != '-' &&
            l.all { it in 'a'..'z' || it in '0'..'9' || it == '-' || it == '_' }
    } && !labels.last().all { it in '0'..'9' } // son parça sayıysa IP adresidir
}

/** Kural, sorulan adı (kendisi ya da alt adı) kapsar. */
fun covers(rule: String, name: String): Boolean =
    name == rule || name.length > rule.length && name[name.length - rule.length - 1] == '.' && name.endsWith(rule)

fun List<String>.coverAny(name: String): Boolean = any { covers(it, name) }
