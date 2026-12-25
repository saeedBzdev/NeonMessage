package com.saeedbz.neonmessage

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.provider.Telephony
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.InputStream
import java.io.OutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/**
 * Offline backup format (pure JVM part, unit tested in BackupCodecTest).
 *
 * One .zip file the user picks through the Storage Access Framework:
 *   manifest.json   {app, format, appVersion, createdAt, sms, mms}
 *   messages.json   {"sms": [...], "mms": [...]}  (text + part metadata)
 *   parts/<n>.bin   binary MMS parts (images, audio, ...)
 *   settings.json   Neon Message settings (never PIN hashes / salts)
 * Nothing leaves the phone except into the file the user chose.
 */
internal object BackupCodec {
    const val FORMAT = 1
    const val APP = "Neon Message"

    data class Sms(
        val address: String, val body: String, val date: Long, val dateSent: Long,
        val type: Int, val read: Int, val status: Int, val subId: Int
    )

    data class Part(
        val contentType: String, val name: String?, val contentLocation: String?,
        val contentId: String?, val charset: Int, val text: String?, val file: String?
    )

    data class Mms(
        val box: Int, val date: Long, val dateSent: Long, val read: Int,
        val subject: String?, val messageId: String?, val contentType: String?,
        val subId: Int, val addresses: List<Pair<String, Int>>, val parts: List<Part>
    ) {
        val from: String? get() = addresses.firstOrNull { it.second == 137 }?.first
    }

    fun smsToJson(s: Sms) = JSONObject().apply {
        put("address", s.address); put("body", s.body); put("date", s.date)
        put("date_sent", s.dateSent); put("type", s.type); put("read", s.read)
        put("status", s.status); put("sub_id", s.subId)
    }

    fun smsFromJson(o: JSONObject) = Sms(
        o.optString("address"), o.optString("body"), o.optLong("date"),
        o.optLong("date_sent"), o.optInt("type", 1), o.optInt("read", 1),
        o.optInt("status", -1), o.optInt("sub_id", -1)
    )

    fun mmsToJson(m: Mms) = JSONObject().apply {
        put("box", m.box); put("date", m.date); put("date_sent", m.dateSent); put("read", m.read)
        m.subject?.let { put("subject", it) }
        m.messageId?.let { put("m_id", it) }
        m.contentType?.let { put("ct", it) }
        put("sub_id", m.subId)
        put("addresses", JSONArray().apply {
            m.addresses.forEach { (a, t) -> put(JSONObject().apply { put("address", a); put("type", t) }) }
        })
        put("parts", JSONArray().apply {
            m.parts.forEach { p ->
                put(JSONObject().apply {
                    put("ct", p.contentType)
                    p.name?.let { put("name", it) }
                    p.contentLocation?.let { put("cl", it) }
                    p.contentId?.let { put("cid", it) }
                    put("chset", p.charset)
                    p.text?.let { put("text", it) }
                    p.file?.let { put("file", it) }
                })
            }
        })
    }

    private fun JSONObject.optStr(k: String): String? = if (has(k) && !isNull(k)) getString(k) else null

    fun mmsFromJson(o: JSONObject): Mms {
        val addrs = ArrayList<Pair<String, Int>>()
        o.optJSONArray("addresses")?.let { a ->
            for (i in 0 until a.length()) {
                val x = a.getJSONObject(i); addrs.add(x.optString("address") to x.optInt("type", 151))
            }
        }
        val parts = ArrayList<Part>()
        o.optJSONArray("parts")?.let { a ->
            for (i in 0 until a.length()) {
                val x = a.getJSONObject(i)
                parts.add(Part(x.optString("ct", "application/octet-stream"), x.optStr("name"),
                    x.optStr("cl"), x.optStr("cid"), x.optInt("chset", 0), x.optStr("text"), x.optStr("file")))
            }
        }
        return Mms(o.optInt("box", 1), o.optLong("date"), o.optLong("date_sent"), o.optInt("read", 1),
            o.optStr("subject"), o.optStr("m_id"), o.optStr("ct"), o.optInt("sub_id", -1), addrs, parts)
    }

