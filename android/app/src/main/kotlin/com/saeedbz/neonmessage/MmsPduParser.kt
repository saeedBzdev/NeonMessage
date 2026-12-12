package com.saeedbz.neonmessage

import java.nio.charset.Charset

/**
 * Pure-JVM reader for the MMS PDUs an incoming message needs (OMA MMS
 * Encapsulation 1.2 over WAP-230 WSP encoding):
 *  - m-notification-ind (0x82): what the WAP push announces (sender,
 *    subject, size, expiry, Content-Location URL, transaction id);
 *  - m-retrieve-conf (0x84): the downloaded message, headers + multipart
 *    body (SMIL, text, image, audio, ...).
 *
 * No Android dependencies, so it is unit tested on the JVM
 * (MmsPduParserTest). Unknown headers are skipped with the generic WSP
 * value rules (short-integer / text / value-length).
 */
internal object MmsPduParser {
    const val TYPE_SEND_REQ = 0x80
    const val TYPE_NOTIFICATION_IND = 0x82
    const val TYPE_RETRIEVE_CONF = 0x84

    class Part(
        val contentType: String,
        val charset: Int,
        val name: String?,
        val contentLocation: String?,
        val contentId: String?,
        val data: ByteArray
    ) {
        val isText get() = contentType.startsWith("text/plain")
        val isSmil get() = contentType == "application/smil"
        fun text(): String = decode(data, charset)
    }

    class Pdu(
        val messageType: Int,
        val transactionId: String?,
        val messageId: String?,
        val from: String?,
        val to: List<String>,
        val cc: List<String>,
        val subject: String?,
        val subjectCharset: Int,
        /** Seconds since the epoch, 0 when absent. */
        val date: Long,
        val contentLocation: String?,
        val messageSize: Long,
        /** Absolute expiry (seconds since epoch) or relative seconds; 0 = none. */
        val expiry: Long,
        val expiryRelative: Boolean,
        val contentType: String?,
        val parts: List<Part>
    )

    /** WSP well-known content types (index = code). */
    private val WELL_KNOWN = arrayOf(
        "*/*", "text/*", "text/html", "text/plain", "text/x-hdml", "text/x-ttml",
        "text/x-vCalendar", "text/x-vCard", "text/vnd.wap.wml", "text/vnd.wap.wmlscript",
        "text/vnd.wap.wta-event", "multipart/*", "multipart/mixed", "multipart/form-data",
        "multipart/byterantes", "multipart/alternative", "application/*", "application/java-vm",
        "application/x-www-form-urlencoded", "application/x-hdmlc", "application/vnd.wap.wmlc",
        "application/vnd.wap.wmlscriptc", "application/vnd.wap.wta-eventc",
        "application/vnd.wap.uaprof", "application/vnd.wap.wtls-ca-certificate",
        "application/vnd.wap.wtls-user-certificate", "application/x-x509-ca-cert",
        "application/x-x509-user-cert", "image/*", "image/gif", "image/jpeg", "image/tiff",
        "image/png", "image/vnd.wap.wbmp", "application/vnd.wap.multipart.*",
        "application/vnd.wap.multipart.mixed", "application/vnd.wap.multipart.form-data",
        "application/vnd.wap.multipart.byteranges", "application/vnd.wap.multipart.alternative",
        "application/xml", "text/xml", "application/vnd.wap.wbxml",
        "application/x-x968-cross-cert", "application/x-x968-ca-cert",
        "application/x-x968-user-cert", "text/vnd.wap.si", "application/vnd.wap.sic",
        "text/vnd.wap.sl", "application/vnd.wap.slc", "text/vnd.wap.co",
        "application/vnd.wap.coc", "application/vnd.wap.multipart.related",
        "application/vnd.wap.sia", "text/vnd.wap.connectivity-xml",
        "application/vnd.wap.connectivity-wbxml", "application/pkcs7-mime",
        "application/vnd.wap.hashed-certificate", "application/vnd.wap.signed-certificate",
        "application/vnd.wap.cert-response", "application/xhtml+xml",
        "application/wml+xml", "text/css", "application/vnd.wap.mms-message",
        "application/vnd.wap.rollover-certificate", "application/vnd.wap.locc+wbxml",
        "application/vnd.wap.loc+xml", "application/vnd.syncml.dm+wbxml",
        "application/vnd.syncml.dm+xml", "application/vnd.syncml.notification",
        "application/vnd.wap.xhtml+xml", "application/vnd.wv.csp.cir",
        "application/vnd.oma.dd+xml", "application/vnd.oma.drm.message",
        "application/vnd.oma.drm.content", "application/vnd.oma.drm.rights+xml",
        "application/vnd.oma.drm.rights+wbxml"
    )

