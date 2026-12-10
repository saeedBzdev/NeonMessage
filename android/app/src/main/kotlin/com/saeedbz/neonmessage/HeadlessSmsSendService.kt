package com.saeedbz.neonmessage

import android.Manifest
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.telephony.SmsManager
import androidx.core.content.ContextCompat

/**
 * Handles RESPOND_VIA_MESSAGE — the "quick response" action other apps
 * (e.g. the dialer's reject-with-message) send to the default SMS app.
 *
 * The intent data is sms:/smsto:/mms:/mmsto: followed by one or more
 * recipients separated by ';' or ',', and the message text is in
 * Intent.EXTRA_TEXT. Declared in the manifest with
 * android:permission="android.permission.SEND_RESPOND_VIA_MESSAGE".
 *
 * MMS schemes are treated as plain SMS here (no attachments possible via
 * this intent anyway); see MmsReceiver's TODO for real MMS support.
 */
class HeadlessSmsSendService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            if (intent?.action == "android.intent.action.RESPOND_VIA_MESSAGE") {
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)
                val recipients = parseRecipients(intent.data)
                if (!text.isNullOrEmpty() && recipients.isNotEmpty()) {
                    for (recipient in recipients) {
                        sendSms(recipient, text)
                    }
                }
            }
        } catch (e: Exception) {
            // Headless: nothing sensible to surface to the user here.
        } finally {
            stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    private fun parseRecipients(data: Uri?): List<String> {
        val raw = data?.schemeSpecificPart ?: return emptyList()
        return Uri.decode(raw)
            .split(';', ',')
            .map { it.trim() }
            .filter { it.isNotEmpty() }
    }

    private fun sendSms(address: String, text: String) {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.SEND_SMS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val smsManager: SmsManager? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                getSystemService(SmsManager::class.java)
            } else {
                @Suppress("DEPRECATION")
                SmsManager.getDefault()
            }
        if (smsManager == null) return

        val parts = smsManager.divideMessage(text)
        if (parts.size <= 1) {
            smsManager.sendTextMessage(address, null, text, null, null)
        } else {
            smsManager.sendMultipartTextMessage(address, null, parts, null, null)
        }

        // Always recorded in Sent; no default-app gate (unreliable on
        // HyperOS). A failed write goes to the fallback store.
        SmsStore.recordSent(applicationContext, address, text, -1)
    }
}