    fun messagesJson(sms: List<Sms>, mms: List<Mms>): String = JSONObject().apply {
        put("sms", JSONArray().apply { sms.forEach { put(smsToJson(it)) } })
        put("mms", JSONArray().apply { mms.forEach { put(mmsToJson(it)) } })
    }.toString()

    fun parseMessages(json: String): Pair<List<Sms>, List<Mms>> {
        val o = JSONObject(json)
        val sms = ArrayList<Sms>()
        val mms = ArrayList<Mms>()
        o.optJSONArray("sms")?.let { a -> for (i in 0 until a.length()) sms.add(smsFromJson(a.getJSONObject(i))) }
        o.optJSONArray("mms")?.let { a -> for (i in 0 until a.length()) mms.add(mmsFromJson(a.getJSONObject(i))) }
        return sms to mms
    }

    /** Settings that may travel in a backup (PIN material never does). */
    fun isPortableSetting(key: String): Boolean =
        !key.startsWith("pin_hash_") && !key.startsWith("pin_salt_") && !key.startsWith("flutter.")

    fun settingsJson(all: Map<String, *>): String = JSONObject().apply {
        for ((k, v) in all) {
            if (!isPortableSetting(k) || v == null) continue
            put(k, JSONObject().apply {
                when (v) {
                    is Boolean -> { put("t", "b"); put("v", v) }
                    is Int -> { put("t", "i"); put("v", v) }
                    is Long -> { put("t", "l"); put("v", v) }
                    is Float -> { put("t", "f"); put("v", v.toDouble()) }
                    is Set<*> -> { put("t", "ss"); put("v", JSONArray(v.map { it.toString() })) }
                    else -> { put("t", "s"); put("v", v.toString()) }
                }
            })
        }
    }.toString()

    /** Typed settings back from [settingsJson]. */
    fun parseSettings(json: String): Map<String, Any> {
        val o = JSONObject(json)
        val out = LinkedHashMap<String, Any>()
        for (k in o.keys()) {
            if (!isPortableSetting(k)) continue
            val e = o.optJSONObject(k) ?: continue
            out[k] = when (e.optString("t")) {
                "b" -> e.optBoolean("v")
                "i" -> e.optInt("v")
                "l" -> e.optLong("v")
                "f" -> e.optDouble("v").toFloat()
                "ss" -> e.optJSONArray("v")?.let { a -> (0 until a.length()).map { a.getString(it) }.toSet() } ?: emptySet<String>()
                else -> e.optString("v")
            }
        }
        return out
    }

    /** Same rule as SmsStore.phoneKey (kept here so the codec is pure JVM). */
    fun phoneKey(number: String): String {
        val d = number.filter { it.isDigit() }
        return if (d.length > 9) d.takeLast(9) else if (d.isEmpty()) number.trim().lowercase() else d
    }

    /** Duplicate key of an SMS: same address (last 9 digits), type, body and second. */
    fun smsKey(address: String, body: String, date: Long, type: Int): String =
        "${phoneKey(address)}|${if (type == 1) 1 else 2}|${date / 1000}|${body.hashCode()}|${body.length}"

    /** Duplicate key of an MMS: box, second, sender and Message-ID / text. */
    fun mmsKey(m: Mms): String {
        val text = m.parts.filter { it.contentType.startsWith("text/plain") }.joinToString("\n") { it.text ?: "" }
        val sec = if (m.date > 100_000_000_000L) m.date / 1000 else m.date
        // Sent MMS have no real sender address ("insert-address-token").
        val from = if (m.box == 1) phoneKey(m.from ?: "") else ""
        return "${if (m.box == 1) 1 else 2}|$sec|$from|${m.messageId ?: ""}|${text.hashCode()}"
    }

    fun manifestJson(appVersion: String, sms: Int, mms: Int, createdAt: Long): String = JSONObject().apply {
        put("app", APP); put("format", FORMAT); put("appVersion", appVersion)
        put("createdAt", createdAt); put("sms", sms); put("mms", mms)
    }.toString()

