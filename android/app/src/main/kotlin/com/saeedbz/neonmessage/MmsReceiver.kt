package com.saeedbz.neonmessage

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.util.Log

/**
 * Receives incoming MMS (WAP push) when Neon Message is the default SMS app.
 *
 * Declared in the manifest with android:permission="android.permission
 * .BROADCAST_WAP_PUSH" and the application/vnd.wap.mms-message mime type,
 * as Android requires for default-SMS eligibility.
 *
 * Since 1.3.5 the m-notification-ind is handed to MmsDownloader, which
 * stores a downloadable row and fetches the message through Android's MMS
 * service (auto-download setting, retries, "tap to download"). Only when
 * the provider refuses that row is the old fallback used: sender and
 * subject from the PDU stored as an "MMS message" SMS placeholder through
 * SmsStore, then notified like an SMS.
 * Receiving WAP_PUSH_DELIVER proves we are the default app, so there is no
 * default-app gate.
 */
class MmsReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.WAP_PUSH_DELIVER_ACTION) return
        val data = intent.getByteArrayExtra("data")
        val subId = intent.getIntExtra(
            "android.telephony.extra.SUBSCRIPTION_INDEX",
            intent.getIntExtra("subscription", -1)
        )
        val app = context.applicationContext
        val pending = goAsync()
        Thread {
            try {
                val info = try {
                    data?.let { MmsNotificationInd.parse(it) }
                } catch (e: Exception) {
                    Log.w(SmsStore.TAG, "MMS notification parse failed: ${e.javaClass.simpleName}")
                    null
                }
                // Only m-notification-ind (0x82) announces a new message;
                // delivery / read reports are not stored.
                if (info != null && info.messageType != 0 && info.messageType != 0x82) return@Thread
                // 1.3.5: real download (MmsDownloader). Only when the
                // provider refuses the downloadable row do we fall back to
                // the text placeholder below.
                val full = try { data?.let { MmsPduParser.parse(it) } } catch (e: Exception) { null }
                if (full != null && full.messageType == MmsPduParser.TYPE_NOTIFICATION_IND &&
                    MmsDownloader.onNotificationInd(app, full, subId)) {
                    try { SmsStore.flushPending(app) } catch (e: Exception) {}
                    return@Thread
                }
                val sender = info?.from?.takeIf { it.isNotBlank() } ?: "MMS"
                val body = if (info?.subject.isNullOrBlank()) "MMS message"
                else "MMS message: ${info!!.subject}"
                val now = System.currentTimeMillis()
                val (msgId, threadId) = SmsStore.storeIncoming(app, sender, body, now, subId, now)
                SmsNotifier.notifyIncoming(
                    app, sender, body, msgId, threadId, subId,
                    withActions = sender != "MMS", timestamp = now
                )
                try { SmsStore.flushPending(app) } catch (e: Exception) {}
            } catch (e: Exception) {
                Log.w(SmsStore.TAG, "MMS receive failed: ${e.javaClass.simpleName}")
            } finally {
                pending.finish()
            }
        }.start()
    }
}

/**
 * Minimal WSP/MMS header reader for m-notification-ind: message type,
 * From (0x89) and Subject (0x96). Unknown headers are skipped with the
 * generic WSP value rules (short int / text / value-length).
 */
internal object MmsNotificationInd {
    class Info(val messageType: Int, val from: String?, val subject: String?)

    fun parse(pdu: ByteArray): Info {
        var i = 0
        var type = 0
        var from: String? = null
        var subject: String? = null
        fun u(k: Int) = pdu[k].toInt() and 0xFF
        fun uintvar(): Int {
            var v = 0
            while (i < pdu.size) {
                val b = u(i++); v = (v shl 7) or (b and 0x7F)
                if (b and 0x80 == 0) break
            }
            return v
        }
        fun text(): String {
            val start = if (i < pdu.size && u(i) == 0x7F) i + 1 else i // quote
            var e = start
            while (e < pdu.size && u(e) != 0) e++
            val s = String(pdu, start, e - start, Charsets.UTF_8)
            i = minOf(e + 1, pdu.size)
            return s
        }
        /** Length of a value-length prefixed block, or -1 if not one. */
        fun valueLength(): Int {
            val b = u(i)
            return when {
                b <= 30 -> { i++; b }
                b == 31 -> { i++; uintvar() }
                else -> -1
            }
        }
        fun skipValue() {
            if (i >= pdu.size) return
            val b = u(i)
            when {
                b >= 0x80 -> i++
                b <= 31 -> { val l = valueLength(); i = minOf(i + l, pdu.size) }
                else -> text()
            }
        }
        /** Encoded-string-value: text, or value-length + charset + text. */
        fun encodedString(): String {
            val l = valueLength()
            if (l < 0) return text()
            val end = minOf(i + l, pdu.size)
            if (i < end && u(i) >= 0x80) i++ else if (i < end) { val cl = valueLength(); if (cl > 0) i += cl }
            val s = if (i < end) {
                var e = i
                while (e < end && u(e) != 0) e++
                val st = if (u(i) == 0x7F) i + 1 else i
                String(pdu, st, maxOf(0, e - st), Charsets.UTF_8)
            } else ""
            i = end
            return s
        }
        while (i < pdu.size) {
            val h = u(i++)
            if (h < 0x80) { // application header: name text + value text
                i--; text(); text(); continue
            }
            when (h and 0x7F) {
                0x0C -> { type = if (i < pdu.size) u(i++) else 0 }
                0x09 -> { // From: value-length (0x80 address-present + enc-string | 0x81 insert-token)
                    val l = valueLength()
                    if (l < 0) { skipValue(); continue }
                    val end = minOf(i + l, pdu.size)
                    if (i < end && u(i) == 0x80) { i++; from = encodedString() }
                    i = end
                }
                0x16 -> subject = encodedString()
                else -> skipValue()
            }
        }
        from = from?.substringBefore("/TYPE=")?.trim()
        return Info(type, from, subject)
    }
}
