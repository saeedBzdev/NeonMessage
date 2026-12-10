package com.saeedbz.neonmessage

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Telephony
import android.telephony.SmsManager
import android.telephony.SmsMessage
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

/**
 * Every outgoing text SMS (app send, notification reply, timed send,
 * quick response) goes through [SmsSender.send], so all of them get real
 * sent + delivery tracking:
 *
 *  1. The message is written first as Outbox (TYPE=4) with STATUS=32
 *     (pending) when delivery reports are on, -1 otherwise. A rejected
 *     write lands in the SmsStore fallback (negative id).
 *  2. One sentIntent per part (always) and one deliveryIntent per part
 *     (only when delivery reports are on), each with its own requestCode
 *     and an explicit component, carrying only the row id / track key.
 *  3. [SmsSentReceiver]: all parts RESULT_OK -> TYPE=2 (Sent); any error
 *     -> TYPE=5 (Failed) + ERROR_CODE.
 *  4. [DeliveryReceiver]: SmsMessage.createFromPdu(pdu, format).status
 *     -> STATUS 0 (complete) / 32 (pending) / 64 (failed); a multipart
 *     message is complete only when every part is.
 *  5. Each provider update fires the content observer in MainActivity
 *     ("smsChanged" to Dart) and fallback rows notify SmsStore.listener,
 *     so an open chat updates live.
 *
 * The PendingIntents are FLAG_MUTABLE on Android 12+: the telephony stack
 * delivers the delivery-report "pdu"/"format" and the sent "errorCode" as
 * fill-in extras, and an IMMUTABLE PendingIntent silently drops them (that
 * is one reason 1.3.x could never show a delivery status). They are
 * explicit (setClass), so the mutability is safe and allowed on API 34+.
 */
internal object SmsSender {

    const val ACTION_SENT = "com.saeedbz.neonmessage.SMS_SENT"
    const val EXTRA_KEY = "neon_track"
    const val EXTRA_PART = "neon_part"

    const val STATUS_NONE = -1
    const val STATUS_COMPLETE = 0
    const val STATUS_PENDING = 32
    const val STATUS_FAILED = 64

    private const val PREFS = "neon_sms_track"
    private const val KEY_SEQ = "seq"
    private const val MAX_AGE_MS = 3L * 24 * 60 * 60 * 1000
    private const val UNKNOWN = -2
    private val lock = Any()

    /** The "Delivery reports" switch written by Dart (key deliveryReports, default on). */
    fun deliveryReportsOn(context: Context): Boolean = try {
        context.getSharedPreferences("neon_message_settings", Context.MODE_PRIVATE)
            .getBoolean("deliveryReports", true)
    } catch (e: Exception) {
        true
    }

    /**
     * Sends [text] to [address] with tracking. [deliveryReports] null =
     * read the saved setting. Returns false when the SMS could not be
     * handed to the radio (the row is then marked Failed).
     */
    fun send(
        context: Context, sm: SmsManager, address: String, text: String,
        subId: Int, deliveryReports: Boolean? = null
    ): Boolean {
        val app = context.applicationContext
        val delivery = deliveryReports ?: deliveryReportsOn(app)
        val parts = try { sm.divideMessage(text) } catch (e: Exception) { arrayListOf(text) }
        val n = parts.size.coerceAtLeast(1)
        val rowId = SmsStore.recordOutgoing(app, address, text, subId,
            if (delivery) STATUS_PENDING else STATUS_NONE)
        val key = newTrack(app, rowId, n, delivery)
        return try {
            val sent = ArrayList<PendingIntent?>(n)
            val deliv = if (delivery) ArrayList<PendingIntent?>(n) else null
            for (i in 0 until n) {
                sent.add(pending(app, SmsSentReceiver::class.java, ACTION_SENT, key, i, 0))
                deliv?.add(pending(app, DeliveryReceiver::class.java,
                    MainActivity.ACTION_SMS_DELIVERED, key, i, 1))
            }
            if (n <= 1) {
                sm.sendTextMessage(address, null, text, sent[0], deliv?.get(0))
            } else {
                sm.sendMultipartTextMessage(address, null, parts, sent, deliv)
            }
            true
        } catch (e: Exception) {
            Log.w(SmsStore.TAG, "send failed: ${e.javaClass.simpleName}")
            writeType(app, rowId, SmsStore.TYPE_FAILED, SmsManager.RESULT_ERROR_GENERIC_FAILURE)
            false
        }
    }

