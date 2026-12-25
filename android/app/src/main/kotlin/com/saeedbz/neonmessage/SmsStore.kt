package com.saeedbz.neonmessage

import android.app.NotificationManager
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import android.util.Log
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * Every write of an SMS into the Telephony provider goes through here, so
 * no message is ever lost.
 *
 * Root cause of the 1.3.1/1.3.2 "notification but no message" bug: the
 * incoming insert was gated on a default-SMS-app check that is unreliable
 * on Xiaomi HyperOS, so it was skipped. Now:
 *  - writes are always attempted (receiving SMS_DELIVER / WAP_PUSH_DELIVER
 *    already proves we are the default app; elsewhere the provider itself
 *    decides),
 *  - a write counts as failed on an exception, a null uri, or a uri whose
 *    id is <= 0 (Android's ContentProvider answers a write that AppOps
 *    rejects with a fake ".../0" uri instead of throwing),
 *  - a failed write is kept in an app-local fallback store (SharedPreferences
 *    JSON list "neon_pending_sms"), retried on every app start/resume and on
 *    every later incoming SMS, and removed once it is in the provider (or
 *    found there already, e.g. a sent SMS the system recorded itself),
 *  - until then the pending entries are merged into the threads/messages
 *    returned to Dart (see MainActivity.getThreads/getMessages).
 *
 * Failures are logged with tag "NeonSms" and the exception class only —
 * never addresses or message content.
 */
internal object SmsStore {

    const val TAG = "NeonSms"
    private const val PREFS = "neon_pending_sms"
    private const val KEY = "items"
    private const val KEY_SEQ = "seq"
    const val TYPE_INBOX = 1
    const val TYPE_SENT = 2
    const val TYPE_OUTBOX = 4
    const val TYPE_FAILED = 5
    /** Tolerance when matching a pending entry against a provider row. */
    private const val MATCH_WINDOW_MS = 10 * 60 * 1000L

    /** Called (on the main thread) when the fallback store changed. */
    @Volatile
    var listener: (() -> Unit)? = null

    private val lock = Any()

    class Pending(
        val id: Long,
        val address: String,
        val body: String,
        val date: Long,
        val dateSent: Long,
        val subId: Int,
        var type: Int,
        var read: Boolean,
        val mms: Boolean,
        var status: Int = -1
    ) {
        fun toJson(): JSONObject = JSONObject().apply {
            put("id", id); put("address", address); put("body", body)
            put("date", date); put("dateSent", dateSent); put("subId", subId)
            put("type", type); put("read", read); put("mms", mms); put("status", status)
        }

        fun toMessageMap(): Map<String, Any?> = mapOf(
            "id" to id,
            "body" to body,
            "date" to date,
            "mine" to (type != TYPE_INBOX),
            "status" to when {
                type == TYPE_FAILED -> "failed"
                type == TYPE_OUTBOX -> "sending"
                status == SmsSender.STATUS_COMPLETE -> "delivered"
                status == SmsSender.STATUS_FAILED -> "failed"
                else -> "sent"
            },
            "pending" to true
        )

        companion object {
            fun fromJson(o: JSONObject) = Pending(
                o.optLong("id"), o.optString("address"), o.optString("body"),
                o.optLong("date"), o.optLong("dateSent"), o.optInt("subId", -1),
                o.optInt("type", TYPE_INBOX), o.optBoolean("read", false),
                o.optBoolean("mms", false), o.optInt("status", -1)
            )
        }
    }

    fun phoneKey(number: String): String {
        val d = number.filter { it.isDigit() }
        return if (d.length > 9) d.takeLast(9) else if (d.isEmpty()) number.trim().lowercase() else d
    }

    fun sameAddress(a: String, b: String): Boolean {
        if (a == b) return true
        val ka = phoneKey(a.substringBefore(","))
        return ka.isNotEmpty() && ka == phoneKey(b.substringBefore(","))
    }

    // ------------------------------------------------------------------
    // Provider writes
    // ------------------------------------------------------------------

