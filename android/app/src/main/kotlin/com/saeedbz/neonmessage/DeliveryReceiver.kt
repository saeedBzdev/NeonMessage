package com.saeedbz.neonmessage

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * Delivery report of one SMS part (MainActivity.ACTION_SMS_DELIVERED),
 * created by SmsSender only when "Delivery reports" is on. The status is
 * read from the status-report PDU (SmsMessage.createFromPdu(pdu, format)
 * .status) and written to the provider row as STATUS 0 / 32 / 64; a
 * multipart message counts as delivered only when every part is. Only the
 * row id / track key ride in the intent — no address or body, nothing
 * logged but the outcome class.
 */
class DeliveryReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != MainActivity.ACTION_SMS_DELIVERED) return
        val key = intent.getLongExtra(SmsSender.EXTRA_KEY, -1L)
        if (key < 0) return
        val part = intent.getIntExtra(SmsSender.EXTRA_PART, 0)
        val status = SmsSender.parseStatus(intent, resultCode)
        val pr = goAsync()
        Thread {
            try {
                SmsSender.onDelivered(context.applicationContext, key, part, status)
            } catch (e: Exception) {
                Log.w(TAG, "delivery update failed: ${e.javaClass.simpleName}")
            } finally { pr.finish() }
        }.start()
    }

    private companion object {
        const val TAG = "NeonDelivery"
    }
}