    fun charsetName(mib: Int): String = when (mib) {
        3 -> "US-ASCII"
        4 -> "ISO-8859-1"
        106 -> "UTF-8"
        1000 -> "UTF-16BE" // iso-10646-ucs-2
        1013 -> "UTF-16BE"
        1014 -> "UTF-16LE"
        1015 -> "UTF-16"
        17 -> "Shift_JIS"
        2026 -> "Big5"
        2084 -> "KOI8-R"
        2252 -> "windows-1252"
        2256 -> "windows-1256"
        9 -> "ISO-8859-6"
        else -> "UTF-8"
    }

    fun decode(b: ByteArray, mib: Int): String {
        var end = b.size
        while (end > 0 && b[end - 1].toInt() == 0) end-- // trailing NULs
        return try {
            String(b, 0, end, Charset.forName(charsetName(mib)))
        } catch (e: Exception) {
            String(b, 0, end, Charsets.UTF_8)
        }
    }

    private class Reader(val b: ByteArray, var i: Int = 0, val end: Int = b.size) {
        fun has() = i < end
        fun peek() = b[i].toInt() and 0xFF
        fun u() = b[i++].toInt() and 0xFF

        fun uintvar(): Long {
            var v = 0L
            var n = 0
            while (i < end && n < 5) {
                val x = u(); n++
                v = (v shl 7) or (x and 0x7F).toLong()
                if (x and 0x80 == 0) break
            }
            return v
        }

        /** Value-length, or -1 when the next octet does not start one. */
        fun valueLength(): Int {
            if (!has()) return -1
            val x = peek()
            return when {
                x <= 30 -> { i++; x }
                x == 31 -> { i++; uintvar().toInt() }
                else -> -1
            }
        }

        fun textBytes(): ByteArray {
            var s = i
            if (s < end && (b[s].toInt() and 0xFF) == 0x7F) s++ // quote
            if (s < end && (b[s].toInt() and 0xFF) == 0x22) s++ // quoted-string
            var e = s
            while (e < end && b[e].toInt() != 0) e++
            val out = b.copyOfRange(s, e)
            i = minOf(e + 1, end)
            return out
        }

        fun text(): String = String(textBytes(), Charsets.UTF_8)

        fun longInteger(): Long {
            val len = u()
            var v = 0L
            repeat(len) { if (has()) v = (v shl 8) or u().toLong() }
            return v
        }

        /** Short-integer or long-integer. */
        fun integer(): Long = if (peek() >= 0x80) (u() and 0x7F).toLong() else longInteger()

        fun skipValue() {
            if (!has()) return
            val x = peek()
            when {
                x >= 0x80 -> i++
                x <= 31 -> { val l = valueLength(); i = minOf(i + maxOf(l, 0), end) }
                else -> textBytes()
            }
        }

        /** Encoded-string-value → (text, charset). */
        fun encodedString(): Pair<String, Int> {
            if (!has()) return "" to 106
            val l = valueLength()
            if (l < 0) return text() to 106
            val stop = minOf(i + l, end)
            var cs = 106
            if (i < stop) cs = if (peek() >= 0x80) (u() and 0x7F) else longInteger().toInt()
            var s = i
            if (s < stop && (b[s].toInt() and 0xFF) == 0x7F) s++
            var e = s
            // UTF-16 text may contain 0x00 octets; take everything to stop.
            val wide = cs == 1000 || cs == 1013 || cs == 1014 || cs == 1015
            if (!wide) while (e < stop && b[e].toInt() != 0) e++ else e = stop
            val str = decode(b.copyOfRange(s, maxOf(s, e)), cs)
            i = stop
            return str to cs
        }