    /** Writes a whole backup. [partData] streams one part file's bytes. */
    fun writeZip(
        out: OutputStream, manifest: String, messages: String, settings: String,
        partFiles: List<String>, partData: (String, OutputStream) -> Unit,
        progress: (Int) -> Unit = {}
    ) {
        ZipOutputStream(out).use { z ->
            fun text(name: String, s: String) {
                z.putNextEntry(ZipEntry(name)); z.write(s.toByteArray(Charsets.UTF_8)); z.closeEntry()
            }
            text("manifest.json", manifest)
            text("messages.json", messages)
            text("settings.json", settings)
            partFiles.forEachIndexed { i, f ->
                z.putNextEntry(ZipEntry(f))
                partData(f, z)
                z.closeEntry()
                progress(i + 1)
            }
        }
    }

    class Archive(
        val manifest: JSONObject?, val messages: String?, val settings: String?,
        val parts: Map<String, ByteArray>
    )

    /** Reads a backup zip. Entries are streamed (never a whole-file
     * readBytes) with a hard cap of [maxEntryBytes] per entry and
     * [maxPartBytes] total across all part files; entries with absolute
     * or traversal paths are rejected so a malicious zip cannot escape
     * the intended layout. */
    fun readZip(
        input: InputStream,
        maxEntryBytes: Long = 32L * 1024 * 1024,
        maxPartBytes: Long = 512L * 1024 * 1024
    ): Archive {
        var manifest: JSONObject? = null
        var messages: String? = null
        var settings: String? = null
        val parts = HashMap<String, ByteArray>()
        var total = 0L
        val buf = ByteArray(64 * 1024)
        ZipInputStream(input).use { z ->
            while (true) {
                val e = z.nextEntry ?: break
                val name = e.name
                // Reject absolute paths and any traversal attempt.
                if (name.startsWith("/") || name.startsWith("\\") ||
                    name.contains("..") || name.contains('\u0000')) continue
                // Stream the entry with a per-entry cap; oversized entries
                // are dropped (an attacker-crafted zip cannot balloon RAM).
                var size = 0L
                var truncated = false
                val out = java.io.ByteArrayOutputStream()
                while (true) {
                    val n = z.read(buf)
                    if (n < 0) break
                    size += n
                    if (size > maxEntryBytes) { truncated = true; break }
                    out.write(buf, 0, n)
                }
                val bytes = if (truncated) ByteArray(0) else out.toByteArray()
                when {
                    name == "manifest.json" && !truncated ->
                        manifest = try { JSONObject(String(bytes, Charsets.UTF_8)) } catch (x: Exception) { null }
                    name == "messages.json" && !truncated ->
                        messages = String(bytes, Charsets.UTF_8)
                    name == "settings.json" && !truncated ->
                        settings = String(bytes, Charsets.UTF_8)
                    name.startsWith("parts/") -> {
                        if (truncated) continue
                        total += bytes.size
                        if (total > maxPartBytes) continue
                        parts[name] = bytes
                    }
                }
            }
        }
        return Archive(manifest, messages, settings, parts)
    }
}

/** Provider side of backup / restore (needs the default SMS role to restore). */
internal object BackupManager {
    class Result(val ok: Boolean, val sms: Int = 0, val mms: Int = 0, val skipped: Int = 0, val error: String? = null)

    fun export(context: Context, target: Uri, appVersion: String, progress: (String, Int, Int) -> Unit): Result {
        val cr = context.contentResolver
        val sms = ArrayList<BackupCodec.Sms>()
        progress("read", 0, 0)
        try {
            cr.query(Telephony.Sms.CONTENT_URI,
                arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE,
                    Telephony.Sms.DATE_SENT, Telephony.Sms.TYPE, Telephony.Sms.READ,
                    Telephony.Sms.STATUS, Telephony.Sms.SUBSCRIPTION_ID),
                "${Telephony.Sms.TYPE} != ${Telephony.Sms.MESSAGE_TYPE_DRAFT}", null,
                "${Telephony.Sms.DATE} ASC")?.use { c ->
                while (c.moveToNext()) {
                    sms.add(BackupCodec.Sms(c.getString(0) ?: "", c.getString(1) ?: "", c.getLong(2),
                        c.getLong(3), c.getInt(4), c.getInt(5), c.getInt(6),
                        if (c.isNull(7)) -1 else c.getInt(7)))
                }
            }
        } catch (e: Exception) {
            Log.w(SmsStore.TAG, "backup sms read failed: ${e.javaClass.simpleName}")
            return Result(false, error = "read")
        }
        // Messages still in the fallback store are backed up too.
        try {
            for (p in SmsStore.all(context)) {
                sms.add(BackupCodec.Sms(p.address, p.body, p.date, p.date,
                    if (p.type == SmsStore.TYPE_INBOX) 1 else 2, if (p.read) 1 else 0, -1, -1))
            }
        } catch (e: Exception) {}

