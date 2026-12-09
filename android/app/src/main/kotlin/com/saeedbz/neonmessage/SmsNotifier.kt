package com.saeedbz.neonmessage

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * Posts the "new message" notification for incoming SMS/MMS.
 *
 * Shared by SmsReceiver and MmsReceiver. Deliberately simple: one
 * notification per sender (replaced by newer messages from the same
 * sender), tapping it opens MainActivity. No reply action / bubbles yet.
 *
 * Privacy / behaviour settings are read from the same SharedPreferences
 * the Dart settings channel writes ("neon_message_settings"):
 *  - "notifMessages" (Boolean, default true): false = no notification.
 *  - "lockScreenMode" (Int, default 0):
 *      0 = show all: sender + body, VISIBILITY_PUBLIC.
 *      1 = sender only: sender + generic "new message" body. The content
 *          itself is already redacted, so VISIBILITY_PUBLIC is what makes
 *          the lock screen actually show sender + generic text (PRIVATE
 *          without a public version would show a system placeholder and
 *          hide the sender too). The real body is never in the
 *          notification in this mode — tap to open the app.
 *      2 = hidden: app name + generic body, VISIBILITY_SECRET (nothing
 *          shown on a secure lock screen).
 *  - "language" (String, default "fa"): picks the generic body text.
 *  - "notifSound" (Boolean, default true) / "notifVibrate" (Boolean,
 *    default false, matching the Dart defaults): on Android 8+ sound and
 *    vibration belong to the notification *channel*, which Android only
 *    lets an app configure at creation time — after that the user owns
 *    them in system settings and the app cannot change them back. So
 *    these prefs are applied when the channel is first created (and
 *    directly on the builder pre-Android 8); toggling them later does
 *    not retroactively change an existing channel. That is an Android
 *    limitation, not something this code can work around honestly
 *    (deleting/recreating the channel to force it would fight the
 *    user's own system-settings choices).
 */
internal object SmsNotifier {

    private const val CHANNEL_ID = "neon_message_sms"
    private const val PREFS_NAME = "neon_message_settings"

    fun notifyIncoming(context: Context, title: String, body: String) {
        try {
            val prefs =
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (!prefs.booleanPref("notifMessages", true)) return

            val lockScreenMode = prefs.intPref("lockScreenMode", 0)
            val genericBody = genericBody(prefs.stringPref("language", "fa"))
            val notifSound = prefs.booleanPref("notifSound", true)
            val notifVibrate = prefs.booleanPref("notifVibrate", false)

            ensureChannel(context, notifSound, notifVibrate)

            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                title.hashCode(),
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val builder = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.stat_notify_chat)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setAutoCancel(true)
                .setContentIntent(pendingIntent)

            when (lockScreenMode) {
                1 -> builder
                    .setContentTitle(title)
                    .setContentText(genericBody)
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                2 -> builder
                    .setContentTitle("Neon Message")
                    .setContentText(genericBody)
                    .setVisibility(NotificationCompat.VISIBILITY_SECRET)
                else -> builder
                    .setContentTitle(title)
                    .setContentText(body)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            }

            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                // Pre-channel Android: sound/vibration live on the builder.
                if (notifSound) {
                    builder.setSound(
                        RingtoneManager.getDefaultUri(
                            RingtoneManager.TYPE_NOTIFICATION
                        )
                    )
                }
                if (notifVibrate) {
                    builder.setVibrate(longArrayOf(0, 250, 150, 250))
                }
            }

            // If POST_NOTIFICATIONS was not granted (Android 13+) this is a
            // silent no-op / SecurityException on some builds — swallow it;
            // the message is still in the provider for the UI to show.
            NotificationManagerCompat.from(context)
                .notify(title.hashCode(), builder.build())
        } catch (e: Exception) {
            // Best effort only.
        }
    }

    /** Generic redacted body, in the user's app language (fa default). */
    private fun genericBody(language: String): String = when {
        language.startsWith("en") -> "New message"
        language.startsWith("ar") -> "رسالة جديدة"
        else -> "پیامک جدید"
    }

    private fun ensureChannel(
        context: Context,
        notifSound: Boolean,
        notifVibrate: Boolean
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Messages",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Incoming text messages"
                    // Channel sound/vibration can only be set here, at
                    // creation (see class doc). Later pref changes do not
                    // alter an existing channel.
                    enableVibration(notifVibrate)
                    if (notifVibrate) {
                        vibrationPattern = longArrayOf(0, 250, 150, 250)
                    }
                    if (notifSound) {
                        setSound(
                            RingtoneManager.getDefaultUri(
                                RingtoneManager.TYPE_NOTIFICATION
                            ),
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                                .setContentType(
                                    AudioAttributes.CONTENT_TYPE_SONIFICATION
                                )
                                .build()
                        )
                    } else {
                        setSound(null, null)
                    }
                }
            )
        }
    }

    // Pref reads that tolerate a wrong stored type (Dart ints can arrive
    // as Int or Long; a hand-edited pref should never crash a receiver).

    private fun SharedPreferences.booleanPref(key: String, default: Boolean): Boolean =
        try {
            getBoolean(key, default)
        } catch (e: ClassCastException) {
            default
        }

    private fun SharedPreferences.intPref(key: String, default: Int): Int =
        try {
            getInt(key, default)
        } catch (e: ClassCastException) {
            try {
                getLong(key, default.toLong()).toInt()
            } catch (e2: ClassCastException) {
                default
            }
        }

    private fun SharedPreferences.stringPref(key: String, default: String): String =
        try {
            getString(key, default) ?: default
        } catch (e: ClassCastException) {
            default
        }
}
