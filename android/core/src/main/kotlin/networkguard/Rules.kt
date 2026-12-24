package networkguard

import java.time.Duration
import java.time.Instant
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull

// Go karşılığı: internal/rules. Alan adları ve sınırlar aynıdır; örnekler ikisini de sınar.

const val MODE_FREE = "free"
const val MODE_LIST = "list"
const val MODE_ALLOWLIST = "allowlist"
const val MODE_CLOSED = "closed"
private val MODES = setOf(MODE_FREE, MODE_LIST, MODE_ALLOWLIST, MODE_CLOSED)

const val BLOCK = "block"
const val ALLOW = "allow"
const val CLOSED = "closed"

const val REASON_DNS = "dns"

private const val MAX_SITES = 2000
private const val MAX_PASS_MINUTES = 24 * 60

/** Liste kurallara uymuyor. */
class InvalidList(message: String) : Exception(message)

/** Listede bu motorun bilmediği bir alan var; motor güncellenmeli. */
class NewerList : Exception()

data class Site(val site: String, val action: String, val name: String = "", val with: List<String> = emptyList())

data class Schedule(
    val id: String,
    val name: String,
    val days: List<Int>,
    val from: String,
    val to: String,
    val action: String,
    val sites: List<String>,
    val profile: String,
) {
    /** Günler başlangıcın günüdür; [to] küçükse ertesi gün biter, eşitse tam gündür. */
    fun on(now: ZonedDateTime): Boolean {
        val f = minuteOf(from)
        val t = minuteOf(to)
        val at = now.hour * 60 + now.minute
        val today = now.dayOfWeek.value
        val yesterday = (today + 5) % 7 + 1
        return if (f < t) at in f until t && today in days else at >= f && today in days || at < t && yesterday in days
    }
}

data class Pass(
    val id: String,
    val action: String,
    val sites: List<String>,
    val profile: String,
    val minutes: Int,
    val from: Instant?,
    val until: Instant?,
) {
    /** Saat başlangıçtan önceye alınmışsa izin biter, yasak sürer. */
    fun on(now: Instant): Boolean =
        from != null && until != null && now < until && (action == BLOCK || now >= from.minusSeconds(60))
}

data class Profile(val id: String, val name: String, val link: String, val mode: String, val sites: List<Site>)

data class Protect(val browsers: Boolean, val vpn: Boolean)

data class Decision(val block: Boolean = false, val reason: String = "", val rule: String = "")

