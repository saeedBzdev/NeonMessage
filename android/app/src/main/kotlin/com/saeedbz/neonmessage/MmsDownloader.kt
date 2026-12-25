package com.saeedbz.neonmessage

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Telephony
import android.telephony.SubscriptionManager
import android.util.Log
import androidx.core.content.FileProvider
import org.json.JSONObject
import java.io.File
import java.util.Locale

/**
 * Incoming MMS: WAP push (m-notification-ind) -> provider "notification"
 * row (m_type 130, inbox, shows as "Tap to download" in the chat) ->
 * SmsManager.downloadMultimediaMessage on the SIM it arrived on, into a
 * cache file shared through our FileProvider -> m-retrieve-conf parsed
 * (MmsPduParser) -> real inbox MMS (m_type 132, parts + addresses) ->
 * notification row removed -> notified like an SMS.
 *
 * The network side is Android's own MMS service (carrier APN over mobile
 * data, also while on Wi-Fi), so Neon Message itself still needs no
 * INTERNET permission. Auto-download follows the "Auto-download MMS"
 * setting (default on). Failures retry automatically (30 s, then 2 min);
 * after that the bubble shows "Download failed · Tap to retry".
 *
 * Download state per notification row lives in SharedPreferences
 * "neon_mms_dl" (s_<rowId> -> {state, attempts, at}).
 */
internal object MmsDownloader {
    const val ACTION_DOWNLOADED = "com.saeedbz.neonmessage.MMS_DOWNLOADED"
    const val ACTION_RETRY = "com.saeedbz.neonmessage.MMS_DOWNLOAD_RETRY"
    private const val PREFS = "neon_mms_dl"
    private const val MAX_AUTO_ATTEMPTS = 3
    const val M_TYPE_NOTIFICATION = 130
    const val M_TYPE_RETRIEVE_CONF = 132

    const val STATE_IDLE = "download"       // waiting for a tap
    const val STATE_DOWNLOADING = "downloading"
    const val STATE_FAILED = "failed"
    const val STATE_EXPIRED = "expired"

    // ---------------------------------------------------------------- state

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun state(c: Context, id: Long): String {
        val raw = prefs(c).getString("s_$id", null) ?: return STATE_IDLE
        return try { JSONObject(raw).optString("state", STATE_IDLE) } catch (e: Exception) { STATE_IDLE }
    }

    private fun attempts(c: Context, id: Long): Int {
        val raw = prefs(c).getString("s_$id", null) ?: return 0
        return try { JSONObject(raw).optInt("attempts", 0) } catch (e: Exception) { 0 }
    }

    private fun setState(c: Context, id: Long, state: String, attempts: Int) {
        prefs(c).edit().putString("s_$id", JSONObject().apply {
            put("state", state); put("attempts", attempts); put("at", System.currentTimeMillis())
        }.toString()).apply()
    }

    private fun clearState(c: Context, id: Long) { prefs(c).edit().remove("s_$id").apply() }

    fun autoDownload(c: Context): Boolean = try {
        c.getSharedPreferences("neon_message_settings", Context.MODE_PRIVATE)
            .getBoolean("mmsAutoDownload", true)
    } catch (e: Exception) { true }

    // ------------------------------------------------------- WAP push entry