        /** Content-type value → (media type, params). */
        fun contentType(): Pair<String, Map<String, Any>> {
            val params = HashMap<String, Any>()
            if (!has()) return "application/octet-stream" to params
            val x = peek()
            if (x >= 0x80) {
                i++
                return (WELL_KNOWN.getOrNull(x and 0x7F) ?: "application/octet-stream") to params
            }
            if (x > 31) return text().lowercase() to params
            val l = valueLength()
            val stop = minOf(i + l, end)
            val media = if (i < stop && peek() >= 0x80) {
                WELL_KNOWN.getOrNull(u() and 0x7F) ?: "application/octet-stream"
            } else if (i < stop && peek() <= 30) {
                // Integer-value (long) well-known media
                val v = longInteger().toInt()
                WELL_KNOWN.getOrNull(v) ?: "application/octet-stream"
            } else text().lowercase()
            while (i < stop) {
                val p = peek()
                if (p >= 0x80) {
                    i++
                    when (p and 0x7F) {
                        0x01 -> params["charset"] = integerOrText()          // Charset
                        0x05, 0x17 -> params["name"] = text()                // Name
                        0x06, 0x18 -> params["filename"] = text()            // Filename
                        0x09 -> params["type"] = if (peek() >= 0x80) (WELL_KNOWN.getOrNull(u() and 0x7F) ?: "") else text() // Type (multipart/related)
                        0x0A, 0x19 -> params["start"] = text()               // Start
                        else -> skipValue()
                    }
                } else {
                    // Untyped parameter: token-text + value
                    textBytes(); skipValue()
                }
            }
            i = stop
            return media to params
        }

        private fun integerOrText(): Any = when {
            peek() >= 0x80 || peek() <= 30 -> integer().toInt()
            else -> text()
        }

        /** Address header value (From): value-length + 0x80 + enc-string | 0x81. */
        fun fromValue(): String? {
            val l = valueLength()
            if (l < 0) { skipValue(); return null }
            val stop = minOf(i + l, end)
            var out: String? = null
            if (i < stop && peek() == 0x80) { i++; out = encodedString().first }
            i = stop
            return out
        }
    }

    fun cleanAddress(a: String?): String? =
        a?.substringBefore("/TYPE=")?.trim()?.takeIf { it.isNotEmpty() }

    fun parse(pdu: ByteArray): Pdu {
        val r = Reader(pdu)
        var type = 0
        var tid: String? = null
        var mid: String? = null
        var from: String? = null
        val to = ArrayList<String>()
        val cc = ArrayList<String>()
        var subject: String? = null
        var subjectCs = 106
        var date = 0L
        var location: String? = null
        var size = 0L
        var expiry = 0L
        var expiryRel = false
        var ct: String? = null
        var parts: List<Part> = emptyList()
        loop@ while (r.has()) {
            val h = r.u()
            if (h < 0x80) { // application header: token text + text value
                r.i--; r.textBytes(); r.textBytes(); continue
            }
            when (h and 0x7F) {
                0x0C -> type = if (r.has()) r.u() else 0                  // X-Mms-Message-Type
                0x18 -> tid = r.text()                                    // X-Mms-Transaction-Id
                0x0B -> mid = r.text()                                    // Message-ID
                0x09 -> from = cleanAddress(r.fromValue())                 // From
                0x17 -> cleanAddress(r.encodedString().first)?.let { to.add(it) } // To
                0x02 -> cleanAddress(r.encodedString().first)?.let { cc.add(it) } // Cc
                0x16 -> { val (s, c) = r.encodedString(); subject = s; subjectCs = c } // Subject
                0x05 -> date = r.longInteger()                            // Date
                0x03 -> location = r.text()                               // X-Mms-Content-Location
                0x0E -> size = r.integer()                                // X-Mms-Message-Size
                0x08 -> {                                                 // X-Mms-Expiry
                    val l = r.valueLength()
                    if (l < 0) { r.skipValue() } else {
                        val stop = minOf(r.i + l, pdu.size)
                        if (r.i < stop) {
                            val tok = r.u()
                            expiryRel = tok == 0x81
                            expiry = if (r.i < stop) r.integer() else 0L
                        }
                        r.i = stop
                    }
                }
                0x04 -> {                                                 // Content-Type: body follows
                    ct = r.contentType().first
                    parts = if (ct!!.startsWith("application/vnd.wap.multipart") ||
                        ct!!.startsWith("multipart/")) parseMultipart(pdu, r.i)
                    else if (r.i < pdu.size) listOf(Part(ct!!, 106, null, null, null,
                        pdu.copyOfRange(r.i, pdu.size)))
                    else emptyList()
                    break@loop
                }
                else -> r.skipValue()
            }
        }
        return Pdu(type, tid, mid, from, to, cc, subject, subjectCs, date, location, size,
            expiry, expiryRel, ct, parts)
    }