data class RuleList(
    val seq: Long = 0,
    val mode: String = MODE_LIST,
    val sites: List<Site> = emptyList(),
    val schedules: List<Schedule> = emptyList(),
    val passes: List<Pass> = emptyList(),
    val profiles: List<Profile> = emptyList(),
    val protect: Protect? = null,
) {
    /** Hiç liste gelmediyse ve "Serbest"te sisteme dokunulmaz. */
    val engaged: Boolean get() = seq > 0 && mode != MODE_FREE

    private val vpnClosed: Boolean get() = protect?.vpn ?: false

    fun active(people: List<String>): Profile? =
        people.firstNotNullOfOrNull { id -> profiles.firstOrNull { it.link == id && id.isNotEmpty() } }

    /** Sıra: ADR-0004, ADR-0014, ADR-0017. */
    fun decide(now: ZonedDateTime, people: List<String>, asked: String): Decision {
        val name = lowerAscii(asked).removeSuffix(".")
        if (Lists.system(name)) return Decision(reason = "system")
        if (mode == MODE_FREE) return Decision()
        Lists.dns.firstOrNull { covers(it, name) }?.let { return Decision(true, REASON_DNS, it) }
        val who = active(people)
        val profile = who?.id ?: ""
        val mode = who?.mode?.ifEmpty { null } ?: mode
        if (mode == MODE_FREE) return Decision()
        pass(now.toInstant(), profile, name)?.let { return it }
        if (mode == MODE_CLOSED) return Decision(true, "closed")
        schedules.firstOrNull { it.action == CLOSED && (it.profile.isEmpty() || it.profile == profile) && it.on(now) }
            ?.let { return Decision(true, "schedule", it.id) }
        if (who != null) row(now, profile, who.sites, name)?.let { return it }
        row(now, "", sites, name)?.let { return it }
        if (vpnClosed) Lists.vpn.firstOrNull { covers(it, name) }?.let { return Decision(true, "vpn", it) }
        return if (mode == MODE_ALLOWLIST) Decision(true, "allowlist") else Decision()
    }

    private fun pass(now: Instant, profile: String, name: String): Decision? = ACTIONS.firstNotNullOfOrNull { action ->
        passes.firstOrNull {
            it.action == action && (it.profile.isEmpty() || it.profile == profile) &&
                (it.sites.isEmpty() || it.sites.coverAny(name)) && it.on(now)
        }?.let { Decision(action == BLOCK, "pass", it.id) }
    }

    /** Saati gelen kural sürekli kuralın yerine geçer; aynı türde yasak kazanır. */
    private fun row(now: ZonedDateTime, profile: String, sites: List<Site>, name: String): Decision? =
        ACTIONS.firstNotNullOfOrNull { a ->
            schedules.firstOrNull { it.action == a && it.profile == profile && it.sites.coverAny(name) && it.on(now) }
                ?.let { Decision(a == BLOCK, "schedule", it.id) }
        } ?: ACTIONS.firstNotNullOfOrNull { a ->
            sites.firstOrNull { it.action == a && (covers(it.site, name) || it.with.coverAny(name)) }
                ?.let { Decision(a == BLOCK, "site", it.site) }
        }

    /**
     * Dakikayla gelen süreli kurallara başlangıç ve bitiş yazar, süresi dolanları atar. [old]'da
     * zaten başlamış olan (yanıtı yolda kaybolmuş) yeniden başlamaz.
     */
    fun stamp(at: Instant, old: List<Pass> = emptyList()): RuleList {
        val now = at.truncatedTo(ChronoUnit.SECONDS)
        return copy(
            passes = passes.map {
                if (it.minutes == 0) return@map it
                old.firstOrNull { o ->
                    o.from != null && o == it.copy(minutes = 0, from = o.from, until = o.from.plusSeconds(it.minutes * 60L))
                } ?: it.copy(minutes = 0, from = now, until = now.plusSeconds(it.minutes * 60L))
            }.filter { now < it.until!! },
        )
    }

    fun toJson(): JsonObject = buildJsonObject {
        put("seq", JsonPrimitive(seq))
        put("mode", JsonPrimitive(mode))
        put("sites", JsonArray(sites.map(::siteJson)))
        if (schedules.isNotEmpty()) put("schedules", JsonArray(schedules.map { s ->
            buildJsonObject {
                put("id", JsonPrimitive(s.id))
                text("name", s.name)
                put("days", JsonArray(s.days.map(::JsonPrimitive)))
                put("from", JsonPrimitive(s.from))
                put("to", JsonPrimitive(s.to))
                put("action", JsonPrimitive(s.action))
                strings("sites", s.sites)
                text("profile", s.profile)
            }
        }))
        if (passes.isNotEmpty()) put("passes", JsonArray(passes.map { p ->
            buildJsonObject {
                put("id", JsonPrimitive(p.id))
                put("action", JsonPrimitive(p.action))
                strings("sites", p.sites)
                text("profile", p.profile)
                if (p.minutes > 0) put("minutes", JsonPrimitive(p.minutes))
                p.from?.let { put("from", JsonPrimitive(it.toString())) }
                p.until?.let { put("until", JsonPrimitive(it.toString())) }
            }
        }))
        if (profiles.isNotEmpty()) put("profiles", JsonArray(profiles.map { p ->
            buildJsonObject {
                put("id", JsonPrimitive(p.id))
                put("name", JsonPrimitive(p.name))
                text("link", p.link)
                text("mode", p.mode)
                if (p.sites.isNotEmpty()) put("sites", JsonArray(p.sites.map(::siteJson)))
            }
        }))
        protect?.let {
            put("protect", buildJsonObject {
                put("browsers", JsonPrimitive(it.browsers))
                put("vpn", JsonPrimitive(it.vpn))
            })
        }
    }

    companion object {
        private val ACTIONS = listOf(BLOCK, ALLOW)

        /** Çözer, adları sadeleştirir, denetler. Bilinmeyen alan sessizce atılmaz: [NewerList]. */
        fun parse(raw: JsonElement): RuleList {
            val o = Fields(raw, "seq", "mode", "sites", "schedules", "passes", "profiles", "protect")
            val list = RuleList(
                seq = o.long("seq"),
                mode = o.text("mode"),
                sites = sites(o),
                schedules = o.list("schedules").map(::schedule),
                passes = o.list("passes").map(::pass),
                profiles = o.list("profiles").map(::profile),
                protect = o.child("protect")?.let { e ->
                    Fields(e, "browsers", "vpn").let { Protect(it.bool("browsers"), it.bool("vpn")) }
                },
            )
            list.check()
            return list
        }

        private fun sites(o: Fields): List<Site> = o.list("sites").also { need(it.size <= MAX_SITES, "çok fazla site") }.map {
            val f = Fields(it, "site", "action", "name", "with")
            Site(site(f.text("site")), f.text("action"), f.text("name"), f.strings("with").map(::site))
        }.also { all ->
            need(all.map(Site::site).toSet().size == all.size, "site iki kez")
            for (s in all) {
                need(s.action == BLOCK || s.action == ALLOW, "action")
                need(short(s.name) && s.with.size <= 50, "name ya da with")
            }
        }

        private fun site(s: String): String = normalizeSite(s) ?: throw InvalidList("site")

        private fun schedule(e: JsonElement): Schedule {
            val f = Fields(e, "id", "name", "days", "from", "to", "action", "sites", "profile")
            val days = f.list("days").map { (it as? JsonPrimitive)?.takeIf { p -> !p.isString }?.longOrNull?.toInt() ?: throw InvalidList("days") }
            return Schedule(
                f.text("id"), f.text("name"), days.distinct().sorted(), f.text("from"), f.text("to"),
                f.text("action"), f.strings("sites").map(::site), f.text("profile"),
            )
        }

        private fun pass(e: JsonElement): Pass {
            val f = Fields(e, "id", "action", "sites", "profile", "minutes", "from", "until")
            return Pass(
                f.text("id"), f.text("action"), f.strings("sites").map(::site), f.text("profile"),
                f.long("minutes").let { need(it in 0..MAX_PASS_MINUTES, "süre"); it.toInt() }, f.time("from"), f.time("until"),
            )
        }

        private fun profile(e: JsonElement): Profile {
            val f = Fields(e, "id", "name", "link", "mode", "sites")
            return Profile(f.text("id"), f.text("name"), f.text("link"), f.text("mode"), sites(f))
        }

        private fun need(ok: Boolean, what: String) {
            if (!ok) throw InvalidList(what)
        }

        private fun short(s: String) = s.codePointCount(0, s.length) <= 100
        private fun validId(s: String) = s.isNotEmpty() && s.toByteArray().size <= 64

        private fun RuleList.check() {
            need(seq >= 0, "seq")
            need(mode in MODES, "mode")
            need(schedules.size <= 100 && passes.size <= 100 && profiles.size <= 20, "çok fazla kural")
            val ids = profiles.map { it.id }.toSet()
            need(ids.size == profiles.size && ids.all(::validId), "profil")
            val links = profiles.map { it.link }.filter { it.isNotEmpty() }
            need(links.toSet().size == links.size, "bir kişi iki profilde")
            for (p in profiles) {
                need(p.name.isNotEmpty() && short(p.name) && short(p.link), "profil")
                need(p.mode.isEmpty() || p.mode in MODES, "mode")
            }
            fun known(p: String) = p.isEmpty() || p in ids
            need(schedules.map { it.id }.toSet().size == schedules.size, "saat kuralı")
            for (s in schedules) {
                need(validId(s.id) && short(s.name) && known(s.profile), "saat kuralı")
                need(minuteOf(s.from) >= 0 && minuteOf(s.to) >= 0, "saat")
                need(s.days.isNotEmpty() && s.days.all { it in 1..7 }, "days")
                need(s.action == CLOSED || s.action == BLOCK || s.action == ALLOW, "action")
                need((s.action == CLOSED) == s.sites.isEmpty() && s.sites.size <= MAX_SITES, "sites")
            }
            need(passes.map { it.id }.toSet().size == passes.size, "süreli kural")
            for (p in passes) {
                need(validId(p.id) && known(p.profile) && (p.action == BLOCK || p.action == ALLOW), "süreli kural")
                need(p.sites.size <= MAX_SITES, "sites")
                need((p.from == null) == (p.until == null) && (p.minutes > 0) == (p.from == null), "süre")
                if (p.from != null && p.until != null) {
                    need(p.until > p.from && Duration.between(p.from, p.until).toMinutes() <= MAX_PASS_MINUTES, "süre")
                }
            }
        }
    }
}

