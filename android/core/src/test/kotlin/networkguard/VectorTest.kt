package networkguard

import java.io.File
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneOffset
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.jupiter.api.Assertions.assertArrayEquals
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir

/** Go motoruyla aynı örnekler. */
class VectorTest {
    private fun cases(file: String, key: String = "cases") =
        Json.parseToJsonElement(File(System.getProperty("netguard.vectors"), file).readText())
            .jsonObject.getValue(key).jsonArray.map { it.jsonObject }.also { assertTrue(it.isNotEmpty()) }

    private fun JsonObject.str(k: String) = get(k)?.jsonPrimitive?.content ?: ""

    @Test
    fun domains() {
        for (c in cases("domains.json")) assertEquals(c.str("out"), normalizeSite(c.str("in")) ?: "", c.str("in"))
    }

    @Test
    fun decisions() {
        for (c in cases("rules.json")) {
            val l = RuleList.parse(c.getValue("list"))
            val now = LocalDateTime.parse(c.str("now")).atZone(ZoneOffset.UTC)
            val people = c["people"]?.jsonArray?.map { it.jsonPrimitive.content }.orEmpty()
            for (a in c.getValue("ask").jsonArray.map { it.jsonObject }) {
                val want = Decision(a["block"]?.jsonPrimitive?.boolean ?: false, a.str("reason"), a.str("rule"))
                assertEquals(want, l.decide(now, people, a.str("name")), "${c.str("name")}: ${a.str("name")}")
            }
        }
    }

    @Test
    fun lists() {
        for (c in cases("lists.json")) {
            var error = ""
            var out: JsonObject? = null
            try {
                out = RuleList.parse(c.getValue("in")).toJson()
            } catch (_: NewerList) {
                error = "update_required"
            } catch (_: InvalidList) {
                error = "invalid"
            }
            assertEquals(c.str("error"), error, c.str("name"))
            c["out"]?.let { assertEquals(it, out, c.str("name")) }
        }
    }

    private fun hex(s: String) = s.filter { it != ' ' }.chunked(2).map { it.toInt(16).toByte() }.toByteArray()

    @Test
    fun dns() {
        for (c in cases("dns.json")) {
            val m = hex(c.str("query"))
            val q = parseQuestion(m)
            if (c["error"]?.jsonPrimitive?.boolean == true) {
                assertNull(q, c.str("query"))
                assertArrayEquals(hex(c.str("reply")), reply(m, RCODE_FORMAT) ?: ByteArray(0), c.str("query"))
                continue
            }
            assertEquals(c.str("name") to (c["type"]?.jsonPrimitive?.int ?: 0), q!!.name to q.type)
            assertArrayEquals(hex(c.str("blocked")), reply(m, RCODE_NXDOMAIN))
        }
    }

    /** "*" herhangi bir değerdir; "since" gibi alanlar da tam eşleşir. */
    private fun match(want: JsonElement?, got: JsonElement?): Boolean = when {
        want is JsonPrimitive && want.isString && want.content == "*" -> got != null
        want is JsonObject -> got is JsonObject && want.keys == got.keys && want.all { (k, v) -> match(v, got[k]) }
        want is JsonArray -> got is JsonArray && want.size == got.size && want.indices.all { match(want[it], got[it]) }
        else -> want == got
    }

    @Test
    fun messages(@TempDir dir: File) {
        val at = Instant.parse("2026-01-05T09:00:00Z")
        val e = Engine(dir, "0.0.0", "test", listOf("sites"), { at }, { ZoneOffset.UTC })
        e.onRules = { e.setHealth(Health(true)) }
        e.setHealth(Health(true))
        for (s in cases("messages.json", "steps")) {
            val got = Json.parseToJsonElement(e.handle(s.getValue("request").toString())).jsonObject
            val err = s["error"]?.jsonObject
            if (err != null) {
                val g = got["error"]?.jsonObject
                assertEquals(err["code"] to err["data"], g?.get("code") to g?.get("data"), "${s.str("name")}: $got")
            } else {
                assertTrue(match(s["result"], got["result"]), "${s.str("name")}: $got")
            }
        }
    }

    /** Kendi uygulamasının kapısı; Go kapısıyla ortak örnekler. */
    @Test
    fun app(@TempDir dir: File) {
        var at = Instant.parse("2026-01-05T09:00:00Z")
        val e = Engine(dir, "0.0.0", "test", listOf("sites"), { at }, { ZoneOffset.UTC })
        e.onRules = { e.setHealth(Health(true)) }
        e.setHealth(Health(true))
        val gate = Gate(e, dir, "Bu cihaz", { at }, iterations = 10)
        for (s in cases("app.json", "steps")) {
            at = at.plusSeconds(s["wait"]?.jsonPrimitive?.long ?: 0)
            val line = s.getValue("request").toString()
            val got = Json.parseToJsonElement(if (s.str("via") == "bridge") e.handle(line) else gate.handle(line)).jsonObject
            val err = s["error"]?.jsonObject
            if (err != null) {
                val g = got["error"]?.jsonObject
                assertEquals(err["code"] to err["data"], g?.get("code") to g?.get("data"), "${s.str("name")}: $got")
            } else {
                assertTrue(match(s["result"], got["result"]), "${s.str("name")}: $got")
            }
        }
        val log = File(dir, "app-audit.jsonl").readText()
        assertTrue("\"denied\"" in log && "1. liste, yasaklılar kapalı, 1 site" in log, log)
        assertTrue("example.com" !in log && "1234" !in log, log)
        File(dir, "app.json").writeText("{")
        assertThrows(Exception::class.java) { Gate(e, dir, "Bu cihaz") }
    }
}