    private fun idOf(uri: Uri?): Long = uri?.lastPathSegment?.toLongOrNull() ?: -1L

    /**
     * One provider insert into Inbox or Sent, retried without the
     * subscription column. Returns (msgId, threadId) or null on failure.
     */
    private fun rawInsert(
        context: Context, address: String, body: String, date: Long,
        dateSent: Long, subId: Int, type: Int, read: Boolean, status: Int = -1
    ): Pair<Long, Long>? {
        val target = when (type) {
            TYPE_INBOX -> Telephony.Sms.Inbox.CONTENT_URI
            TYPE_OUTBOX -> Telephony.Sms.Outbox.CONTENT_URI
            else -> Telephony.Sms.Sent.CONTENT_URI
        }
        val values = ContentValues().apply {
            put(Telephony.Sms.ADDRESS, address)
            put(Telephony.Sms.BODY, body)
            put(Telephony.Sms.DATE, date)
            if (dateSent > 0) put(Telephony.Sms.DATE_SENT, dateSent)
            put(Telephony.Sms.READ, if (read) 1 else 0)
            put(Telephony.Sms.SEEN, if (read) 1 else 0)
            put(Telephony.Sms.TYPE, type)
            if (type != TYPE_INBOX) put(Telephony.Sms.STATUS, status)
            if (subId >= 0) put(Telephony.Sms.SUBSCRIPTION_ID, subId)
        }
        var failure = "null_uri"
        var uri: Uri? = try {
            context.contentResolver.insert(target, values)
        } catch (e: Exception) {
            failure = e.javaClass.simpleName; null
        }
        if (idOf(uri) <= 0 && values.containsKey(Telephony.Sms.SUBSCRIPTION_ID)) {
            values.remove(Telephony.Sms.SUBSCRIPTION_ID)
            uri = try {
                context.contentResolver.insert(target, values)
            } catch (e: Exception) {
                failure = e.javaClass.simpleName; null
            }
        }
        if (idOf(uri) <= 0 && type != TYPE_INBOX) {
            // Some vendor providers reject the box uri; the generic one
            // takes the TYPE column as given.
            uri = try {
                context.contentResolver.insert(Telephony.Sms.CONTENT_URI, values)
            } catch (e: Exception) {
                failure = e.javaClass.simpleName; null
            }
        }
        val id = idOf(uri)
        if (id <= 0) {
            if (uri != null) failure = "rejected_uri"
            Log.w(TAG, "provider insert failed (type=$type): $failure")
            return null
        }
        var threadId = -1L
        try {
            context.contentResolver.query(
                uri!!, arrayOf(Telephony.Sms.THREAD_ID), null, null, null
            )?.use { c -> if (c.moveToFirst()) threadId = c.getLong(0) }
        } catch (e: Exception) {
            Log.w(TAG, "thread lookup failed: ${e.javaClass.simpleName}")
        }
        return id to threadId
    }

    /** True when the provider already holds this message (e.g. auto-written by the system). */
    private fun existsInProvider(context: Context, p: Pending): Boolean {
        val boxType = if (p.type == TYPE_INBOX) 1 else 2
        val sel = "${Telephony.Sms.BODY} = ? AND ${Telephony.Sms.TYPE} IN (?, ?, ?, ?) AND " +
            "${Telephony.Sms.DATE} BETWEEN ? AND ?"
        val types = if (boxType == 1) arrayOf("1", "1", "1", "1") else arrayOf("2", "4", "5", "6")
        val args = arrayOf(p.body, *types,
            (p.date - MATCH_WINDOW_MS).toString(), (p.date + MATCH_WINDOW_MS).toString())
        return try {
            context.contentResolver.query(
                Telephony.Sms.CONTENT_URI, arrayOf(Telephony.Sms.ADDRESS), sel, args, null
            )?.use { c ->
                while (c.moveToNext()) {
                    if (sameAddress(c.getString(0) ?: "", p.address)) return true
                }
                false
            } ?: false
        } catch (e: Exception) {
            false
        }
    }