private fun siteJson(s: Site) = buildJsonObject {
    put("site", JsonPrimitive(s.site))
    put("action", JsonPrimitive(s.action))
    text("name", s.name)
    strings("with", s.with)
}

private fun kotlinx.serialization.json.JsonObjectBuilder.text(key: String, v: String) {
    if (v.isNotEmpty()) put(key, JsonPrimitive(v))
}

private fun kotlinx.serialization.json.JsonObjectBuilder.strings(key: String, v: List<String>) {
    if (v.isNotEmpty()) put(key, JsonArray(v.map(::JsonPrimitive)))
}

/** "HH:MM"'nin günün kaçıncı dakikası olduğu; geçersizse -1. */
private fun minuteOf(s: String): Int {
    if (s.length != 5 || s[2] != ':' || s.withIndex().any { (i, c) -> i != 2 && c !in '0'..'9' }) return -1
    val h = s.take(2).toInt()
    val m = s.drop(3).toInt()
    return if (h > 23 || m > 59) -1 else h * 60 + m
}

/** Nesnenin alanları: bilinmeyen alan [NewerList], yanlış tür [InvalidList]. */
private class Fields(raw: JsonElement, vararg known: String) {
    private val o = raw as? JsonObject ?: throw InvalidList("çözülemedi")