    /**
     * Handles one m-notification-ind. Returns true when it was taken care
     * of (stored as a downloadable row); false = caller should fall back to
     * the old text placeholder (provider refused the row).
     */
    fun onNotificationInd(context: Context, info: MmsPduParser.Pdu, subId: Int): Boolean {
        val location = info.contentLocation?.takeIf { it.isNotBlank() } ?: return false
        val from = info.from ?: "MMS"
        val cr = context.contentResolver
        // Carriers re-send pushes: the same content location is one message.
        try {
            cr.query(Telephony.Mms.CONTENT_URI, arrayOf(Telephony.Mms._ID),
                "${Telephony.Mms.CONTENT_LOCATION} = ?", arrayOf(location), null)?.use {
                if (it.moveToFirst()) return true
            }
        } catch (e: Exception) {}
        val id = try {
            val threadId = Telephony.Threads.getOrCreateThreadId(context, from)
            val now = System.currentTimeMillis() / 1000
            val v = ContentValues().apply {
                put(Telephony.Mms.THREAD_ID, threadId)
                put(Telephony.Mms.DATE, now)
                put(Telephony.Mms.MESSAGE_BOX, Telephony.Mms.MESSAGE_BOX_INBOX)
                put(Telephony.Mms.READ, 0)
                put(Telephony.Mms.SEEN, 0)
                put(Telephony.Mms.MESSAGE_TYPE, M_TYPE_NOTIFICATION)
                put(Telephony.Mms.MMS_VERSION, 0x12)
                put(Telephony.Mms.CONTENT_LOCATION, location)
                info.transactionId?.let { put(Telephony.Mms.TRANSACTION_ID, it) }
                if (info.messageSize > 0) put(Telephony.Mms.MESSAGE_SIZE, info.messageSize)
                if (info.expiry > 0) put(Telephony.Mms.EXPIRY,
                    if (info.expiryRelative) now + info.expiry else info.expiry)
                info.subject?.takeIf { it.isNotBlank() }?.let {
                    put(Telephony.Mms.SUBJECT, it); put(Telephony.Mms.SUBJECT_CHARSET, 106)
                }
                if (subId >= 0) put(Telephony.Mms.SUBSCRIPTION_ID, subId)
            }
            val uri = try { cr.insert(Telephony.Mms.Inbox.CONTENT_URI, v) } catch (e: Exception) {
                v.remove(Telephony.Mms.SUBSCRIPTION_ID); cr.insert(Telephony.Mms.Inbox.CONTENT_URI, v)
            }
            val rowId = uri?.lastPathSegment?.toLongOrNull() ?: -1L
            if (rowId > 0) {
                cr.insert(Uri.parse("content://mms/$rowId/addr"), ContentValues().apply {
                    put(Telephony.Mms.Addr.ADDRESS, from)
                    put(Telephony.Mms.Addr.TYPE, 137)
                    put(Telephony.Mms.Addr.CHARSET, 106)
                })
            }
            rowId
        } catch (e: Exception) {
            Log.w(SmsStore.TAG, "MMS notification insert failed: ${e.javaClass.simpleName}")
            -1L
        }
        if (id <= 0) return false
        if (autoDownload(context)) {
            start(context, id, auto = true)
        } else {
            setState(context, id, STATE_IDLE, 0)
            notifyPending(context, from, id)
        }
        return true
    }

    // ------------------------------------------------------------ download