    /**
     * Incoming SMS: always written to the provider (DATE = now, DATE_SENT
     * = network timestamp, READ/SEEN = 0). On failure it goes to the
     * fallback store. Returns (msgId, threadId), (-1,-1) when pending.
     */
    fun storeIncoming(
        context: Context, address: String, body: String, dateSent: Long, subId: Int,
        now: Long = System.currentTimeMillis()
    ): Pair<Long, Long> {
        rawInsert(context, address, body, now, dateSent, subId, TYPE_INBOX, false)
            ?.let { return it }
        addPending(context, address, body, now, dateSent, subId, TYPE_INBOX, false, false)
        return -1L to -1L
    }

    /**
     * An SMS we are about to send (app, notification reply, quick
     * response, timed): written as Outbox with [status] (32 = waiting for a
     * delivery report, -1 = none); SmsSender moves it to Sent / Failed.
     * Returns the provider id, or the negative fallback id.
     */
    fun recordOutgoing(context: Context, address: String, body: String, subId: Int, status: Int): Long {
        val now = System.currentTimeMillis()
        rawInsert(context, address, body, now, 0L, subId, TYPE_OUTBOX, true, status)
            ?.let { return it.first }
        return addPending(context, address, body, now, 0L, subId, TYPE_OUTBOX, true, false, status)
    }

    /** Local record of a sent MMS whose outbox row could not be written. */
    fun recordSentMmsPlaceholder(context: Context, address: String, body: String, subId: Int): Long =
        addPending(context, address, body, System.currentTimeMillis(), 0L, subId, TYPE_SENT, true, true)

    // ------------------------------------------------------------------
    // Fallback store
    // ------------------------------------------------------------------

