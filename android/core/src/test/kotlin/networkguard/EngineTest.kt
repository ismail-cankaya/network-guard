package networkguard

import java.io.File
import java.time.Instant
import java.time.ZoneOffset
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir

class EngineTest {
    @TempDir
    lateinit var dir: File
    private var at = Instant.parse("2026-01-05T09:00:00Z")
    private fun open() = Engine(dir, "0.7.0", "android", listOf("sites"), { at }, { ZoneOffset.UTC })

    private fun Engine.call(method: String, params: String = "{}", from: String = """{"id":"tel-1","proof":true}""") =
        handle("""{"v":1,"id":1,"method":"netguard.$method","from":$from,"params":$params}""")

    private fun Engine.setup() = apply {
        call("managers.set", """{"id":"tel-1","name":"T"}""", """{"local":true,"proof":true}""")
        call("rules.put", """{"list":{"seq":3,"mode":"list","sites":[{"site":"kapali.com","action":"block"}]}}""")
    }

    @Test
    fun survivesRestart() {
        val e = open()
        assertFalse(e.engaged)
        e.setup()
        assertTrue(e.engaged && e.blocked("a.kapali.com") && !e.blocked("acik.com"))
        e.tick()
        val again = open()
        assertTrue(again.engaged && again.blocked("kapali.com"))
        assertTrue("a.kapali.com" in again.call("log.get"))
        at = at.plusSeconds(25 * 3600)
        assertFalse("kapali" in again.call("log.get"))
    }

    @Test
    fun brokenFileOpensInternet() {
        open().setup()
        File(dir, "rules.json").writeText("{yarım")
        val e = open()
        assertFalse(e.blocked("kapali.com"))
        assertTrue("\"rulesLost\":true" in e.call("status"))
        e.setup()
        assertFalse("rulesLost" in e.call("status"))
    }

    /** Yeni sürümün listesini eski motor bozmaz. */
    @Test
    fun newerFileIsKept() {
        open().setup()
        val f = File(dir, "rules.json")
        f.writeText("""{"seq":9,"mode":"list","sites":[],"yeni":1}""")
        assertThrows(NewerList::class.java) { open() }
        assertTrue("yeni" in f.readText())
    }

    @Test
    fun passExpires() {
        val e = open().setup()
        e.call("rules.put", """{"list":{"seq":4,"mode":"list","sites":[{"site":"kapali.com","action":"block"}],"passes":[{"id":"p","action":"allow","minutes":30}]}}""")
        assertFalse(e.blocked("kapali.com"))
        at = at.plusSeconds(1800)
        assertTrue(e.blocked("kapali.com"))
    }

    @Test
    fun events() {
        val e = open().setup()
        val seen = mutableListOf<String>()
        e.onEvent = { seen += it }
        e.setHealth(Health(true))
        e.setHealth(Health(false, "vpn"))
        e.setHealth(Health(false, "private_dns"))
        e.setHealth(Health(true))
        e.setHealth(Health(false, "private_dns"))
        assertEquals(listOf("vpn", "inactive"), seen.filter { "alert" in it }.map { it.substringAfter("what\":\"").substringBefore('"') })
        assertTrue(seen.count { "changed" in it } == 5)
    }

    @Test
    fun badMessages() {
        val e = open()
        for (s in listOf("", "x", "[]", "{}", """{"id":7}""")) assertTrue("\"invalid\"" in e.handle(s), s)
        assertTrue("\"invalid\"" in e.setup().call("rules.put", """{"list":[]}"""))
    }
}
