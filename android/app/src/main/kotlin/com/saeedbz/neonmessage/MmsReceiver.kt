package com.saeedbz.neonmessage

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

/**
 * Receives incoming MMS (WAP push) when Neon Message is the default SMS app.
 *
 * Declared in the manifest with android:permission="android.permission
 * .BROADCAST_WAP_PUSH" and the application/vnd.wap.mms-message mime type,
 * as Android requires for default-SMS eligibility.
 *
 * TODO(MMS): this is a stub. Real MMS support means parsing the WAP push
 * PDU (notification indication), downloading the message from the carrier
 * MMSC over the mobile data APN, writing it to Telephony.Mms, and sending
 * the delivery/read acknowledgements. None of that is implemented yet —
 * for now we only tell the user an MMS arrived so it is not silently lost
 * from their point of view. Until this is done, MMS messages will NOT be
 * stored in the provider while Neon Message is the default app.
 */
class MmsReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.WAP_PUSH_DELIVER_ACTION) return

        // TODO(MMS): parse intent extras ("data" PDU bytes), download from
        // the MMSC, persist to Telephony.Mms, then notify with the sender.
        SmsNotifier.notifyIncoming(
            context,
            "Neon Message",
            "An MMS message arrived. MMS is not supported yet."
        )
    }
}
