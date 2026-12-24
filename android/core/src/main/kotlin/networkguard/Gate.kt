package networkguard

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import java.security.SecureRandom
import java.time.Duration
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.Base64
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull

/**
 * Güvenlik ağının kendi uygulamasının motora açılan kapısı (ADR-0023): parolayı doğrular, denemeleri
 * sayar, kural değişikliklerini günlüğe yazar. Go karşılığı: internal/gate. Kayıt bozuksa kurulamaz:
 * parola sorulmadan yenisi konamasın.
 */
class Gate(
    private val engine: Engine,
    private val dir: File,
    /** Yönetici listesinde görünen ad. */
    private val name: String,
    private val now: () -> Instant = Instant::now,
    private val iterations: Int = 210_000,
) {
    private class Failure(val code: String, message: String, val data: JsonObject? = null) : Exception(message)

    private class Data(
        val salt: ByteArray = ByteArray(0), val hash: ByteArray = ByteArray(0),
        val iterations: Int = 0, val fails: Int = 0, val until: Long = 0,
    ) {
        fun tries(fails: Int, until: Long) = Data(salt, hash, iterations, fails, until)
    }

    private val file = File(dir, "app.json")
    private val log = File(dir, "app-audit.jsonl")
    private var d = if (file.exists()) read(file.readText()) else Data()
    private var open = false
    private var used = Instant.EPOCH

    /** Tek satırlık istek zarfını yanıtlar; istekteki `from` kullanılmaz. */
    @Synchronized
    fun handle(line: String): String {
        val m = try {
            Json.parseToJsonElement(line) as? JsonObject
        } catch (_: SerializationException) {
            null
        }
        val id = (m?.get("id") as? JsonPrimitive)?.longOrNull ?: 0
        fun reply(key: String, v: JsonElement) =
            JsonObject(mapOf("v" to JsonPrimitive(CONTRACT), "id" to JsonPrimitive(id), key to v)).toString()
        return try {
            if (m == null) throw Failure("invalid", "mesaj çözülemedi")
            reply("result", dispatch(m))
        } catch (e: Failure) {
            reply("error", buildJsonObject {
                put("code", JsonPrimitive(e.code))
                put("message", JsonPrimitive(e.message))
                e.data?.let { put("data", it) }
            })
        } catch (_: IOException) {
            reply("error", buildJsonObject {
                put("code", JsonPrimitive("internal"))
                put("message", JsonPrimitive("istek yapılamadı"))
            })
        }
    }

    /** Ekran kapandı. */
    @Synchronized
    fun lock() {
        open = false
    }

    private fun proof(extend: Boolean): Boolean {
        val at = now()
        val past = Duration.between(used, at)
        if (past.isNegative || past >= IDLE) open = false
        if (open && extend) used = at
        return open
    }

    private fun dispatch(m: JsonObject): JsonElement {
        val method = m.str("method")
        val v = (m["v"] as? JsonPrimitive)?.intOrNull ?: 0
        if (method == "netguard.hello") return ask(v, method, null, false)
        if (v !in MIN_CONTRACT..CONTRACT) throw Failure("update_required", "sözleşme sürümü uyuşmuyor")
        val p = m["params"] as? JsonObject ?: JsonObject(emptyMap())
        when (method) {
            "netguard.status" -> return status()
            "netguard.lock" -> {
                lock()
                return JsonObject(emptyMap())
            }
        }
        // Kuralları başka bir cihaz yönetiyorsa bu parola bir şey açmaz. Yoksa telefonu kullanan
        // çocuk buradan yeni bir parola koyup kuralları devralabilirdi.
        if (elsewhere(engineStatus())) throw Failure("forbidden", "kuralları başka bir cihaz yönetiyor")
        when (method) {
            "netguard.unlock" -> {
                try {
                    check(p.str("password"))
                } catch (e: Failure) {
                    if (e.code == "bad_password") record(method, "denied")
                    throw e
                }
                record(method, "allowed")
                return unlocked()
            }
            "netguard.password" -> { // ilki kanıtsız konur
                if (d.hash.isNotEmpty() && !proof(true)) throw Failure("proof_required", "parola gerekli")
                val next = p.str("password")
                if (next.codePointCount(0, next.length) !in 4..MAX_PASSWORD) throw Failure("invalid", "parola 4-128 karakter olmalı")
                record(method, "allowed")
                val salt = ByteArray(16).also(SecureRandom()::nextBytes)
                save(Data(salt, derive(next, salt, iterations), iterations))
                return unlocked()
            }
        }
        if (!proof(true)) throw Failure("proof_required", "parola gerekli")
        var params = p
        val detail = when (method) {
            "netguard.audit" -> return audit()
            "netguard.rules.put" -> listDetail(p["list"] as? JsonObject)
            "netguard.managers.set", "netguard.managers.remove" -> {
                val who = deviceName(p.str("id"), method == "netguard.managers.set")
                params = JsonObject(p + ("name" to JsonPrimitive(who)))
                who + p.str("role").let { if (it.isEmpty()) "" else " ($it)" }
            }
            "netguard.log.clear" -> ""
            "netguard.rules.get", "netguard.check", "netguard.log.get", "netguard.managers.get" -> null
            else -> throw Failure("unknown_method", "bilinmeyen metot")
        }
        if (detail != null) record(method, "allowed", detail) // günlüksüz işlem yapılmaz
        return try {
            ask(v, method, params, true)
        } catch (e: Failure) {
            if (detail != null) record(method, "failed", detail)
            throw e
        }
    }

    /** İsteği motora uygulamanın kimliğiyle iletir. */
    private fun ask(v: Int, method: String, params: JsonObject?, proof: Boolean): JsonObject {
        val line = buildJsonObject {
            put("v", JsonPrimitive(v))
            put("method", JsonPrimitive(method))
            put("from", buildJsonObject {
                put("id", JsonPrimitive(APP_ID))
                put("name", JsonPrimitive(name))
                put("proof", JsonPrimitive(proof))
            })
            params?.let { put("params", it) }
        }
        val r = Json.parseToJsonElement(engine.answer(line.toString(), true)).jsonObject
        (r["error"] as? JsonObject)?.let { throw Failure(it.str("code"), it.str("message"), it["data"] as? JsonObject) }
        return r["result"] as? JsonObject ?: JsonObject(emptyMap())
    }

    private fun engineStatus() = ask(CONTRACT, "netguard.status", null, false)

    private fun managed(s: JsonObject) = (s["hasManager"] as? JsonPrimitive)?.booleanOrNull == true
    private fun elsewhere(s: JsonObject) = managed(s) && s.str("role") != "manager"

    /** Kilidi açar; yönetici yoksa görevi üstlenir. */
    private fun unlocked(): JsonObject {
        if (!managed(engineStatus())) {
            val me = JsonObject(mapOf("id" to JsonPrimitive(APP_ID), "name" to JsonPrimitive(name)))
            ask(CONTRACT, "netguard.managers.set", me, true)
        }
        open = true
        used = now()
        return status()
    }

    /** Köprünün `netguard.status` yanıtıyla aynı biçimde; ekran ikisini ayırmaz. */
    private fun status(): JsonObject {
        val s = engineStatus()
        val other = elsewhere(s)
        return buildJsonObject {
            put("state", JsonPrimitive("ready"))
            put("unlocked", JsonPrimitive(proof(false) && s.str("role") == "manager"))
            put("status", s)
            put("auth", buildJsonObject {
                put("parentPassword", JsonPrimitive(d.hash.isNotEmpty()))
                put("key", JsonPrimitive(false))
                put("setPassword", JsonPrimitive(true))
                put("audit", JsonPrimitive(!other))
            })
        }
    }

    /** Ad köprünün bildirdiği eşli cihazlardan alınır; görev yalnız onlardan birine verilir. */
    private fun deviceName(id: String, paired: Boolean): String {
        val l = ask(CONTRACT, "netguard.managers.get", null, true)
        return (l[if (paired) "paired" else "managers"] as? JsonArray).orEmpty().filterIsInstance<JsonObject>()
            .firstOrNull { it.str("id") == id }?.str("name") ?: throw Failure("invalid", "cihaz listede yok")
    }

    /** Beş yanlıştan sonra beş dakika beklenir. Deneme doğrulamadan önce sayılır. */
    private fun check(p: String) {
        if (d.hash.isEmpty()) throw Failure("no_password", "parola belirlenmemiş")
        if (p.codePointCount(0, p.length) > MAX_PASSWORD) throw Failure("invalid", "parola çok uzun")
        val at = now().toEpochMilli()
        var fails = d.fails
        if (d.until > 0) {
            // Saat geri alınsa da bekleme uzamaz.
            val wait = minOf(d.until - at, LOCKOUT.toMillis())
            if (wait > 0) {
                throw Failure("locked_out", "çok fazla yanlış deneme", JsonObject(mapOf("retryAfter" to JsonPrimitive((wait + 999) / 1000))))
            }
            fails = 0
        }
        fails++
        save(d.tries(fails, if (fails >= ATTEMPTS) at + LOCKOUT.toMillis() else 0))
        if (!MessageDigest.isEqual(derive(p, d.salt, d.iterations), d.hash)) {
            throw Failure("bad_password", "parola yanlış", JsonObject(mapOf("remainingAttempts" to JsonPrimitive(ATTEMPTS - fails))))
        }
        save(d.tries(0, 0))
    }

    private fun save(next: Data) {
        replace(file, buildJsonObject {
            put("salt", JsonPrimitive(Base64.getEncoder().encodeToString(next.salt)))
            put("hash", JsonPrimitive(Base64.getEncoder().encodeToString(next.hash)))
            put("iterations", JsonPrimitive(next.iterations))
            put("fails", JsonPrimitive(next.fails))
            put("until", JsonPrimitive(next.until))
        }.toString())
        d = next
    }

    private fun read(text: String): Data {
        val m = Json.parseToJsonElement(text).jsonObject
        val dec = Base64.getDecoder()
        return Data(
            dec.decode(m.str("salt")), dec.decode(m.str("hash")), (m["iterations"] as? JsonPrimitive)?.intOrNull ?: 0,
            (m["fails"] as? JsonPrimitive)?.intOrNull ?: 0, (m["until"] as? JsonPrimitive)?.longOrNull ?: 0,
        )
    }

    /** Yazma yarıda kalırsa eski dosya durur. */
    private fun replace(f: File, text: String) {
        val tmp = File(f.path + ".tmp")
        FileOutputStream(tmp).use {
            it.write(text.toByteArray())
            it.fd.sync()
        }
        Files.move(tmp.toPath(), f.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
    }

    /** Günlüğe bir satır ekler; site adı ve parola yazılmaz. */
    private fun record(action: String, result: String, detail: String = "") {
        val line = JsonObject(mapOf(
            "at" to JsonPrimitive(now().truncatedTo(ChronoUnit.SECONDS).toString()), "name" to JsonPrimitive(name),
            "action" to JsonPrimitive(action), "result" to JsonPrimitive(result), "detail" to JsonPrimitive(detail.take(200)),
        ))
        log.appendText("$line\n")
        if (log.length() > MAX_AUDIT) replace(log, log.readLines().takeLast(KEEP_AUDIT).joinToString("") { it + "\n" })
    }

    /** En yenisi başta. */
    private fun audit(): JsonObject {
        val lines = if (log.exists()) log.readLines().asReversed() else emptyList()
        return JsonObject(mapOf("entries" to JsonArray(
            lines.asSequence().mapNotNull { runCatching { Json.parseToJsonElement(it).jsonObject }.getOrNull() }.take(SEND_AUDIT).toList(),
        )))
    }

    private companion object {
        const val ATTEMPTS = 5
        const val MAX_PASSWORD = 128
        const val MAX_AUDIT = 256 * 1024L
        const val KEEP_AUDIT = 500
        const val SEND_AUDIT = 200
        val LOCKOUT: Duration = Duration.ofMinutes(5)
        val IDLE: Duration = Duration.ofMinutes(10)

        fun JsonObject.str(k: String) = (get(k) as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull ?: ""

        fun listDetail(l: JsonObject?): String {
            val mode = when (l?.str("mode")) {
                "free" -> "serbest"
                "list" -> "yasaklılar kapalı"
                "allowlist" -> "yalnız izinliler"
                "closed" -> "siteler kapalı"
                else -> "bilinmeyen kip"
            }
            val seq = (l?.get("seq") as? JsonPrimitive)?.longOrNull ?: 0
            return "$seq. liste, $mode, ${(l?.get("sites") as? JsonArray).orEmpty().size} site"
        }

        fun derive(p: String, salt: ByteArray, n: Int): ByteArray {
            val spec = PBEKeySpec(p.toCharArray(), salt, n, 256)
            return try {
                SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
            } finally {
                spec.clearPassword()
            }
        }
    }
}
