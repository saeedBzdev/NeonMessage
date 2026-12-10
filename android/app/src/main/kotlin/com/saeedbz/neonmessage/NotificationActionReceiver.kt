package com.saeedbz.neonmessage

import android.Manifest
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Telephony
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.RemoteInput
import androidx.core.content.ContextCompat
import java.util.Locale

/** Localised strings for the notification actions (app language, else device). */
class NotifStrings(
    val reply: String,
    val replyHint: String,
    val markRead: String,
    val delete: String,
    val you: String,
    val notSent: String
) {
    companion object {
        fun forContext(context: Context): NotifStrings {
            val prefs = context.getSharedPreferences("neon_message_settings", Context.MODE_PRIVATE)
            val lang = try {
                prefs.getString("language", null)
            } catch (e: ClassCastException) {
                null
            } ?: Locale.getDefault().language
            return when {
                lang.startsWith("fa") -> NotifStrings(
                    "پاسخ", "پیام…", "خوانده شد", "حذف", "شما", "ارسال نشد"
                )
                lang.startsWith("ar") -> NotifStrings(
                    "رد", "رسالة…", "تمييز كمقروء", "حذف", "أنت", "لم يتم الإرسال"
                )
                lang.startsWith("ur") -> NotifStrings(
                    "جواب", "پیغام…", "پڑھا ہوا", "حذف کریں", "آپ", "نہیں بھیجا گیا"
                )
                lang.startsWith("tr") -> NotifStrings(
                    "Yanıtla", "Mesaj…", "Okundu", "Sil", "Siz", "Gönderilemedi"
                )
                lang.startsWith("ru") -> NotifStrings(
                    "Ответить", "Сообщение…", "Прочитано", "Удалить", "Вы", "Не отправлено"
                )
                lang.startsWith("de") -> NotifStrings(
                    "Antworten", "Nachricht…", "Als gelesen markieren", "Löschen", "Du", "Nicht gesendet"
                )
                lang.startsWith("fr") -> NotifStrings(
                    "Répondre", "Message…", "Marquer comme lu", "Supprimer", "Vous", "Non envoyé"
                )
                else -> NotifStrings(
                    "Reply", "Message…", "Mark as read", "Delete", "You", "Not sent"
                )
            }
        }
    }
}

/**
 * Handles the Reply / Mark as read / Delete actions of the incoming-SMS
 * notification. exported=false: only our own explicit PendingIntents
 * (built in [addActions]) can reach it. All provider writes need Neon
 * Message to be the default SMS app. The actions are added to every
 * incoming SMS; when the provider row was not known at notify time
 * (msgId <= 0) it is resolved here by address (newest inbox message).
 * The provider change is picked up by MainActivity's content observer
 * ("smsChanged"), so an open UI refreshes by itself.
 */
class NotificationActionReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_REPLY = "com.saeedbz.neonmessage.NOTIF_REPLY"
        const val ACTION_READ = "com.saeedbz.neonmessage.NOTIF_READ"
        const val ACTION_DELETE = "com.saeedbz.neonmessage.NOTIF_DELETE"
        const val KEY_REPLY = "neon_reply_text"
        private const val EX_NOTIF = "notifId"
        private const val EX_ADDR = "address"
        private const val EX_MSG = "msgId"
        private const val EX_THREAD = "threadId"
        private const val EX_SUB = "subId"

        private fun pending(
            context: Context, action: String, index: Int, notifId: Int,
            address: String, msgId: Long, threadId: Long, subId: Int, mutable: Boolean
        ): PendingIntent {
            val intent = Intent(context, NotificationActionReceiver::class.java).apply {
                this.action = action
                putExtra(EX_NOTIF, notifId)
                putExtra(EX_ADDR, address)
                putExtra(EX_MSG, msgId)
                putExtra(EX_THREAD, threadId)
                putExtra(EX_SUB, subId)
            }
            val mut = if (mutable) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
            } else {
                PendingIntent.FLAG_IMMUTABLE
            }
            return PendingIntent.getBroadcast(
                context, notifId * 4 + index, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or mut
            )
        }

        fun addActions(
            context: Context,
            builder: NotificationCompat.Builder,
            notifId: Int,
            address: String,
            msgId: Long,
            threadId: Long,
            subId: Int,
            s: NotifStrings
        ) {
            val remoteInput = RemoteInput.Builder(KEY_REPLY).setLabel(s.replyHint).build()
            val reply = NotificationCompat.Action.Builder(
                android.R.drawable.ic_menu_send, s.reply,
                // RemoteInput fills the text into this intent: must be mutable.
                pending(context, ACTION_REPLY, 1, notifId, address, msgId, threadId, subId, true)
            )
                .addRemoteInput(remoteInput)
                .setAllowGeneratedReplies(true)
                .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_REPLY)
                .setShowsUserInterface(false)
                .build()
            val read = NotificationCompat.Action.Builder(
                android.R.drawable.ic_menu_view, s.markRead,
                pending(context, ACTION_READ, 2, notifId, address, msgId, threadId, subId, false)
            )
                .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_MARK_AS_READ)
                .setShowsUserInterface(false)
                .build()
            val delete = NotificationCompat.Action.Builder(
                android.R.drawable.ic_menu_delete, s.delete,
                pending(context, ACTION_DELETE, 3, notifId, address, msgId, threadId, subId, false)
            )
                .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_DELETE)
                .setShowsUserInterface(false)
                .build()
            builder.addAction(reply).addAction(read).addAction(delete)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != ACTION_REPLY && action != ACTION_READ && action != ACTION_DELETE) return
        val app = context.applicationContext
        val notifId = intent.getIntExtra(EX_NOTIF, 0)
        val address = intent.getStringExtra(EX_ADDR) ?: return
        val extraMsgId = intent.getLongExtra(EX_MSG, -1L)
        val extraThreadId = intent.getLongExtra(EX_THREAD, -1L)
        val subId = intent.getIntExtra(EX_SUB, -1)
        val replyText = if (action == ACTION_REPLY) {
            RemoteInput.getResultsFromIntent(intent)
                ?.getCharSequence(KEY_REPLY)?.toString()?.trim()
        } else {
            null
        }
        val pending = goAsync()
        Thread {
            try {
                var msgId = extraMsgId
                var threadId = extraThreadId
                if (msgId <= 0 || threadId <= 0) {
                    val found = resolveLatest(app, address)
                    if (found != null) {
                        if (msgId <= 0) msgId = found.first
                        if (threadId <= 0) threadId = found.second
                    }
                }
                when (action) {
                    ACTION_READ -> {
                        markRead(app, msgId, threadId)
                        cancel(app, notifId)
                    }
                    ACTION_DELETE -> {
                        if (SmsRole.isDefault(app) && msgId > 0) {
                            try {
                                app.contentResolver.delete(
                                    Uri.parse("content://sms/$msgId"), null, null
                                )
                            } catch (e: Exception) {}
                        }
                        cancel(app, notifId)
                    }
                    ACTION_REPLY -> {
                        if (replyText.isNullOrEmpty()) return@Thread
                        val ok = sendReply(app, address, replyText, subId)
                        if (ok) markRead(app, msgId, threadId)
                        showReplied(app, notifId, address, replyText, ok)
                    }
                }
            } finally {
                pending.finish()
            }
        }.start()
    }

    /**
     * Newest inbox message (_id, thread_id) from [address]: exact match,
     * then PHONE_NUMBERS_EQUAL, then a last-9-digits LIKE match (handles
     * +98 / 0 prefixes). null if nothing found or not readable.
     */
    private fun resolveLatest(context: Context, address: String): Pair<Long, Long>? {
        val inbox = Uri.parse("content://sms/inbox")
        val proj = arrayOf(Telephony.Sms._ID, Telephony.Sms.THREAD_ID)
        val digits = address.filter { it.isDigit() }
        val tries = mutableListOf<Pair<String, Array<String>>>(
            "${Telephony.Sms.ADDRESS} = ?" to arrayOf(address),
            "PHONE_NUMBERS_EQUAL(${Telephony.Sms.ADDRESS}, ?)" to arrayOf(address)
        )
        if (digits.length >= 9) {
            tries.add("${Telephony.Sms.ADDRESS} LIKE ?" to arrayOf("%" + digits.takeLast(9)))
        }
        for ((sel, args) in tries) {
            try {
                context.contentResolver.query(
                    inbox, proj, sel, args, "${Telephony.Sms.DATE} DESC LIMIT 1"
                )?.use { c ->
                    if (c.moveToFirst()) {
                        val id = c.getLong(0)
                        if (id > 0) return id to c.getLong(1)
                    }
                }
            } catch (e: Exception) {
                // Some providers reject a selection form; try the next one.
            }
        }
        return null
    }

    private fun cancel(context: Context, notifId: Int) {
        try {
            NotificationManagerCompat.from(context).cancel(notifId)
        } catch (e: Exception) {}
    }

    /** read=1/seen=1 for the whole thread (or just the message if no thread). */
    private fun markRead(context: Context, msgId: Long, threadId: Long) {
        if (!SmsRole.isDefault(context)) return
        val v = ContentValues().apply {
            put(Telephony.Sms.READ, 1)
            put(Telephony.Sms.SEEN, 1)
        }
        try {
            if (threadId > 0) {
                context.contentResolver.update(
                    Telephony.Sms.CONTENT_URI, v,
                    "${Telephony.Sms.THREAD_ID} = ? AND ${Telephony.Sms.READ} = 0",
                    arrayOf(threadId.toString())
                )
            } else if (msgId > 0) {
                context.contentResolver.update(Uri.parse("content://sms/$msgId"), v, null, null)
            }
        } catch (e: Exception) {}
    }

    /** Sends via SmsManager on [subId] and records it in Sent (default app). */
    private fun sendReply(context: Context, address: String, text: String, subId: Int): Boolean {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.SEND_SMS) !=
            PackageManager.PERMISSION_GRANTED
        ) return false
        return try {
            val sm = SmsRole.smsManager(context, subId) ?: return false
            val parts = sm.divideMessage(text)
            if (parts.size <= 1) sm.sendTextMessage(address, null, text, null, null)
            else sm.sendMultipartTextMessage(address, null, parts, null, null)
            if (SmsRole.isDefault(context)) {
                val values = ContentValues().apply {
                    put(Telephony.Sms.Sent.ADDRESS, address)
                    put(Telephony.Sms.Sent.BODY, text)
                    put(Telephony.Sms.Sent.DATE, System.currentTimeMillis())
                    put(Telephony.Sms.Sent.READ, 1)
                    put(Telephony.Sms.Sent.SEEN, 1)
                    if (subId >= 0) put(Telephony.Sms.Sent.SUBSCRIPTION_ID, subId)
                }
                val uri = try {
                    context.contentResolver.insert(Telephony.Sms.Sent.CONTENT_URI, values)
                } catch (e: Exception) {
                    null
                }
                if (uri == null && values.containsKey(Telephony.Sms.Sent.SUBSCRIPTION_ID)) {
                    values.remove(Telephony.Sms.Sent.SUBSCRIPTION_ID)
                    try {
                        context.contentResolver.insert(Telephony.Sms.Sent.CONTENT_URI, values)
                    } catch (e: Exception) {}
                }
            }
            true
        } catch (e: Exception) {
            false
        }
    }

    /**
     * Replaces the notification with the sent reply (silent; this is what
     * ends the inline-reply spinner) and lets it time out after a few
     * seconds. On failure it stays, showing "Not sent".
     */
    private fun showReplied(
        context: Context, notifId: Int, address: String, text: String, ok: Boolean
    ) {
        val s = NotifStrings.forContext(context)
        try {
            SmsNotifier.ensureChannel(context)
            val open = PendingIntent.getActivity(
                context, notifId,
                Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val line = if (ok) "${s.you}: $text" else "${s.notSent}: $text"
            val b = NotificationCompat.Builder(context, SmsNotifier.CHANNEL)
                .setSmallIcon(SmsNotifier.SMALL_ICON)
                .setColor(SmsNotifier.ACCENT)
                .setShowWhen(true)
                .setContentTitle(address)
                .setContentText(line)
                .setStyle(NotificationCompat.BigTextStyle().bigText(line))
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setAutoCancel(true)
                .setContentIntent(open)
            if (ok) b.setTimeoutAfter(4000)
            NotificationManagerCompat.from(context).notify(notifId, b.build())
        } catch (e: Exception) {
            cancel(context, notifId)
        }
    }
}
