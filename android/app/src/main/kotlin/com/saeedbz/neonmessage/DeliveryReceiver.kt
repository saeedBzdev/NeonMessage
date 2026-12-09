package com.saeedbz.neonmessage

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * Receives SMS delivery reports (MainActivity.ACTION_SMS_DELIVERED).
 *
 * When the user enables delivery reports, MainActivity attaches a
 * PendingIntent for this broadcast as the deliveryIntent of
 * SmsManager.sendTextMessage / sendMultipartTextMessage. The system fires
 * it once the carrier confirms delivery, with resultCode
 * Activity.RESULT_OK on success or an SmsManager.RESULT_ERROR_* code on
 * failure. Declared in the manifest with exported=false; the PendingIntent
 * is created by this app, so it can still deliver to a non-exported
 * receiver.
 *
 * SKELETON (honest): this only logs the outcome. It does not yet update
 * the message status in the Telephony provider or notify the Dart UI, so
 * a "delivered" tick in the UI cannot rely on this yet. Wiring that up
 * means carrying a message/row id in the PendingIntent extras and
 * updating Telephony.Sms.Sent.STATUS (or a Dart-side status store) here.
 * No address/body extras are sent today, and none are logged.
 */
class DeliveryReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != MainActivity.ACTION_SMS_DELIVERED) return
        val delivered = resultCode == Activity.RESULT_OK
        Log.d(
            TAG,
            if (delivered) {
                "SMS delivery confirmed"
            } else {
                "SMS delivery failed (resultCode=$resultCode)"
            }
        )
    }

    private companion object {
        const val TAG = "NeonDelivery"
    }
}