    private fun pending(
        context: Context, cls: Class<*>, action: String, key: Long, part: Int, kind: Int
    ): PendingIntent {
        val intent = Intent(action).setClass(context, cls)
            .putExtra(EXTRA_KEY, key).putExtra(EXTRA_PART, part)
        // Unique per send/part/kind: key * 512 + part * 2 + kind (wraps safely).
        val requestCode = ((key * 512 + part * 2L + kind) and 0x7fffffffL).toInt()
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
        return PendingIntent.getBroadcast(context, requestCode, intent, flags)
    }

    // ------------------------------------------------------------------
    // Track store: key -> {id, n, d, sent[], deliv[], at}
    // ------------------------------------------------------------------

    private fun newTrack(context: Context, rowId: Long, n: Int, delivery: Boolean): Long =
        synchronized(lock) {
            val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val key = p.getLong(KEY_SEQ, 0L) + 1
            val now = System.currentTimeMillis()
            val e = p.edit().putLong(KEY_SEQ, key)
            // Drop stale tracks.
            for ((k, v) in p.all) {
                if (!k.startsWith("t_") || v !is String) continue
                val at = try { JSONObject(v).optLong("at") } catch (x: Exception) { 0L }
                if (now - at > MAX_AGE_MS) e.remove(k)
            }
            val o = JSONObject().put("id", rowId).put("n", n).put("d", delivery).put("at", now)
                .put("sent", JSONArray(List(n) { UNKNOWN }))
                .put("deliv", JSONArray(List(n) { UNKNOWN }))
            e.putString("t_$key", o.toString()).commit()
            key
        }

    /** Applies [f] to the track and saves it; returns the updated track (or null). */
    private fun update(context: Context, key: Long, f: (JSONObject) -> Unit): JSONObject? {
        synchronized(lock) {
            val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val raw = p.getString("t_$key", null) ?: return null
            val o = try { JSONObject(raw) } catch (e: Exception) { return null }
            f(o)
            p.edit().putString("t_$key", o.toString()).commit()
            return o
        }
    }

    /** A fallback row flushed into the provider got a real id. */
    fun remap(context: Context, oldId: Long, newId: Long) {
        synchronized(lock) {
            val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val e = p.edit()
            for ((k, v) in p.all) {
                if (!k.startsWith("t_") || v !is String) continue
                try {
                    val o = JSONObject(v)
                    if (o.optLong("id") == oldId) e.putString(k, o.put("id", newId).toString())
                } catch (x: Exception) {}
            }
            e.commit()
        }
    }

    // ------------------------------------------------------------------
    // Results
    // ------------------------------------------------------------------

    fun onSent(context: Context, key: Long, part: Int, resultCode: Int, errorCode: Int) {
        val ok = resultCode == Activity.RESULT_OK
        val o = update(context, key) { o ->
            val a = o.getJSONArray("sent")
            if (part in 0 until a.length()) a.put(part, if (ok) 0 else resultCode)
            if (!ok) o.put("err", if (errorCode != -1) errorCode else resultCode)
        } ?: return
        val a = o.getJSONArray("sent")
        val id = o.optLong("id")
        val states = List(a.length()) { a.getInt(it) }
        when {
            states.any { it != 0 && it != UNKNOWN } ->
                writeType(context, id, SmsStore.TYPE_FAILED, o.optInt("err", resultCode))
            states.all { it == 0 } -> writeType(context, id, SmsStore.TYPE_SENT, null)
        }
    }

