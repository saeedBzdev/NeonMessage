package com.saeedbz.neonmessage

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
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

        // No default-app gate: Android only delivers SMS_DELIVER to the
        // default SMS app, so receiving it proves we hold the role (the
        // RoleManager / getDefaultSmsPackage checks are unreliable on
        // HyperOS and made 1.3.1/1.3.2 skip the insert). Provider work runs
        // off the main thread via goAsync.
        val app = context.applicationContext
        val pending = goAsync()
        Thread {
            try {
                for ((sender, bodyBuilder) in bySender) {
                    val body = bodyBuilder.toString()
                    val (msgId, threadId) = try {
                        SmsStore.storeIncoming(app, sender, body, timestamp, subId)
                    } catch (e: Exception) {
                        android.util.Log.w(SmsStore.TAG, "storeIncoming failed: ${e.javaClass.simpleName}")
                        -1L to -1L
                    }
                    SmsNotifier.notifyIncoming(
                        app, sender, body, msgId, threadId, subId,
                        withActions = true, timestamp = timestamp,
                        otpCode = try { OtpExtractor.extract(body) } catch (e: Exception) { null }
                    )
                }
                // Retry anything an earlier delivery could not write.
                try { SmsStore.flushPending(app) } catch (e: Exception) {}
            } finally {
                pending.finish()
            }
        }.start()
    }
}
