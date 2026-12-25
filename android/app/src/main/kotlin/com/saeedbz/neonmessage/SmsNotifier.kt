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
import androidx.core.app.Person

/**
 * Posts the "new message" notification for incoming SMS/MMS.
 *
 * Shared by SmsReceiver and MmsReceiver. Deliberately simple: one
 * notification per sender (replaced by newer messages from the same
 * sender), tapping it opens MainActivity. Every incoming SMS gets Reply
 * (inline RemoteInput), Mark as read and Delete actions, handled by
 * NotificationActionReceiver (which resolves the provider row lazily when
 * it was not known at notify time). Small icon is the white monochrome
 * speech bubble (res/drawable/ic_stat_message.xml), tinted accent blue.
 * Expandable (MessagingStyle / BigTextStyle), grouped per thread.
 * No bubbles.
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
 *  - "language" (String, default "en"): picks the generic body text.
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

    /** Extra on incoming-SMS notifications whose message is stored. */
    internal const val EXTRA_STORED = "neon_stored"

    /** Content-intent extras: which conversation a tap opens. */
    internal const val EXTRA_OPEN_ADDRESS = "neon_open_address"
    internal const val EXTRA_OPEN_THREAD = "neon_open_thread"
    internal const val ACTION_OPEN_THREAD = "com.saeedbz.neonmessage.OPEN_THREAD"

    /**
     * Tap target of a message notification: MainActivity with the address
     * and thread id, so Flutter opens that chat (cold or warm start). The
     * request code is unique per thread (per address when the thread is
     * not known) so two senders never share/overwrite one PendingIntent.
     */
    internal fun openThreadIntent(context: Context, address: String, threadId: Long): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = ACTION_OPEN_THREAD
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_OPEN_ADDRESS, address)
            putExtra(EXTRA_OPEN_THREAD, threadId)
        }
        val code = if (threadId > 0) ("t$threadId").hashCode() else ("a" + SmsStore.phoneKey(address)).hashCode()
        return PendingIntent.getActivity(
            context, code, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    /** Notification id used for [address] (one notification per sender).
     *  Colliding hashCode()s of different senders used to merge their
     *  notifications into one; a small persisted map allocates a stable,
     *  unique id per sender instead. */
    fun idFor(context: Context, address: String): Int {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val key = "notifId_" + SmsStore.phoneKey(address)
        val existing = prefs.getInt(key, -1)
        if (existing != -1) return existing
        synchronized(this) {
            val again = prefs.getInt(key, -1)
            if (again != -1) return again
            val id = prefs.getInt("notifIdNext", 1)
            prefs.edit().putInt(key, id).putInt("notifIdNext", id + 1).apply()
            return id
        }
    }

    /** Accent blue (#1E8BFF) used as the notification colour. */
    internal const val ACCENT = 0xFF1E8BFF.toInt()

    /** White monochrome speech-bubble small icon. */
    internal val SMALL_ICON = R.drawable.ic_stat_message

    /**
     * [msgId]/[threadId] are the provider row of the message (-1 when it
     * could not be written / is not known yet; NotificationActionReceiver
     * then looks it up by address). [withActions] = incoming SMS: always
     * add Reply / Mark as read / Delete (the address is always known).
     * [subId] is the SIM the message arrived on (-1 = unknown/default),
     * used so a reply goes out on the same SIM. [timestamp] is the
     * message time shown in the notification.
     */
    fun notifyIncoming(
        context: Context,
        title: String,
        body: String,
        msgId: Long = -1L,
        threadId: Long = -1L,
        subId: Int = -1,
        withActions: Boolean = false,
        timestamp: Long = System.currentTimeMillis(),
        otpCode: String? = null,
        incoming: Boolean = true
    ) {
        try {
            val prefs =
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (!prefs.booleanPref("notifMessages", true)) return

            // Per-chat flags the Dart side keeps (1.3.7 fix: Block and Mute
            // used to change nothing here, and a locked chat showed its
            // text and OTP button in the notification).
            if (incoming) {
                if (listedIn(prefs, "blockedAddresses", title)) return
                if (listedIn(prefs, "mutedAddresses", title)) return
            }
            val chatLocked = incoming && isChatLocked(prefs, title, threadId)
            // A locked chat is always redacted like "sender only".
            val lockScreenMode = prefs.intPref("lockScreenMode", 0)
                .let { if (chatLocked && it == 0) 1 else it }
            val genericBody = genericBody(prefs.stringPref("language", "en"))
            val notifSound = prefs.booleanPref("notifSound", true)
            val notifVibrate = prefs.booleanPref("notifVibrate", false)

            ensureChannel(context, notifSound, notifVibrate)

            val pendingIntent = openThreadIntent(context, title, threadId)

            val builder = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(SMALL_ICON)
                .setColor(ACCENT)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setAutoCancel(true)
                .setShowWhen(true)
                .setWhen(timestamp)
                .setGroup(if (threadId > 0) "neon_thread_$threadId" else "neon_addr_$title")
                .setContentIntent(pendingIntent)
                // Marks notifications whose message is already stored
                // (provider or fallback) so the 1.3.2-loss recovery skips them.
                .addExtras(android.os.Bundle().apply { putBoolean(EXTRA_STORED, true) })

            // Actions in every lock-screen mode (0/1/2).
            if (withActions || msgId > 0) {
                NotificationActionReceiver.addActions(
                    context, builder, idFor(context, title), title, msgId, threadId, subId,
                    NotifStrings.forContext(context),
                    // No code on a redacted lock screen mode: the button would
                    // reveal it without unlocking the content.
                    otpCode = if (lockScreenMode == 0) otpCode else null
                )
            }

            when (lockScreenMode) {
                1 -> builder
                    .setContentTitle(title)
                    .setContentText(genericBody)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(genericBody))
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                2 -> builder
                    .setContentTitle("Neon Message")
                    .setContentText(genericBody)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(genericBody))
                    .setVisibility(NotificationCompat.VISIBILITY_SECRET)
                else -> {
                    builder
                        .setContentTitle(title)
                        .setContentText(body)
                        .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                    if (withActions) {
                        val me = Person.Builder().setName(NotifStrings.forContext(context).you).build()
                        val sender = Person.Builder().setName(title).setKey(title).build()
                        builder.setStyle(
                            NotificationCompat.MessagingStyle(me)
                                .addMessage(body, timestamp, sender)
                        )
                    } else {
                        builder.setStyle(NotificationCompat.BigTextStyle().bigText(body))
                    }
                }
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
                .notify(idFor(context, title), builder.build())
        } catch (e: Exception) {
            // Best effort only.
        }
    }

    /** Generic redacted body, in the user's app language (fa default). */
    private fun genericBody(language: String): String = when {
        language.startsWith("fa") -> "پیامک جدید"
        language.startsWith("ar") -> "رسالة جديدة"
        else -> "New message"
    }

    internal fun ensureChannel(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        ensureChannel(
            context,
            prefs.booleanPref("notifSound", true),
            prefs.booleanPref("notifVibrate", false)
        )
    }

    internal const val CHANNEL = CHANNEL_ID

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

    /** Last 10 digits for phone numbers, lower-case text for short codes. */
    internal fun addressKey(a: String): String {
        val digits = a.filter { it.isDigit() }
        return if (digits.length >= 7) digits.takeLast(10) else a.trim().lowercase()
    }

    /** Dart stores these sets as a JSON string array of addresses. */
    private fun jsonList(prefs: SharedPreferences, key: String): List<String> = try {
        val raw = prefs.stringPref(key, "")
        if (raw.isEmpty()) emptyList() else {
            val arr = org.json.JSONArray(raw)
            List(arr.length()) { arr.optString(it) }
        }
    } catch (e: Exception) {
        emptyList()
    }

    internal fun listedIn(prefs: SharedPreferences, key: String, address: String): Boolean {
        val k = addressKey(address)
        if (k.isEmpty()) return false
        return jsonList(prefs, key).any { addressKey(it) == k }
    }

    /** Locks are "addr:<address>" (1.3.7) or the old "t<threadId>". */
    private fun isChatLocked(prefs: SharedPreferences, address: String, threadId: Long): Boolean {
        val k = addressKey(address)
        return jsonList(prefs, "lockedThreadIds").any {
            (threadId > 0 && it == "t$threadId") ||
                (it.startsWith("addr:") && k.isNotEmpty() && addressKey(it.removePrefix("addr:")) == k)
        }
    }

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