    init {
        if (o.keys.any { it !in known }) throw NewerList()
    }

    fun child(k: String): JsonElement? = o[k]?.takeIf { it !is JsonNull }
    private fun value(k: String): JsonPrimitive? = child(k)?.let { it as? JsonPrimitive ?: throw InvalidList(k) }
    fun text(k: String): String = value(k)?.let { if (it.isString) it.content else throw InvalidList(k) } ?: ""
    fun long(k: String): Long = value(k)?.let { (if (it.isString) null else it.longOrNull) ?: throw InvalidList(k) } ?: 0
    fun bool(k: String): Boolean = value(k)?.let { (if (it.isString) null else it.booleanOrNull) ?: throw InvalidList(k) } ?: false
    fun list(k: String): List<JsonElement> = child(k)?.let { it as? JsonArray ?: throw InvalidList(k) } ?: emptyList()
    fun strings(k: String): List<String> =
        list(k).map { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content ?: throw InvalidList(k) }

    fun time(k: String): Instant? = value(k)?.let {
        try {
            java.time.OffsetDateTime.parse(it.content).toInstant()
        } catch (_: java.time.DateTimeException) {
            throw InvalidList(k)
        }
    }
}

/** Ortak listeler (contract/data). */
object Lists {
    private fun read(file: String): JsonObject =
        Json.parseToJsonElement(Lists::class.java.getResourceAsStream("/$file")!!.reader().readText()).jsonObject

    private fun JsonObject.names(key: String) = getValue(key).jsonArray.map { it.jsonPrimitive.content }
    private val protect = read("protect.json")
    private val essential = read("essential.json").names("names")
    private val local = listOf("local", "localhost", "lan", "home.arpa", "internal", "in-addr.arpa", "ip6.arpa")

    val dns = protect.names("dns")
    val vpn = protect.names("vpn")

    /** Bilinen şifreli DNS sunucularının adresleri. */
    val secureDns = protect.names("addresses")

    /** Hiçbir kipte kapanmayan ad: yerel ağ, saat ve bağlantı denetimi. */
    fun system(name: String): Boolean = '.' !in name || local.coverAny(name) || essential.coverAny(name)
}