        val mms = ArrayList<BackupCodec.Mms>()
        val partSources = LinkedHashMap<String, Long>() // file -> provider part id
        try {
            cr.query(Telephony.Mms.CONTENT_URI,
                arrayOf(Telephony.Mms._ID, Telephony.Mms.MESSAGE_BOX, Telephony.Mms.DATE,
                    Telephony.Mms.DATE_SENT, Telephony.Mms.READ, Telephony.Mms.SUBJECT,
                    Telephony.Mms.MESSAGE_ID, Telephony.Mms.CONTENT_TYPE, Telephony.Mms.MESSAGE_TYPE),
                null, null, "${Telephony.Mms.DATE} ASC")?.use { c ->
                while (c.moveToNext()) {
                    val mType = c.getInt(8)
                    if (mType != 128 && mType != 132) continue // only real messages
                    val id = c.getLong(0)
                    val addrs = ArrayList<Pair<String, Int>>()
                    cr.query(Uri.parse("content://mms/$id/addr"),
                        arrayOf(Telephony.Mms.Addr.ADDRESS, Telephony.Mms.Addr.TYPE), null, null, null)?.use { a ->
                        while (a.moveToNext()) {
                            val ad = a.getString(0) ?: continue
                            if (ad == "insert-address-token") continue
                            addrs.add(ad to a.getInt(1))
                        }
                    }
                    val parts = ArrayList<BackupCodec.Part>()
                    cr.query(Uri.parse("content://mms/part"),
                        arrayOf(Telephony.Mms.Part._ID, Telephony.Mms.Part.CONTENT_TYPE,
                            Telephony.Mms.Part.NAME, Telephony.Mms.Part.CONTENT_LOCATION,
                            Telephony.Mms.Part.CONTENT_ID, Telephony.Mms.Part.CHARSET,
                            Telephony.Mms.Part.TEXT),
                        "${Telephony.Mms.Part.MSG_ID} = ?", arrayOf(id.toString()), null)?.use { p ->
                        while (p.moveToNext()) {
                            val ct = (p.getString(1) ?: "application/octet-stream").lowercase()
                            val isText = ct == "text/plain" || ct == "application/smil"
                            val file = if (isText) null else "parts/${mms.size}_${parts.size}.bin"
                            if (file != null) partSources[file] = p.getLong(0)
                            parts.add(BackupCodec.Part(ct, p.getString(2), p.getString(3), p.getString(4),
                                if (p.isNull(5)) 0 else p.getInt(5), if (isText) (p.getString(6) ?: "") else null, file))
                        }
                    }
                    mms.add(BackupCodec.Mms(c.getInt(1), c.getLong(2) * 1000L, c.getLong(3) * 1000L,
                        c.getInt(4), c.getString(5), c.getString(6), c.getString(7), -1, addrs, parts))
                }
            }
        } catch (e: Exception) {
            Log.w(SmsStore.TAG, "backup mms read failed: ${e.javaClass.simpleName}")
        }
        val settings = BackupCodec.settingsJson(
            context.getSharedPreferences("neon_message_settings", Context.MODE_PRIVATE).all)
        val total = partSources.size
        return try {
            cr.openOutputStream(target, "wt")?.use { os ->
                BackupCodec.writeZip(os,
                    BackupCodec.manifestJson(appVersion, sms.size, mms.size, System.currentTimeMillis()),
                    BackupCodec.messagesJson(sms, mms), settings, partSources.keys.toList(),
                    { f, out ->
                        val pid = partSources[f] ?: return@writeZip
                        try {
                            cr.openInputStream(Uri.parse("content://mms/part/$pid"))?.use { it.copyTo(out) }
                        } catch (e: Exception) {}
                    },
                    { done -> progress("write", done, total) })
            } ?: return Result(false, error = "open")
            Result(true, sms.size, mms.size)
        } catch (e: Exception) {
            Log.w(SmsStore.TAG, "backup write failed: ${e.javaClass.simpleName}")
            Result(false, error = "write")
        }
    }

    fun import(context: Context, source: Uri, progress: (String, Int, Int) -> Unit): Result {
        val cr = context.contentResolver
        progress("read", 0, 0)
        val archive = try {
            cr.openInputStream(source)?.use { BackupCodec.readZip(it) } ?: return Result(false, error = "open")
        } catch (e: Exception) { return Result(false, error = "format") }
        if (archive.manifest?.optString("app") != BackupCodec.APP || archive.messages == null)
            return Result(false, error = "format")
        val (sms, mms) = try { BackupCodec.parseMessages(archive.messages) } catch (e: Exception) {
            return Result(false, error = "format")
        }
        // Existing messages, for duplicate detection.
        val existingSms = HashSet<String>()
        try {
            cr.query(Telephony.Sms.CONTENT_URI,
                arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE, Telephony.Sms.TYPE),
                null, null, null)?.use { c ->
                while (c.moveToNext()) existingSms.add(BackupCodec.smsKey(c.getString(0) ?: "",
                    c.getString(1) ?: "", c.getLong(2), c.getInt(3)))
            }
        } catch (e: Exception) { return Result(false, error = "read") }
        val existingMms = HashSet<String>()
        try {
            cr.query(Telephony.Mms.CONTENT_URI, arrayOf(Telephony.Mms._ID, Telephony.Mms.MESSAGE_BOX,
                Telephony.Mms.DATE, Telephony.Mms.MESSAGE_ID), null, null, null)?.use { c ->
                while (c.moveToNext()) {
                    val id = c.getLong(0)
                    var from: String? = null
                    cr.query(Uri.parse("content://mms/$id/addr"), arrayOf(Telephony.Mms.Addr.ADDRESS),
                        "${Telephony.Mms.Addr.TYPE} = 137", null, null)?.use { if (it.moveToFirst()) from = it.getString(0) }
                    val texts = ArrayList<BackupCodec.Part>()
                    cr.query(Uri.parse("content://mms/part"), arrayOf(Telephony.Mms.Part.CONTENT_TYPE, Telephony.Mms.Part.TEXT),
                        "${Telephony.Mms.Part.MSG_ID} = ? AND ${Telephony.Mms.Part.CONTENT_TYPE} = 'text/plain'",
                        arrayOf(id.toString()), null)?.use { p ->
                        while (p.moveToNext()) texts.add(BackupCodec.Part("text/plain", null, null, null, 106, p.getString(1) ?: "", null))
                    }
                    val addrs = if (from != null) listOf(from!! to 137) else emptyList()
                    existingMms.add(BackupCodec.mmsKey(BackupCodec.Mms(c.getInt(1), c.getLong(2), 0, 1, null,
                        c.getString(3), null, -1, addrs, texts)))
                }
            }
        } catch (e: Exception) {}

        val total = sms.size + mms.size
        var done = 0
        var addedSms = 0
        var addedMms = 0
        var skipped = 0
        for (s in sms) {
            done++
            if (done % 25 == 0) progress("restore", done, total)
            val key = BackupCodec.smsKey(s.address, s.body, s.date, s.type)
            if (!existingSms.add(key)) { skipped++; continue }
            try {
                val v = ContentValues().apply {
                    put(Telephony.Sms.ADDRESS, s.address); put(Telephony.Sms.BODY, s.body)
                    put(Telephony.Sms.DATE, s.date); put(Telephony.Sms.DATE_SENT, s.dateSent)
                    put(Telephony.Sms.TYPE, s.type); put(Telephony.Sms.READ, s.read)
                    put(Telephony.Sms.SEEN, 1); put(Telephony.Sms.STATUS, s.status)
                }
                val uri = cr.insert(Telephony.Sms.CONTENT_URI, v)
                if ((uri?.lastPathSegment?.toLongOrNull() ?: -1L) > 0) addedSms++
                // First write refused (fake ".../0" uri): not the default SMS app.
                else if (addedSms == 0) return Result(false, error = "not_default")
            } catch (e: Exception) {
                if (addedSms == 0) return Result(false, error = "not_default")
            }
        }
        for (m in mms) {
            done++
            if (done % 10 == 0) progress("restore", done, total)
            if (!existingMms.add(BackupCodec.mmsKey(m))) { skipped++; continue }
            try {
                val recipients = m.addresses.map { it.first }.filter { it.isNotBlank() }.toSet()
                val threadAddrs = if (m.box == 1) {
                    // Received: sender (+ other group members, best effort).
                    setOfNotNull(m.from) + m.addresses.filter { it.second == 130 }.map { it.first }
                } else m.addresses.filter { it.second == 151 }.map { it.first }.toSet()
                val threadId = Telephony.Threads.getOrCreateThreadId(context,
                    threadAddrs.ifEmpty { recipients }.ifEmpty { setOf("MMS") })
                val v = ContentValues().apply {
                    put(Telephony.Mms.THREAD_ID, threadId)
                    put(Telephony.Mms.DATE, m.date / 1000); put(Telephony.Mms.DATE_SENT, m.dateSent / 1000)
                    put(Telephony.Mms.MESSAGE_BOX, m.box); put(Telephony.Mms.READ, m.read); put(Telephony.Mms.SEEN, 1)
                    put(Telephony.Mms.MESSAGE_TYPE, if (m.box == 1) 132 else 128)
                    put(Telephony.Mms.MMS_VERSION, 0x12)
                    put(Telephony.Mms.CONTENT_TYPE, m.contentType ?: "application/vnd.wap.multipart.related")
                    m.subject?.let { put(Telephony.Mms.SUBJECT, it); put(Telephony.Mms.SUBJECT_CHARSET, 106) }
                    m.messageId?.let { put(Telephony.Mms.MESSAGE_ID, it) }
                    put(Telephony.Mms.TEXT_ONLY, if (m.parts.all { it.file == null }) 1 else 0)
                }
                val uri = cr.insert(Telephony.Mms.CONTENT_URI, v) ?: continue
                val id = uri.lastPathSegment?.toLongOrNull() ?: continue
                if (id <= 0) continue
                val partUri = Uri.parse("content://mms/$id/part")
                var seq = 0
                for (p in m.parts) {
                    val pv = ContentValues().apply {
                        put(Telephony.Mms.Part.SEQ, if (p.contentType == "application/smil") -1 else seq++)
                        put(Telephony.Mms.Part.CONTENT_TYPE, p.contentType)
                        p.name?.let { put(Telephony.Mms.Part.NAME, it) }
                        p.contentLocation?.let { put(Telephony.Mms.Part.CONTENT_LOCATION, it) }
                        p.contentId?.let { put(Telephony.Mms.Part.CONTENT_ID, it) }
                        if (p.charset > 0) put(Telephony.Mms.Part.CHARSET, p.charset)
                        p.text?.let { put(Telephony.Mms.Part.TEXT, it) }
                    }
                    val pu = cr.insert(partUri, pv)
                    val data = p.file?.let { archive.parts[it] }
                    if (pu != null && data != null) cr.openOutputStream(pu)?.use { it.write(data) }
                }
                val addrUri = Uri.parse("content://mms/$id/addr")
                for ((a, t) in m.addresses) {
                    cr.insert(addrUri, ContentValues().apply {
                        put(Telephony.Mms.Addr.ADDRESS, a); put(Telephony.Mms.Addr.TYPE, t)
                        put(Telephony.Mms.Addr.CHARSET, 106)
                    })
                }
                addedMms++
            } catch (e: Exception) {
                Log.w(SmsStore.TAG, "restore mms failed: ${e.javaClass.simpleName}")
            }
        }
        // Settings last (PIN material is never in a backup).
        archive.settings?.let { json ->
            try {
                val ed = context.getSharedPreferences("neon_message_settings", Context.MODE_PRIVATE).edit()
                for ((k, v) in BackupCodec.parseSettings(json)) {
                    when (v) {
                        is Boolean -> ed.putBoolean(k, v)
                        is Int -> ed.putInt(k, v)
                        is Long -> ed.putLong(k, v)
                        is Float -> ed.putFloat(k, v)
                        is Set<*> -> ed.putStringSet(k, v.map { it.toString() }.toSet())
                        else -> ed.putString(k, v.toString())
                    }
                }
                ed.apply()
            } catch (e: Exception) {}
        }
        progress("restore", total, total)
        return Result(true, addedSms, addedMms, skipped)
    }
}
