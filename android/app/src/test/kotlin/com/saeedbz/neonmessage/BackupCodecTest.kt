package com.saeedbz.neonmessage

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream

class BackupCodecTest {
    private val sms = listOf(
        BackupCodec.Sms("+989121234567", "سلام، کد شما ۱۲۳۴ است", 1_700_000_000_123, 1_700_000_000_000, 1, 1, -1, 2),
        BackupCodec.Sms("Bank", "Line 1\nLine \"2\" — ok", 1_700_000_100_000, 0, 2, 1, 0, -1)
    )
    private val mms = listOf(
        BackupCodec.Mms(1, 1_700_000_200_000, 1_700_000_199_000, 0, "Trip", "MID-1", "application/vnd.wap.multipart.related", -1,
            listOf("+12025550123" to 137, "+12025550999" to 151),
            listOf(
                BackupCodec.Part("application/smil", "smil.xml", "smil.xml", "<smil>", 106, "<smil/>", null),
                BackupCodec.Part("image/jpeg", "a.jpg", "a.jpg", "<a>", 0, null, "parts/0_1.bin"),
                BackupCodec.Part("text/plain", null, "t.txt", "<t>", 106, "Look ☀️", null)
            ))
    )

    @Test fun messagesRoundTrip() {
        val json = BackupCodec.messagesJson(sms, mms)
        val (s2, m2) = BackupCodec.parseMessages(json)
        assertEquals(sms, s2)
        assertEquals(mms, m2)
        assertEquals("+12025550123", m2[0].from)
    }

    @Test fun settingsRoundTripWithoutPins() {
        val prefs = mapOf<String, Any?>(
            "language" to "fa", "glass" to 0.75f, "accentIndex" to 3, "lastOpen" to 123L,
            "appLock" to true, "drafts" to "{\"912\":{\"t\":\"hi\",\"at\":1}}",
            "tags" to setOf("a", "b"), "pin_hash_app" to "SECRET", "pin_salt_app" to "SALT"
        )
        val json = BackupCodec.settingsJson(prefs)
        assertFalse(json.contains("SECRET"))
        assertFalse(json.contains("SALT"))
        val back = BackupCodec.parseSettings(json)
        assertEquals("fa", back["language"])
        assertEquals(0.75f, back["glass"])
        assertEquals(3, back["accentIndex"])
        assertEquals(123L, back["lastOpen"])
        assertEquals(true, back["appLock"])
        assertEquals(setOf("a", "b"), back["tags"])
        assertEquals(prefs["drafts"], back["drafts"])
        assertFalse(back.containsKey("pin_hash_app"))
    }

    @Test fun zipRoundTrip() {
        val img = ByteArray(5000) { (it % 251).toByte() }
        val out = ByteArrayOutputStream()
        var progressed = 0
        BackupCodec.writeZip(out, BackupCodec.manifestJson("1.3.5", 2, 1, 42L),
            BackupCodec.messagesJson(sms, mms), BackupCodec.settingsJson(mapOf("language" to "en")),
            listOf("parts/0_1.bin"), { _, os -> os.write(img) }, { progressed = it })
        assertEquals(1, progressed)
        val a = BackupCodec.readZip(ByteArrayInputStream(out.toByteArray()))
        assertEquals("Neon Message", a.manifest!!.getString("app"))
        assertEquals(2, a.manifest!!.getInt("sms"))
        assertArrayEquals(img, a.parts["parts/0_1.bin"])
        val (s2, m2) = BackupCodec.parseMessages(a.messages!!)
        assertEquals(sms, s2)
        assertEquals(mms, m2)
        assertEquals("en", BackupCodec.parseSettings(a.settings!!)["language"])
    }

    @Test fun duplicateKeys() {
        val a = sms[0]
        // Same message with the number written differently = duplicate.
        assertEquals(BackupCodec.smsKey(a.address, a.body, a.date, a.type),
            BackupCodec.smsKey("09121234567", a.body, a.date + 400, 1))
        assertNotEquals(BackupCodec.smsKey(a.address, a.body, a.date, 1),
            BackupCodec.smsKey(a.address, a.body + "!", a.date, 1))
        assertNotEquals(BackupCodec.smsKey(a.address, a.body, a.date, 1),
            BackupCodec.smsKey(a.address, a.body, a.date, 2))
        // MMS: provider date in seconds vs backup millis match.
        val m = mms[0]
        val fromProvider = m.copy(date = m.date / 1000, dateSent = 0, subject = null, parts = m.parts.filter { it.contentType == "text/plain" })
        assertEquals(BackupCodec.mmsKey(m), BackupCodec.mmsKey(fromProvider))
    }

    @Test fun rejectsPathTraversalEntries() {
        val out = ByteArrayOutputStream()
        java.util.zip.ZipOutputStream(out).use { z ->
            z.putNextEntry(java.util.zip.ZipEntry("parts/../../evil.bin")); z.write(1); z.closeEntry()
        }
        val a = BackupCodec.readZip(ByteArrayInputStream(out.toByteArray()))
        assertTrue(a.parts.isEmpty())
    }
}