    private fun loadLocked(context: Context): MutableList<Pending> {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null)
            ?: return mutableListOf()
        return try {
            val a = JSONArray(raw)
            MutableList(a.length()) { Pending.fromJson(a.getJSONObject(it)) }
        } catch (e: Exception) {
            Log.w(TAG, "pending store unreadable: ${e.javaClass.simpleName}")
            mutableListOf()
        }
    }

    private fun saveLocked(context: Context, list: List<Pending>) {
        val a = JSONArray(); list.forEach { a.put(it.toJson()) }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(KEY, a.toString()).commit()
    }

    private fun addPending(
        context: Context, address: String, body: String, date: Long, dateSent: Long,
        subId: Int, type: Int, read: Boolean, mms: Boolean, status: Int = -1
    ): Long {
        val id: Long
        synchronized(lock) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val seq = prefs.getLong(KEY_SEQ, 0L) + 1
            val list = loadLocked(context)
            list.add(Pending(-seq, address, body, date, dateSent, subId, type, read, mms, status))
            // One atomic edit for both the sequence counter and the pending
            // list (two synchronous commits could interleave with another
            // writer and lose a message).
            val a = JSONArray(); list.forEach { a.put(it.toJson()) }
            prefs.edit()
                .putLong(KEY_SEQ, seq)
                .putString(KEY, a.toString())
                .commit()
            id = -seq // negative = local id, never clashes with provider _id
        }
        notifyChanged()
        return id
    }

    fun all(context: Context): List<Pending> = synchronized(lock) { loadLocked(context) }

    fun hasPending(context: Context): Boolean = all(context).isNotEmpty()

    fun forAddress(context: Context, address: String): List<Pending> =
        all(context).filter { sameAddress(it.address, address) }

    fun setType(context: Context, id: Long, type: Int) {
        synchronized(lock) {
            val list = loadLocked(context)
            list.firstOrNull { it.id == id }?.type = type
            saveLocked(context, list)
        }
        notifyChanged()
    }

    fun deleteById(context: Context, id: Long): Boolean {
        val removed = synchronized(lock) {
            val list = loadLocked(context)
            val r = list.removeAll { it.id == id }
            if (r) saveLocked(context, list)
            r
        }
        if (removed) notifyChanged()
        return removed
    }

    fun setStatus(context: Context, id: Long, status: Int) {
        synchronized(lock) {
            val list = loadLocked(context)
            list.firstOrNull { it.id == id }?.status = status
            saveLocked(context, list)
        }
        notifyChanged()
    }

    fun markRead(context: Context, address: String?) {
        if (address.isNullOrBlank()) return
        var changed = false
        synchronized(lock) {
            val list = loadLocked(context)
            for (p in list) if (!p.read && sameAddress(p.address, address)) { p.read = true; changed = true }
            if (changed) saveLocked(context, list)
        }
        if (changed) notifyChanged()
    }

    /** Remove pending entries of [address] (all, or those with [body]). */
    fun delete(context: Context, address: String?, body: String?, newestInboxOnly: Boolean = false) {
        if (address.isNullOrBlank()) return
        var changed = false
        synchronized(lock) {
            val list = loadLocked(context)
            val match = list.filter {
                sameAddress(it.address, address) && (body == null || it.body == body) &&
                    (!newestInboxOnly || it.type == TYPE_INBOX)
            }
            val drop = if (newestInboxOnly) match.maxByOrNull { it.date }?.let { listOf(it) } ?: emptyList()
            else match
            if (drop.isNotEmpty()) { list.removeAll(drop.toSet()); saveLocked(context, list); changed = true }
        }
        if (changed) notifyChanged()
    }

    /**
     * Retries every pending SMS (not MMS placeholders) into the provider;
     * removes it on success or when the provider already has it. Call off
     * the main thread. Returns true when the store changed.
     */
    fun flushPending(context: Context): Boolean {
        val snapshot = all(context)
        if (snapshot.isEmpty()) return false
        val done = HashSet<Long>()
        for (p in snapshot) {
            if (p.mms) continue
            if (existsInProvider(context, p)) { done.add(p.id); continue }
            if (p.type == TYPE_FAILED) continue
            val r = rawInsert(context, p.address, p.body, p.date, p.dateSent, p.subId,
                p.type, p.read, p.status)
            if (r != null) {
                done.add(p.id)
                if (p.type != TYPE_INBOX) SmsSender.remap(context, p.id, r.first)
            }
        }
        if (done.isEmpty()) return false
        synchronized(lock) {
            val list = loadLocked(context)
            list.removeAll { it.id in done }
            saveLocked(context, list)
        }
        notifyChanged()
        return true
    }

    /**
     * One-time rescue for messages lost by 1.3.1/1.3.2: their incoming
     * notifications (MessagingStyle, sender + body) may still be in the
     * shade. Any such message that is neither in the provider nor pending
     * is stored now. Notifications posted by 1.3.3+ carry EXTRA_STORED and
     * are skipped. Call off the main thread.
     */
    fun recoverFromNotifications(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        val active = try { nm.activeNotifications } catch (e: Exception) { return } ?: return
        val generic = setOf("New message", "پیامک جدید", "رسالة جديدة")
        for (sbn in active) {
            try {
                val n = sbn.notification ?: continue
                if (n.extras?.getBoolean(SmsNotifier.EXTRA_STORED, false) == true) continue
                val style = NotificationCompat.MessagingStyle
                    .extractMessagingStyleFromNotification(n) ?: continue
                for (m in style.messages) {
                    val sender = m.person?.name?.toString() ?: continue
                    val body = m.text?.toString() ?: continue
                    if (sender.isBlank() || body.isEmpty() || body in generic) continue
                    if (sender == "Neon Message") continue
                    val probe = Pending(0, sender, body, m.timestamp, m.timestamp, -1, TYPE_INBOX, false, false)
                    if (existsInProvider(context, probe)) continue
                    if (all(context).any { it.body == body && sameAddress(it.address, sender) }) continue
                    storeIncoming(context, sender, body, m.timestamp, -1, now = m.timestamp)
                }
            } catch (e: Exception) {
                Log.w(TAG, "notification recovery failed: ${e.javaClass.simpleName}")
            }
        }
    }

    private fun notifyChanged() {
        val l = listener ?: return
        Handler(Looper.getMainLooper()).post { try { l() } catch (e: Exception) {} }
    }
}