    fun parseMultipart(pdu: ByteArray, start: Int): List<Part> {
        val r = Reader(pdu, start)
        val count = r.uintvar().toInt()
        val out = ArrayList<Part>()
        var n = 0
        while (n < count && r.has()) {
            n++
            val headersLen = r.uintvar().toInt()
            val dataLen = r.uintvar().toInt()
            val hStart = r.i
            val hEnd = minOf(hStart + headersLen, pdu.size)
            val hr = Reader(pdu, hStart, hEnd)
            val (media, params) = hr.contentType()
            var location: String? = null
            var cid: String? = null
            var name: String? = (params["name"] as? String) ?: (params["filename"] as? String)
            while (hr.has()) {
                val h = hr.peek()
                if (h >= 0x80) {
                    hr.i++
                    when (h and 0x7F) {
                        0x0E -> location = hr.text()                        // Content-Location
                        0x40 -> cid = hr.text()                             // Content-ID
                        0x2E, 0x45 -> {                                     // Content-Disposition
                            val l = hr.valueLength()
                            if (l < 0) hr.skipValue() else {
                                val stop = minOf(hr.i + l, hEnd)
                                if (hr.i < stop) hr.skipValue() // disposition token
                                while (hr.i < stop) {
                                    val p = hr.peek()
                                    if (p >= 0x80) {
                                        hr.i++
                                        if ((p and 0x7F) == 0x06 || (p and 0x7F) == 0x18 ||
                                            (p and 0x7F) == 0x05 || (p and 0x7F) == 0x17) {
                                            val f = hr.text(); if (name == null) name = f
                                        } else hr.skipValue()
                                    } else { hr.textBytes(); hr.skipValue() }
                                }
                                hr.i = stop
                            }
                        }
                        else -> hr.skipValue()
                    }
                } else {
                    // Application header: name text, value text.
                    val hn = String(hr.textBytes(), Charsets.US_ASCII).lowercase()
                    val hv = hr.text()
                    if (hn == "content-location" && location == null) location = hv
                    if (hn == "content-id" && cid == null) cid = hv
                }
            }
            val dStart = hEnd
            val dEnd = minOf(dStart + dataLen, pdu.size)
            val charset = when (val c = params["charset"]) {
                is Int -> c
                is String -> when (c.lowercase()) {
                    "utf-8" -> 106; "us-ascii" -> 3; "iso-8859-1" -> 4; else -> 106
                }
                else -> if (media.startsWith("text/")) 106 else 0
            }
            out.add(Part(media.lowercase(), charset, name, location,
                cid?.trim()?.removePrefix("\"")?.removeSurrounding("<", ">")?.let { "<$it>" },
                pdu.copyOfRange(dStart, maxOf(dStart, dEnd))))
            r.i = dEnd
        }
        return out
    }

    /** "MMS · 120 KB"-style text for notifications / previews. */
    fun summary(p: Pdu): String {
        val texts = p.parts.filter { it.isText }.joinToString("\n") { it.text().trim() }
            .trim()
        return listOfNotNull(p.subject?.takeIf { it.isNotBlank() }, texts.takeIf { it.isNotEmpty() })
            .joinToString("\n")
    }
}
