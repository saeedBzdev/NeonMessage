package com.saeedbz.neonmessage

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class MmsPduParserTest {

    private fun notificationInd(): ByteArray {
        val w = MmsPduWriter()
        w.octet(0x8C); w.octet(0x82)                       // m-notification-ind
        w.octet(0x98); w.textString("T12345")              // transaction id
        w.octet(0x8D); w.octet(0x92)                       // version 1.2
        w.octet(0x89)                                      // From
        val from = MmsPduWriter().apply { octet(0x80); encodedUtf8("+989121234567/TYPE=PLMN") }.toByteArray()
        w.valueLength(from.size); w.bytes(from)
        w.octet(0x96); w.encodedUtf8("Hello 🌸")           // Subject
        w.octet(0x8A); w.octet(0x80)                       // class personal
        w.octet(0x8E); w.octet(0x02); w.octet(0x10); w.octet(0x00) // size 4096
        w.octet(0x88); w.octet(0x04); w.octet(0x81); w.octet(0x02); w.octet(0x51); w.octet(0x80) // expiry +20864 s
        w.octet(0x83); w.textString("http://mmsc.example.net/m/abc?x=1") // content location
        return w.toByteArray()
    }

    @Test fun parsesNotificationInd() {
        val p = MmsPduParser.parse(notificationInd())
        assertEquals(MmsPduParser.TYPE_NOTIFICATION_IND, p.messageType)
        assertEquals("T12345", p.transactionId)
        assertEquals("+989121234567", p.from)
        assertEquals("Hello 🌸", p.subject)
        assertEquals(4096L, p.messageSize)
        assertEquals(0x5180L, p.expiry)
        assertTrue(p.expiryRelative)
        assertEquals("http://mmsc.example.net/m/abc?x=1", p.contentLocation)
    }

    @Test fun legacyNotificationReaderStillAgrees() {
        val info = MmsNotificationInd.parse(notificationInd())
        assertEquals(0x82, info.messageType)
        assertEquals("+989121234567", info.from)
    }

    /** A full m-retrieve-conf: headers + multipart (SMIL, JPEG, UTF-8 text). */
    private fun retrieveConf(jpeg: ByteArray, text: String): ByteArray {
        val w = MmsPduWriter()
        w.octet(0x8C); w.octet(0x84)                       // m-retrieve-conf
        w.octet(0x98); w.textString("T9")
        w.octet(0x8B); w.textString("MID-001@mmsc")        // Message-ID
        w.octet(0x8D); w.octet(0x92)
        w.octet(0x89)
        val from = MmsPduWriter().apply { octet(0x80); encodedUtf8("+12025550123/TYPE=PLMN") }.toByteArray()
        w.valueLength(from.size); w.bytes(from)
        w.octet(0x97); w.encodedUtf8("+12025550999/TYPE=PLMN") // To (us)
        w.octet(0x85); w.octet(0x04); w.bytes(byteArrayOf(0x67, 0x5A.toByte(), 0x00, 0x10)) // Date
        w.octet(0x96); w.encodedUtf8("سلام")
        val parts = listOf(
            MmsPart("application/smil", "<smil/>".toByteArray(), "smil.xml", "<smil>"),
            MmsPart("image/jpeg", jpeg, "photo.jpg", "<img1>"),
            MmsPart("text/plain", text.toByteArray(Charsets.UTF_8), "text_0.txt", "<t0>", isText = true)
        )
        // Reuse the sender's multipart encoder: encode a send-req and take
        // its Content-Type header + body.
        val sendReq = MmsPdu.encodeSendReq(listOf("+1"), null, "x", parts)
        val ctIndex = sendReq.indexOfFirst { (it.toInt() and 0xFF) == 0x84 }
        w.bytes(sendReq.copyOfRange(ctIndex, sendReq.size))
        return w.toByteArray()
    }

    @Test fun parsesRetrieveConfWithParts() {
        val jpeg = ByteArray(300) { (it * 7).toByte() }
        val p = MmsPduParser.parse(retrieveConf(jpeg, "Hi from the beach ☀️"))
        assertEquals(MmsPduParser.TYPE_RETRIEVE_CONF, p.messageType)
        assertEquals("MID-001@mmsc", p.messageId)
        assertEquals("+12025550123", p.from)
        assertEquals(listOf("+12025550999"), p.to)
        assertEquals("سلام", p.subject)
        assertEquals(0x675A0010L, p.date)
        assertEquals("application/vnd.wap.multipart.related", p.contentType)
        assertEquals(3, p.parts.size)
        assertTrue(p.parts[0].isSmil)
        assertEquals("image/jpeg", p.parts[1].contentType)
        assertEquals("photo.jpg", p.parts[1].name)
        assertEquals("<img1>", p.parts[1].contentId)
        assertArrayEquals(jpeg, p.parts[1].data)
        assertTrue(p.parts[2].isText)
        assertEquals(106, p.parts[2].charset)
        assertEquals("Hi from the beach ☀️", p.parts[2].text())
        assertEquals("سلام\nHi from the beach ☀️", MmsPduParser.summary(p))
    }

    @Test fun truncatedPduDoesNotThrow() {
        val full = retrieveConf(ByteArray(64), "x")
        for (cut in listOf(1, 5, 20, full.size / 2, full.size - 3)) {
            MmsPduParser.parse(full.copyOf(cut)) // must not throw
        }
    }

    @Test fun decodesUcs2Subject() {
        val w = MmsPduWriter()
        w.octet(0x8C); w.octet(0x84)
        val body = "Ok".toByteArray(Charsets.UTF_16BE)
        // Subject: value-length, charset as long-integer 0x03E8 (1000 = ucs-2), text.
        w.octet(0x96); w.valueLength(3 + body.size); w.octet(0x02); w.octet(0x03); w.octet(0xE8); w.bytes(body)
        val p = MmsPduParser.parse(w.toByteArray())
        assertEquals("Ok", p.subject)
    }
}