    /** Starts (or restarts) the download of notification row [id]. */
    fun start(context: Context, id: Long, auto: Boolean): Boolean {
        val cr = context.contentResolver
        var location: String? = null
        var subId = -1
        var expiry = 0L
        try {
            cr.query(Uri.parse("content://mms/$id"),
                arrayOf(Telephony.Mms.CONTENT_LOCATION, Telephony.Mms.SUBSCRIPTION_ID,
                    Telephony.Mms.EXPIRY, Telephony.Mms.MESSAGE_TYPE),
                null, null, null)?.use { c ->
                if (c.moveToFirst() && c.getInt(3) == M_TYPE_NOTIFICATION) {
                    location = c.getString(0)
                    subId = if (c.isNull(1)) -1 else c.getInt(1)
                    expiry = c.getLong(2)
                }
            }
        } catch (e: Exception) {
            // Some providers have no sub_id column: retry without it.
            try {
                cr.query(Uri.parse("content://mms/$id"),
                    arrayOf(Telephony.Mms.CONTENT_LOCATION, Telephony.Mms.EXPIRY),
                    null, null, null)?.use { c ->
                    if (c.moveToFirst()) { location = c.getString(0); expiry = c.getLong(1) }
                }
            } catch (e2: Exception) {}
        }
        val loc = location ?: return false
        if (expiry > 0 && expiry < System.currentTimeMillis() / 1000) {
            setState(context, id, STATE_EXPIRED, attempts(context, id))
            return false
        }
        val attempt = if (auto) attempts(context, id) + 1 else 1
        setState(context, id, STATE_DOWNLOADING, attempt)
        val manager = SmsRole.smsManager(context, subId)
        if (manager == null) { fail(context, id, attempt); return false }
        val dir = File(context.cacheDir, "mms").apply { mkdirs() }
        val file = File(dir, "dl_$id.pdu")
        try { file.delete(); file.createNewFile() } catch (e: Exception) {}
        val uri = try {
            FileProvider.getUriForFile(context, SmsRole.fileAuthority(context), file)
        } catch (e: Exception) { fail(context, id, attempt); return false }
        for (pkg in listOf("com.android.phone", "com.android.mms.service")) {
            try {
                context.grantUriPermission(pkg, uri,
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (e: Exception) {}
        }
        val intent = Intent(context, MmsDownloadReceiver::class.java).apply {
            action = ACTION_DOWNLOADED
            putExtra("row", id)
            putExtra("path", file.absolutePath)
            putExtra("sub", subId)
            putExtra("attempt", attempt)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
        val pi = PendingIntent.getBroadcast(context,
            // Unique per message, in a space disjoint from the retry-alarm
            // request codes (rt*). String hashCode() collisions merged the
            // PendingIntents of different messages.
            (id and 0x3FFFFFFFL).toInt(), intent, flags)
        return try {
            manager.downloadMultimediaMessage(context, loc, uri, null, pi)
            true
        } catch (e: Exception) {
            Log.w(SmsStore.TAG, "MMS download start failed: ${e.javaClass.simpleName}")
            fail(context, id, attempt)
            false
        }
    }

    private fun fail(context: Context, id: Long, attempt: Int) {
        if (attempt < MAX_AUTO_ATTEMPTS) {
            setState(context, id, STATE_DOWNLOADING, attempt)
            scheduleRetry(context, id, if (attempt == 1) 30_000L else 120_000L)
        } else {
            setState(context, id, STATE_FAILED, attempt)
            val from = senderOf(context, id) ?: "MMS"
            notifyPending(context, from, id, failed = true)
        }
    }

    private fun scheduleRetry(context: Context, id: Long, delayMs: Long) {
        try {
            val am = context.getSystemService(AlarmManager::class.java) ?: return
            val i = Intent(context, MmsDownloadReceiver::class.java).apply {
                action = ACTION_RETRY; putExtra("row", id)
            }
            val pi = PendingIntent.getBroadcast(context,
                // Retry-alarm space: high bit region, disjoint from downloads.
                ((id and 0x3FFFFFFFL) + 0x40000000L).toInt(), i,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            am.set(AlarmManager.ELAPSED_REALTIME_WAKEUP, SystemClock.elapsedRealtime() + delayMs, pi)
        } catch (e: Exception) {}
    }

    /** Result of downloadMultimediaMessage (runs off the main thread). */
    fun onDownloaded(context: Context, intent: Intent, ok: Boolean) {
        val id = intent.getLongExtra("row", -1L)
        val path = intent.getStringExtra("path")
        val subId = intent.getIntExtra("sub", -1)
        val attempt = intent.getIntExtra("attempt", 1)
        if (id <= 0) return
        var bytes: ByteArray? = null
        try {
            if (path != null) {
                val f = File(path)
                if (f.exists() && f.length() > 0) bytes = f.readBytes()
                f.delete()
            }
        } catch (e: Exception) {}
        if (bytes == null || bytes.isEmpty()) {
            // Some builds hand the PDU back in the intent instead.
            bytes = intent.getByteArrayExtra("android.telephony.extra.MMS_DATA")
        }
        if (!ok || bytes == null || bytes.isEmpty()) {
            Log.w(SmsStore.TAG, "MMS download failed (attempt $attempt)")
            fail(context, id, attempt)
            return
        }
        val pdu = try { MmsPduParser.parse(bytes) } catch (e: Exception) { null }
        if (pdu == null || pdu.messageType != MmsPduParser.TYPE_RETRIEVE_CONF) {
            Log.w(SmsStore.TAG, "MMS download: not a retrieve-conf")
            fail(context, id, attempt)
            return
        }
        val fallbackFrom = senderOf(context, id)
        val stored = persistRetrieved(context, pdu, subId, fallbackFrom)
        val from = pdu.from ?: fallbackFrom ?: "MMS"
        if (stored.first > 0) {
            try { context.contentResolver.delete(Uri.parse("content://mms/$id"), null, null) } catch (e: Exception) {}
            clearState(context, id)
        } else {
            // Provider refused the message: keep its text as an SMS
            // placeholder so nothing is lost, drop the notification row.
            val text = MmsPduParser.summary(pdu).ifEmpty { "MMS message" }
            try { SmsStore.storeIncoming(context, from, text, System.currentTimeMillis(), subId) } catch (e: Exception) {}
            try { context.contentResolver.delete(Uri.parse("content://mms/$id"), null, null) } catch (e: Exception) {}
            clearState(context, id)
        }
        val body = MmsPduParser.summary(pdu).ifEmpty {
            when {
                pdu.parts.any { it.contentType.startsWith("image/") } -> "📷 MMS"
                pdu.parts.any { it.contentType.startsWith("audio/") } -> "🎵 MMS"
                pdu.parts.any { it.contentType.startsWith("video/") } -> "🎬 MMS"
                else -> "MMS"
            }
        }
        SmsNotifier.notifyIncoming(context, from, body, -1L, stored.second, subId,
            withActions = false,
            timestamp = if (pdu.date > 0) pdu.date * 1000 else System.currentTimeMillis())
    }

    private fun senderOf(context: Context, id: Long): String? = try {
        context.contentResolver.query(Uri.parse("content://mms/$id/addr"),
            arrayOf(Telephony.Mms.Addr.ADDRESS), "${Telephony.Mms.Addr.TYPE} = 137", null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
    } catch (e: Exception) { null }

    /** Own phone numbers (best effort; empty without READ_PHONE_STATE / numbers). */
    private fun ownNumbers(context: Context): Set<String> {
        val out = HashSet<String>()
        try {
            val sm = context.getSystemService(SubscriptionManager::class.java)
            @Suppress("MissingPermission", "DEPRECATION")
            sm?.activeSubscriptionInfoList?.forEach { info ->
                val n = try {
                    if (Build.VERSION.SDK_INT >= 33) sm.getPhoneNumber(info.subscriptionId) else info.number
                } catch (e: Exception) { null }
                if (!n.isNullOrBlank()) out.add(SmsStore.phoneKey(n))
            }
        } catch (e: Exception) {}
        return out
    }

    /**
     * Writes a downloaded m-retrieve-conf into the MMS inbox. Returns
     * (rowId, threadId); rowId <= 0 when the provider refused it. If the
     * same Message-ID is already stored (some OEM MMS services persist it
     * themselves) that row is returned instead of a duplicate.
     */
    fun persistRetrieved(
        context: Context, pdu: MmsPduParser.Pdu, subId: Int, fallbackFrom: String?
    ): Pair<Long, Long> {
        val cr = context.contentResolver
        val mid = pdu.messageId
        if (!mid.isNullOrBlank()) {
            try {
                cr.query(Telephony.Mms.CONTENT_URI,
                    arrayOf(Telephony.Mms._ID, Telephony.Mms.THREAD_ID),
                    "${Telephony.Mms.MESSAGE_ID} = ? AND ${Telephony.Mms.MESSAGE_TYPE} = $M_TYPE_RETRIEVE_CONF",
                    arrayOf(mid), null)?.use { if (it.moveToFirst()) return it.getLong(0) to it.getLong(1) }
            } catch (e: Exception) {}
        }
        return try {
            val from = pdu.from ?: fallbackFrom ?: "MMS"
            val own = ownNumbers(context)
            val others = (pdu.to + pdu.cc).filter { SmsStore.phoneKey(it) !in own }
            val recipients = LinkedHashSet<String>().apply {
                add(from)
                // One "To" is us; with several it is a group conversation.
                if (pdu.to.size + pdu.cc.size > 1) addAll(others.filter { !SmsStore.sameAddress(it, from) })
            }
            val threadId = Telephony.Threads.getOrCreateThreadId(context, recipients)
            val nowSec = System.currentTimeMillis() / 1000
            val hasMedia = pdu.parts.any { !it.isText && !it.isSmil }
            val v = ContentValues().apply {
                put(Telephony.Mms.THREAD_ID, threadId)
                put(Telephony.Mms.DATE, nowSec)
                if (pdu.date > 0) put(Telephony.Mms.DATE_SENT, pdu.date)
                put(Telephony.Mms.MESSAGE_BOX, Telephony.Mms.MESSAGE_BOX_INBOX)
                put(Telephony.Mms.READ, 0)
                put(Telephony.Mms.SEEN, 0)
                put(Telephony.Mms.MESSAGE_TYPE, M_TYPE_RETRIEVE_CONF)
                put(Telephony.Mms.MMS_VERSION, 0x12)
                put(Telephony.Mms.CONTENT_TYPE, pdu.contentType ?: "application/vnd.wap.multipart.related")
                pdu.transactionId?.let { put(Telephony.Mms.TRANSACTION_ID, it) }
                mid?.let { put(Telephony.Mms.MESSAGE_ID, it) }
                pdu.subject?.takeIf { it.isNotBlank() }?.let {
                    put(Telephony.Mms.SUBJECT, it); put(Telephony.Mms.SUBJECT_CHARSET, pdu.subjectCharset)
                }
                put(Telephony.Mms.TEXT_ONLY, if (hasMedia) 0 else 1)
                if (subId >= 0) put(Telephony.Mms.SUBSCRIPTION_ID, subId)
            }
            val uri = try { cr.insert(Telephony.Mms.Inbox.CONTENT_URI, v) } catch (e: Exception) {
                v.remove(Telephony.Mms.SUBSCRIPTION_ID); cr.insert(Telephony.Mms.Inbox.CONTENT_URI, v)
            }
            val id = uri?.lastPathSegment?.toLongOrNull() ?: -1L
            if (id <= 0) return -1L to threadId
            val partUri = Uri.parse("content://mms/$id/part")
            var seq = 0
            for ((n, p) in pdu.parts.withIndex()) {
                val pv = ContentValues().apply {
                    put(Telephony.Mms.Part.SEQ, if (p.isSmil) -1 else seq++)
                    put(Telephony.Mms.Part.CONTENT_TYPE, p.contentType)
                    val name = p.name ?: p.contentLocation ?: "part_$n"
                    put(Telephony.Mms.Part.NAME, name)
                    put(Telephony.Mms.Part.CONTENT_LOCATION, p.contentLocation ?: name)
                    put(Telephony.Mms.Part.CONTENT_ID, p.contentId ?: "<part$n>")
                    if (p.isText || p.isSmil) {
                        put(Telephony.Mms.Part.CHARSET, 106)
                        put(Telephony.Mms.Part.TEXT, p.text())
                    } else if (p.charset > 0) put(Telephony.Mms.Part.CHARSET, p.charset)
                }
                val pu = cr.insert(partUri, pv)
                if (pu != null && !p.isText && !p.isSmil) {
                    cr.openOutputStream(pu)?.use { it.write(p.data) }
                }
            }
            val addrUri = Uri.parse("content://mms/$id/addr")
            fun addr(a: String, type: Int) = cr.insert(addrUri, ContentValues().apply {
                put(Telephony.Mms.Addr.ADDRESS, a)
                put(Telephony.Mms.Addr.TYPE, type)
                put(Telephony.Mms.Addr.CHARSET, 106)
            })
            addr(from, 137)
            pdu.to.forEach { addr(it, 151) }
            pdu.cc.forEach { addr(it, 130) }
            id to threadId
        } catch (e: Exception) {
            Log.w(SmsStore.TAG, "MMS persist failed: ${e.javaClass.simpleName}")
            -1L to -1L
        }
    }

    // ------------------------------------------------------- notifications

    private fun tapToDownload(context: Context, failed: Boolean): String {
        val lang = try {
            context.getSharedPreferences("neon_message_settings", Context.MODE_PRIVATE)
                .getString("language", null)
        } catch (e: Exception) { null } ?: Locale.getDefault().language
        return when {
            lang.startsWith("fa") -> if (failed) "دانلود MMS ناموفق بود · برای تلاش دوباره بزنید" else "پیام MMS · برای دانلود بزنید"
            lang.startsWith("ar") -> if (failed) "فشل تنزيل MMS · اضغط لإعادة المحاولة" else "رسالة MMS · اضغط للتنزيل"
            lang.startsWith("tr") -> if (failed) "MMS indirilemedi · Tekrar denemek için dokunun" else "MMS mesajı · İndirmek için dokunun"
            lang.startsWith("ur") -> if (failed) "MMS ڈاؤن لوڈ ناکام · دوبارہ کوشش کے لیے ٹیپ کریں" else "MMS پیغام · ڈاؤن لوڈ کے لیے ٹیپ کریں"
            lang.startsWith("ps") -> if (failed) "MMS ښکته نه شو · بیا هڅې ته ټک وکړئ" else "MMS پیغام · د ښکته کولو لپاره ټک وکړئ"
            lang.startsWith("ku") -> if (failed) "داگرتنی MMS سەرکەوتوو نەبوو · بۆ دووبارە هەوڵدان دەست لێ بدە" else "نامەی MMS · بۆ داگرتن دەست لێ بدە"
            lang.startsWith("ru") -> if (failed) "MMS не загружено · нажмите, чтобы повторить" else "MMS · нажмите, чтобы загрузить"
            lang.startsWith("de") -> if (failed) "MMS-Download fehlgeschlagen · Tippen zum Wiederholen" else "MMS · Zum Herunterladen tippen"
            lang.startsWith("fr") -> if (failed) "Échec du téléchargement MMS · Touchez pour réessayer" else "MMS · Touchez pour télécharger"
            else -> if (failed) "MMS download failed · Tap to retry" else "MMS message · Tap to download"
        }
    }

    private fun notifyPending(context: Context, from: String, id: Long, failed: Boolean = false) {
        var threadId = -1L
        try {
            context.contentResolver.query(Uri.parse("content://mms/$id"),
                arrayOf(Telephony.Mms.THREAD_ID), null, null, null)
                ?.use { if (it.moveToFirst()) threadId = it.getLong(0) }
        } catch (e: Exception) {}
        SmsNotifier.notifyIncoming(context, from, tapToDownload(context, failed), -1L, threadId,
            -1, withActions = false)
    }
}

/** Download results + retry alarms (own explicit PendingIntents only). */
class MmsDownloadReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        when (intent.action) {
            MmsDownloader.ACTION_DOWNLOADED -> {
                val ok = resultCode == android.app.Activity.RESULT_OK
                val pending = goAsync()
                Thread {
                    try { MmsDownloader.onDownloaded(app, intent, ok) } catch (e: Exception) {
                        Log.w(SmsStore.TAG, "MMS download result failed: ${e.javaClass.simpleName}")
                    } finally { pending.finish() }
                }.start()
            }
            MmsDownloader.ACTION_RETRY -> {
                val id = intent.getLongExtra("row", -1L)
                if (id > 0) MmsDownloader.start(app, id, auto = true)
            }
        }
    }
}