    fun onDelivered(context: Context, key: Long, part: Int, status: Int) {
        val o = update(context, key) { o ->
            val a = o.getJSONArray("deliv")
            if (part in 0 until a.length()) a.put(part, status)
        } ?: return
        val a = o.getJSONArray("deliv")
        val states = List(a.length()) { a.getInt(it) }
        val total = when {
            states.any { it == STATUS_FAILED } -> STATUS_FAILED
            states.all { it == STATUS_COMPLETE } -> STATUS_COMPLETE
            else -> STATUS_PENDING
        }
        writeStatus(context, o.optLong("id"), total)
    }

    /** Maps a status report PDU to STATUS 0 / 32 / 64. */
    fun parseStatus(intent: Intent, resultCode: Int): Int {
        val pdu = intent.getByteArrayExtra("pdu")
        if (pdu == null) {
            // Some OEM stacks report without the PDU: trust the result code.
            return if (resultCode == Activity.RESULT_OK) STATUS_COMPLETE else STATUS_FAILED
        }
        val format = intent.getStringExtra("format") ?: "3gpp"
        val parsed: SmsMessage? = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                SmsMessage.createFromPdu(pdu, format)
            } else {
                @Suppress("DEPRECATION")
                SmsMessage.createFromPdu(pdu)
            }
        } catch (e: Exception) {
            null
        }
        val msg = parsed
            ?: return if (resultCode == Activity.RESULT_OK) STATUS_COMPLETE else STATUS_PENDING
        val s = msg.status
        return if (format == "3gpp2") {
            // CDMA: error class in bits 24-25 (0 = none, 2 = temporary, 3 = permanent).
            when ((s shr 24) and 0x03) {
                0 -> STATUS_COMPLETE
                2 -> STATUS_PENDING
                else -> STATUS_FAILED
            }
        } else {
            // GSM TP-Status: 0x00-0x1F done, 0x20-0x3F still trying, >= 0x40 failed.
            when {
                s < 0x20 -> STATUS_COMPLETE
                s < 0x40 -> STATUS_PENDING
                else -> STATUS_FAILED
            }
        }
    }

    private fun writeType(context: Context, id: Long, type: Int, errorCode: Int?) {
        if (id < 0) { SmsStore.setType(context, id, type); return }
        if (id == 0L) return
        val v = ContentValues().apply {
            put(Telephony.Sms.TYPE, type)
            if (type == SmsStore.TYPE_SENT) put(Telephony.Sms.DATE_SENT, System.currentTimeMillis())
            if (errorCode != null) put(Telephony.Sms.ERROR_CODE, errorCode)
        }
        providerUpdate(context, id, v, "type")
    }

    private fun writeStatus(context: Context, id: Long, status: Int) {
        if (id < 0) { SmsStore.setStatus(context, id, status); return }
        if (id == 0L) return
        providerUpdate(context, id, ContentValues().apply { put(Telephony.Sms.STATUS, status) }, "status")
    }

    private fun providerUpdate(context: Context, id: Long, v: ContentValues, what: String) {
        try {
            val n = context.contentResolver.update(
                Uri.parse("content://sms/$id"), v, null, null)
            if (n <= 0) Log.w(SmsStore.TAG, "$what update matched no row")
            // Explicit nudge in case a vendor provider does not notify.
            context.contentResolver.notifyChange(Uri.parse("content://sms/$id"), null)
        } catch (e: Exception) {
            Log.w(SmsStore.TAG, "$what update failed: ${e.javaClass.simpleName}")
        }
    }
}

/** sentIntent result of every part (explicit, exported=false). */
class SmsSentReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != SmsSender.ACTION_SENT) return
        val key = intent.getLongExtra(SmsSender.EXTRA_KEY, -1L)
        if (key < 0) return
        val part = intent.getIntExtra(SmsSender.EXTRA_PART, 0)
        val code = resultCode
        val err = intent.getIntExtra("errorCode", -1)
        val pr = goAsync()
        Thread {
            try {
                SmsSender.onSent(context.applicationContext, key, part, code, err)
            } catch (e: Exception) {
                Log.w(SmsStore.TAG, "sent result failed: ${e.javaClass.simpleName}")
            } finally { pr.finish() }
        }.start()
    }
}
