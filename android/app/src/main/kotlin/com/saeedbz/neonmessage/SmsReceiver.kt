package com.saeedbz.neonmessage

import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Telephony

/**
 * Receives incoming SMS when Neon Message is the default SMS app.
 *
 * Android only delivers SMS_DELIVER_ACTION to the default SMS app, and the
 * default app is responsible for writing the message into the Telephony
 * provider itself — if it doesn't, the message is lost for every app.
 * Declared in the manifest with android:permission="android.permission
 * .BROADCAST_SMS" so only the system can trigger it.
 */
class SmsReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_DELIVER_ACTION) return

        val messages = try {
            Telephony.Sms.Intents.getMessagesFromIntent(intent)
        } catch (e: Exception) {
            null
        } ?: return
        if (messages.isEmpty()) return

        // A long SMS arrives as several PDUs from the same sender; join them
        // into one message per sender.
        val bySender = LinkedHashMap<String, StringBuilder>()
        var timestamp = System.currentTimeMillis()
        for (message in messages) {
            val sender = message.originatingAddress ?: continue
            val part = message.messageBody ?: continue
            bySender.getOrPut(sender) { StringBuilder() }.append(part)
            if (message.timestampMillis > 0) timestamp = message.timestampMillis
        }

        // SIM the SMS arrived on (dual-SIM): replies from the notification
        // go out on the same subscription.
        val subId = intent.getIntExtra(
            "android.telephony.extra.SUBSCRIPTION_INDEX",
            intent.getIntExtra("subscription", -1)
        )

        // RoleManager (Android 10+) first, getDefaultSmsPackage as fallback:
        // on HyperOS/MIUI getDefaultSmsPackage alone can disagree with the
        // role actually held.
        val isDefault = SmsRole.isDefault(context)

        for ((sender, bodyBuilder) in bySender) {
            val body = bodyBuilder.toString()

            var msgId = -1L
            var threadId = -1L
            if (isDefault) {
                try {
                    val values = ContentValues().apply {
                        put(Telephony.Sms.Inbox.ADDRESS, sender)
                        put(Telephony.Sms.Inbox.BODY, body)
                        put(Telephony.Sms.Inbox.DATE, timestamp)
                        put(Telephony.Sms.Inbox.READ, 0)
                        put(Telephony.Sms.Inbox.SEEN, 0)
                    }
                    if (subId >= 0) {
                        values.put(Telephony.Sms.SUBSCRIPTION_ID, subId)
                    }
                    var uri: Uri? = try {
                        context.contentResolver.insert(
                            Telephony.Sms.Inbox.CONTENT_URI,
                            values
                        )
                    } catch (e: Exception) {
                        null
                    }
                    if (uri == null && values.containsKey(Telephony.Sms.SUBSCRIPTION_ID)) {
                        // Some providers reject the column; retry without it.
                        values.remove(Telephony.Sms.SUBSCRIPTION_ID)
                        uri = context.contentResolver.insert(
                            Telephony.Sms.Inbox.CONTENT_URI,
                            values
                        )
                    }
                    if (uri != null) {
                        msgId = uri.lastPathSegment?.toLongOrNull() ?: -1L
                        context.contentResolver.query(
                            uri, arrayOf(Telephony.Sms.THREAD_ID), null, null, null
                        )?.use { c -> if (c.moveToFirst()) threadId = c.getLong(0) }
                    }
                } catch (e: Exception) {
                    // Still notify below so the user sees the message arrived.
                }
            }

            SmsNotifier.notifyIncoming(
                context, sender, body, msgId, threadId, subId,
                withActions = true, timestamp = timestamp
            )
        }
    }
}
