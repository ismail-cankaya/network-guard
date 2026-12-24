package networkguard

import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull

const val CONTRACT = 1
const val MIN_CONTRACT = 1

/** Kendi uygulamasının yönetici listesindeki kimliği; köprüden gelen istek bunu taşıyamaz (ADR-0023). */
const val APP_ID = "app"

/** Kuralların şu an gerçekten uygulanıp uygulanmadığı. */
data class Health(val active: Boolean = false, val problem: String = "")

private class Refused(val code: String, message: String, val seq: Long? = null) : Exception(message)

private data class Manager(val id: String, val name: String, val role: String, val since: String)
private data class Device(val id: String, val name: String)
private data class Person(val id: String, val name: String, val kid: Boolean)
private data class Entry(val site: String, val reason: String, val count: Int, val at: Instant)
private class From(val id: String, val local: Boolean, val proof: Boolean, val bridge: Boolean, val app: Boolean)

/** Motorun Android'e bağlı olmayan durumu. Go karşılığı: internal/core. */
class Engine(
    private val dir: File,
    private val version: String,
    private val platform: String,
    private val features: List<String>,
    private val now: () -> Instant = Instant::now,
    private val zone: () -> ZoneId = ZoneId::systemDefault,
    private val warn: (String) -> Unit = {},
) {
    private val lock = Any()
    private var list = RuleList()
    private var managers = listOf<Manager>()
    private var paired = listOf<Device>()
    private var people = listOf<Person>()
    private var current = listOf<String>()
    private var log = listOf<Entry>()
    private var logDirty = false
    private var health = Health()
    private var alerted = false
    private var lost = false
    private var pinned = "" // saat kurallarının dilimi (ADR-0014)
    private var told = "" // yöneticiye bildirilen yeni dilim
    private var zoneMoved = false

    /** Olay satırları (`netguard.changed`, `netguard.alert`). */
    @Volatile
    var onEvent: (String) -> Unit = {}

    /** Yeni liste kaydedildi. */
    @Volatile
    var onRules: () -> Unit = {}

    init {
        load("rules.json")?.let {
            try {
                list = RuleList.parse(it)
            } catch (_: InvalidList) {
                set("rules.json").renameTo(set("rules.json.bad"))
                lost = true
            } // yeni sürümün listesi (NewerList): eski motor onu bozmasın, açılmasın
        }
        if (set("rules.json.bad").exists() && !set("rules.json").exists()) lost = true
        managers = items("managers.json").map { Manager(it.str("id"), it.str("name"), it.str("role"), it.str("since")) }
        log = items("blocked.json").mapNotNull { e ->
            runCatching { Entry(e.str("site"), e.str("reason"), e.int("count"), Instant.parse(e.str("at"))) }.getOrNull()
        }
        (load("people.json") as? JsonObject)?.let { p ->
            runCatching {
                people = persons(p["people"])
                current = strings(p["current"])
            }
        }
        (load("zone.json") as? JsonObject)?.let {
            pinned = it.str("zone")
            told = it.str("told")
        }
        syncZone(false)
    }

    private fun set(name: String) = File(dir, name)

    private fun load(name: String): JsonElement? {
        val f = set(name)
        if (!f.exists()) return null
        return try {
            Json.parseToJsonElement(f.readText())
        } catch (_: SerializationException) {
            warn("$name bozuktu")
            f.renameTo(set("$name.bad"))
            null
        }
    }

    private fun items(name: String) = (load(name) as? JsonArray).orEmpty().filterIsInstance<JsonObject>()

    /** Yazma yarıda kalırsa eski dosya durur. */
    private fun write(name: String, v: JsonElement) {
        val tmp = set("$name.tmp")
        tmp.outputStream().use {
            it.write(v.toString().toByteArray())
            it.fd.sync()
        }
        Files.move(tmp.toPath(), set(name).toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
    }

    val engaged: Boolean get() = synchronized(lock) { list.engaged }

    private fun decide(name: String): Decision {
        val z = runCatching { ZoneId.of(pinned) }.getOrElse { zone() }
        return list.decide(now().atZone(z), current, name)
    }

    /**
     * Saat kuralı varken cihazın dilimi değişirse kurallar eski dilimde kalır.
     * [adopt] ya da korunacak saat kuralı yoksa yeni dilim alınır.
     */
    private fun syncZone(adopt: Boolean): String {
        val cur = zone().id
        val next = if (adopt || pinned.isEmpty() || list.schedules.isEmpty()) cur else pinned
        zoneMoved = next != cur
        setZone(next, if (zoneMoved) told else "")
        return cur
    }

    private fun setZone(zone: String, said: String) {
        if (zone == pinned && said == told) return
        pinned = zone
        told = said
        try {
            write("zone.json", obj("zone" to JsonPrimitive(zone), "told" to JsonPrimitive(said)))
        } catch (e: IOException) {
            warn("saat dilimi yazılamadı: $e")
        }
    }

    /** Dilim değiştiyse yöneticiye bir kez bildirir. */
    private fun checkZone() {
        val changed: Boolean
        val alert: Boolean
        synchronized(lock) {
            val was = zoneMoved
            val cur = syncZone(false)
            changed = zoneMoved != was
            alert = zoneMoved && told != cur
            if (alert) setZone(pinned, cur)
        }
        if (alert) emit("netguard.alert", obj("what" to JsonPrimitive("timezone")))
        if (changed) changed()
    }

    /** Sorulan ad kapalı mı; kapalıysa kaydeder. Tarayıcıların şifreli DNS denemesi kayda girmez. */
    fun blocked(name: String): Boolean = synchronized(lock) {
        val d = decide(name)
        if (d.block && d.reason != REASON_DNS) {
            val count = log.firstOrNull { it.site == name }?.count ?: 0
            log = evict(log.filter { it.site != name } + Entry(name, d.reason, count + 1, seconds()))
            logDirty = true
        }
        d.block
    }

    private fun seconds() = now().truncatedTo(ChronoUnit.SECONDS)

    /** Süresi dolan kayıtları siler, kaydı dosyaya yazar, dilime bakar; dakikada bir çağrılır. */
    fun tick() {
        synchronized(lock) { if (prune() || logDirty) saveLog() }
        checkZone()
    }

    private fun prune(): Boolean {
        val n = log.size
        val at = now()
        log = log.filter { Duration.between(it.at, at) < LOG_KEEP && Duration.between(it.at, at) >= LOG_KEEP.negated() }
        return log.size != n
    }

    private fun saveLog() {
        try {
            write("blocked.json", JsonArray(log.map(::entryJson)))
            logDirty = false
        } catch (e: IOException) {
            warn("kapatılan siteler yazılamadı: $e")
        }
    }

    fun setHealth(h: Health) {
        val changed: Boolean
        val alert: Boolean
        synchronized(lock) {
            changed = h != health
            health = h
            // Kural yokken eksik izin yalnız durumda görünür.
            alert = list.engaged && !h.active && h.problem.isNotEmpty() && !alerted
            alerted = !h.active && (alert || alerted)
        }
        // Başka bir VPN'in açılması ayrı söylenir; ötekiler "uygulanamıyor".
        if (alert) emit("netguard.alert", obj("what" to JsonPrimitive(if (h.problem == "vpn") "vpn" else "inactive")))
        if (changed) changed()
    }

    private fun emit(event: String, data: JsonObject) =
        onEvent(obj("v" to JsonPrimitive(CONTRACT), "event" to JsonPrimitive(event), "data" to data).toString())

    private fun changed() = emit("netguard.changed", JsonObject(emptyMap()))

    /** Köprünün tek satırlık istek zarfını yanıtlar. */
    fun handle(line: String): String = answer(line, false)

    /** [app]: istek süreç içinden, [Gate]'ten geldi. */
    internal fun answer(line: String, app: Boolean): String {
        val m = try {
            Json.parseToJsonElement(line) as? JsonObject
        } catch (_: SerializationException) {
            null
        }
        val id = (m?.get("id") as? JsonPrimitive)?.longOrNull ?: 0
        fun reply(key: String, v: JsonElement) =
            obj("v" to JsonPrimitive(CONTRACT), "id" to JsonPrimitive(id), key to v).toString()
        return try {
            if (m == null || m.str("method").isEmpty()) throw Refused("invalid", "mesaj çözülemedi")
            reply("result", dispatch(m, app))
        } catch (e: Refused) {
            reply("error", buildJsonObject {
                put("code", JsonPrimitive(e.code))
                put("message", JsonPrimitive(e.message))
                e.seq?.let { put("data", obj("seq" to JsonPrimitive(it))) }
            })
        } catch (e: IOException) {
            warn("istek yapılamadı: $e")
            reply("error", obj("code" to JsonPrimitive("internal"), "message" to JsonPrimitive("istek yapılamadı")))
        }
    }

    private fun dispatch(m: JsonObject, app: Boolean): JsonElement {
        val method = m.str("method")
        if (method == "netguard.hello") {
            return obj(
                "contract" to JsonPrimitive(CONTRACT), "minContract" to JsonPrimitive(MIN_CONTRACT),
                "engine" to JsonPrimitive(version), "platform" to JsonPrimitive(platform), "features" to texts(features),
            )
        }
        if (m.int("v") !in MIN_CONTRACT..CONTRACT) throw Refused("update_required", "sözleşme sürümü uyuşmuyor")
        val f = m["from"] as? JsonObject ?: JsonObject(emptyMap())
        val from = From(f.str("id"), f.flag("local"), f.flag("proof"), f.flag("bridge"), app)
        if (from.id == APP_ID && !app) {
            throw Refused("forbidden", "bu kimlik Güvenlik ağının kendi uygulamasınındır")
        }
        val p = m["params"] as? JsonObject ?: JsonObject(emptyMap())
        return when (method) {
            "netguard.devices" -> devices(from, p)
            "netguard.person" -> person(from, p)
            "netguard.status" -> status(from)
            "netguard.rules.get" -> { manager(from); rules() }
            "netguard.rules.put" -> { manager(from); put(p) }
            "netguard.check" -> { manager(from); check(p) }
            "netguard.log.get" -> { manager(from); entries() }
            "netguard.log.clear" -> {
                manager(from)
                synchronized(lock) { log = emptyList(); saveLog() }
                JsonObject(emptyMap())
            }
            "netguard.managers.get", "netguard.managers.set", "netguard.managers.remove" -> manage(from, method, p)
            else -> throw Refused("unknown_method", "bilinmeyen metot")
        }
    }

    private fun roleOf(id: String): String =
        synchronized(lock) { managers.firstOrNull { it.id == id && id.isNotEmpty() }?.role ?: "" }

    private fun manager(from: From) {
        if (from.local || from.bridge || roleOf(from.id).isEmpty()) throw Refused("forbidden", "bu cihaz yönetici değil")
        if (!from.proof) throw Refused("proof_required", "parola ya da parmak izi gerekli")
    }

    private fun healthJson() = buildJsonObject {
        put("active", JsonPrimitive(health.active))
        if (health.problem.isNotEmpty()) put("problem", JsonPrimitive(health.problem))
    }

    /** Yönetici olmayan eşli cihaz kuralların içeriğini de sırasını da görmez. */
    private fun status(from: From) = synchronized(lock) {
        val role = if (from.local) "" else roleOf(from.id)
        buildJsonObject {
            put("engine", JsonPrimitive(version))
            put("platform", JsonPrimitive(platform))
            put("features", texts(features))
            put("hasManager", JsonPrimitive(managers.isNotEmpty()))
            put("health", healthJson())
            if (role.isNotEmpty()) {
                put("role", JsonPrimitive(role))
                put("seq", JsonPrimitive(list.seq))
                put("applied", JsonPrimitive(health.active))
                if (lost) put("rulesLost", JsonPrimitive(true))
                if (zoneMoved) put("zoneChanged", JsonPrimitive(true))
            }
        }
    }

    private fun rules() = synchronized(lock) {
        buildJsonObject {
            put("list", list.toJson())
            put("applied", JsonPrimitive(health.active))
            put("health", healthJson())
            put("people", JsonArray(people.map(::personJson)))
            list.active(current)?.let { put("profile", JsonPrimitive(it.id)) }
        }
    }

    private fun put(p: JsonObject): JsonElement {
        val sent = try {
            RuleList.parse(p["list"] ?: throw Refused("invalid", "list gerekli"))
        } catch (_: NewerList) {
            throw Refused("update_required", "bu liste motorun yeni sürümünü istiyor")
        } catch (e: InvalidList) {
            throw Refused("invalid", "geçersiz liste: ${e.message}")
        }
        synchronized(lock) {
            val next = sent.stamp(now(), list.passes)
            if (next.seq <= list.seq) throw Refused("stale", "daha yeni bir liste uygulanıyor", list.seq)
            write("rules.json", next.toJson())
            if (!list.engaged && next.engaged) health = Health() // daha uygulanmadı
            val newHours = next.schedules != list.schedules
            list = next
            lost = false
            syncZone(newHours) // saati değiştiren yönetici cihazın şimdiki dilimini de kabul eder
            set("rules.json.bad").delete()
        }
        onRules()
        changed()
        return rules()
    }

    private fun check(p: JsonObject): JsonElement {
        val name = normalizeSite(p.str("site")) ?: throw Refused("invalid", "site adresi geçersiz")
        val d = synchronized(lock) { decide(name) }
        return obj(
            "site" to JsonPrimitive(name), "block" to JsonPrimitive(d.block),
            "reason" to JsonPrimitive(d.reason), "rule" to JsonPrimitive(d.rule),
        )
    }

    private fun entries() = synchronized(lock) {
        prune()
        obj("entries" to JsonArray(log.reversed().map(::entryJson)), "keepHours" to JsonPrimitive(LOG_KEEP.toHours()))
    }

    private fun manage(from: From, method: String, p: JsonObject): JsonElement {
        val claim = from.app && method == "netguard.managers.set" && synchronized(lock) { managers.isEmpty() }
        if (!from.local && !claim) manager(from) else if (!from.proof) throw Refused("proof_required", "parola gerekli")
        val get = method == "netguard.managers.get"
        val id = p.str("id")
        val name = p.str("name")
        if (!get && !valid(id, name)) throw Refused("invalid", "id ve name gerekli")
        val role = p.str("role").ifEmpty { MANAGER }
        if (role != MANAGER && role != BACKUP) throw Refused("invalid", "role")
        // Kendi uygulaması yönetirken görevi yalnız o bırakır: köprünün parolasını bilmek yetmez (ADR-0023).
        if (from.local && !get && roleOf(APP_ID) == MANAGER) {
            throw Refused("forbidden", "kuralları Güvenlik ağı uygulaması yönetiyor; önce oradan bırakılmalı")
        }
        if (id == APP_ID && !from.app) throw Refused("forbidden", "kendi uygulaması buradan seçilemez")
        // Yedek yalnız kendisi için karar verir: görevi devralır ya da yedeklikten çıkar.
        if (!from.local && !get && roleOf(from.id) == BACKUP && id != from.id) {
            throw Refused("forbidden", "yedek yönetici başkasını seçemez")
        }
        synchronized(lock) {
            when (method) {
                "netguard.managers.set" -> if (managers.none { it.id == id && it.role == role }) {
                    if (role == BACKUP && managers.none { it.role == MANAGER && it.id != id }) {
                        throw Refused("invalid", "yedekten önce yönetici gerekir")
                    }
                    // Her görevde tek cihaz vardır; eskisi listeden çıkar.
                    saveManagers(
                        (managers.filter { it.id != id && it.role != role } + Manager(id, name, role, seconds().toString()))
                            .sortedByDescending { it.role },
                    )
                }
                "netguard.managers.remove" -> saveManagers(managers.filter { it.id != id })
            }
        }
        if (!get) changed()
        return synchronized(lock) {
            obj(
                "managers" to JsonArray(managers.map(::managerJson)),
                "paired" to JsonArray(paired.map { obj("id" to JsonPrimitive(it.id), "name" to JsonPrimitive(it.name)) }),
            )
        }
    }

    private fun saveManagers(next: List<Manager>): Boolean {
        if (next == managers) return false
        write("managers.json", JsonArray(next.map(::managerJson)))
        managers = next
        return true
    }

    /** Eşleşmesi kaldırılan yönetici listeden çıkar (ADR-0006). */
    private fun devices(from: From, p: JsonObject): JsonElement {
        if (!from.bridge) throw Refused("forbidden", "yalnız köprü")
        val list = (p["paired"] as? JsonArray)?.filterIsInstance<JsonObject>()?.map { Device(it.str("id"), it.str("name")) }
            ?.filter { it.id != APP_ID }
            ?: throw Refused("invalid", "paired gerekli")
        val changed: Boolean
        val ids: List<String>
        synchronized(lock) {
            paired = list
            changed = saveManagers(managers.mapNotNull { m ->
                if (m.id == APP_ID) return@mapNotNull m
                val d = list.firstOrNull { it.id == m.id } ?: return@mapNotNull null
                if (d.name.isNotEmpty() && valid(d.id, d.name)) m.copy(name = d.name) else m
            })
            ids = managers.map { it.id }
        }
        if (changed) changed()
        return obj("managers" to texts(ids))
    }

    private fun person(from: From, p: JsonObject): JsonElement {
        if (!from.bridge) throw Refused("forbidden", "yalnız köprü")
        if (p["people"] !is JsonArray || p["current"] !is JsonArray) throw Refused("invalid", "people ve current gerekli")
        val all = persons(p["people"])
        val now = strings(p["current"])
        if (all.size > 200) throw Refused("invalid", "people ve current gerekli")
        val changed = synchronized(lock) {
            (all != people || now != current).also {
                if (it) {
                    write("people.json", obj("people" to JsonArray(all.map(::personJson)), "current" to texts(now)))
                    people = all
                    current = now
                }
            }
        }
        if (changed) changed()
        return JsonObject(emptyMap())
    }

    private fun persons(e: JsonElement?) =
        (e as? JsonArray).orEmpty().filterIsInstance<JsonObject>().map { Person(it.str("id"), it.str("name"), it.flag("kid")) }

    private companion object {
        const val MANAGER = "manager"
        const val BACKUP = "backup"
        const val LOG_MAX = 500
        val LOG_KEEP: Duration = Duration.ofHours(24)

        /** Altında ayrı sitelerin durduğu ikinci parçalar (ornek.com.tr). */
        val WIDE = setOf("com", "co", "org", "net", "edu", "gov", "gen", "web", "bel", "k12", "ac")

        /** Adın ait olduğu site: son iki parça, "com.tr" gibi uzantılarda üç. */
        fun group(name: String): String {
            val p = name.split('.')
            return p.takeLast(if (p.size > 2 && p.last().length == 2 && p[p.size - 2] in WIDE) 3 else 2).joinToString(".")
        }

        /** Yer kalmayınca en çok adı olan sitenin en eski kaydı atılır: alt adlar öteki siteleri silmesin. */
        fun evict(log: List<Entry>): List<Entry> {
            if (log.size <= LOG_MAX) return log
            val sizes = log.groupingBy { group(it.site) }.eachCount()
            val most = sizes.values.max()
            return log - log.first { sizes[group(it.site)] == most }
        }

        fun valid(id: String, name: String) =
            id.isNotEmpty() && id.toByteArray().size <= 64 && name.toByteArray().size <= 200

        fun obj(vararg p: Pair<String, JsonElement>) = JsonObject(mapOf(*p))
        fun texts(v: List<String>) = JsonArray(v.map(::JsonPrimitive))
        fun strings(e: JsonElement?) =
            (e as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content }

        fun managerJson(m: Manager) = obj(
            "id" to JsonPrimitive(m.id), "name" to JsonPrimitive(m.name),
            "role" to JsonPrimitive(m.role), "since" to JsonPrimitive(m.since),
        )

        fun personJson(p: Person) = buildJsonObject {
            put("id", JsonPrimitive(p.id))
            put("name", JsonPrimitive(p.name))
            if (p.kid) put("kid", JsonPrimitive(true))
        }

        fun entryJson(e: Entry) = obj(
            "site" to JsonPrimitive(e.site), "reason" to JsonPrimitive(e.reason),
            "count" to JsonPrimitive(e.count), "at" to JsonPrimitive(e.at.toString()),
        )

        fun JsonObject.str(k: String) =
            (get(k) as? JsonPrimitive)?.takeIf { it !is JsonNull && it.isString }?.contentOrNull ?: ""
        fun JsonObject.int(k: String) = (get(k) as? JsonPrimitive)?.intOrNull ?: 0
        fun JsonObject.flag(k: String) = (get(k) as? JsonPrimitive)?.booleanOrNull ?: false
    }
}
