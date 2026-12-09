package com.saeedbz.neonmessage

import android.Manifest
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Telephony
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * Timed (scheduled) SMS. Items persist in SharedPreferences
 * ("neon_message_scheduled"), each armed with an AlarmManager alarm that
 * fires [ScheduledSmsReceiver], which really sends the text through
 * SmsManager. Alarms are re-armed after reboot / app update by
 * [ScheduledBootReceiver]. Text-only (no MMS attachments).
 *
 * Exactness: setExactAndAllowWhileIdle when the app may use exact alarms
 * (USE_EXACT_ALARM on Android 13+, SCHEDULE_EXACT_ALARM on 12); otherwise
 * Android may deliver it a few minutes late (setAndAllowWhileIdle).
 */
internal object ScheduledSms {
    private const val PREFS = "neon_message_scheduled"
    private const val KEY = "items"
    const val ACTION_FIRE = "com.saeedbz.neonmessage.SCHEDULED_SMS"

    data class Item(
        val id: Long, val address: String, val text: String,
        val at: Long, val subId: Int, var status: String
    ) {
        fun toJson(): JSONObject = JSONObject().put("id", id).put("address", address)
            .put("text", text).put("at", at).put("subId", subId).put("status", status)
        fun toMap(): Map<String, Any?> = mapOf("id" to id, "address" to address,
            "text" to text, "at" to at, "subscriptionId" to subId, "status" to status)
    }

    @Synchronized
    fun load(context: Context): MutableList<Item> {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY, null) ?: return mutableListOf()
        return try {
            val arr = JSONArray(raw)
            MutableList(arr.length()) { i ->
                val o = arr.getJSONObject(i)
                Item(o.getLong("id"), o.getString("address"), o.getString("text"),
                    o.getLong("at"), o.optInt("subId", -1), o.optString("status", "pending"))
            }
        } catch (e: Exception) {
            mutableListOf()
        }
    }

    @Synchronized
    private fun save(context: Context, items: List<Item>) {
        val arr = JSONArray()
        items.forEach { arr.put(it.toJson()) }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(KEY, arr.toString()).commit()
    }

    fun canExact(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return try {
            context.getSystemService(AlarmManager::class.java)?.canScheduleExactAlarms() == true
        } catch (e: Exception) { false }
    }

    private fun pending(context: Context, id: Long, flags: Int): PendingIntent? {
        val intent = Intent(context, ScheduledSmsReceiver::class.java)
            .setAction(ACTION_FIRE).putExtra("id", id)
        return PendingIntent.getBroadcast(context, (id % Int.MAX_VALUE).toInt(), intent,
            flags or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun arm(context: Context, item: Item) {
        val am = context.getSystemService(AlarmManager::class.java) ?: return
        val pi = pending(context, item.id, PendingIntent.FLAG_UPDATE_CURRENT) ?: return
        val at = maxOf(item.at, System.currentTimeMillis() + 3_000)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                if (canExact(context)) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
                } else {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
                }
            } else {
                am.setExact(AlarmManager.RTC_WAKEUP, at, pi)
            }
        } catch (e: SecurityException) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, at, pi)
            }
        }
    }

    fun add(context: Context, address: String, text: String, at: Long, subId: Int): Item? {
        if (address.isBlank() || text.isEmpty()) return null
        val items = load(context)
        var id = System.currentTimeMillis()
        while (items.any { it.id == id }) id++
        val item = Item(id, address, text, at, subId, "pending")
        items.add(item)
        save(context, items)
        arm(context, item)
        return item
    }

    fun cancel(context: Context, id: Long): Boolean {
        val items = load(context)
        val removed = items.removeAll { it.id == id }
        save(context, items)
        pending(context, id, PendingIntent.FLAG_NO_CREATE)?.let {
            try {
                context.getSystemService(AlarmManager::class.java)?.cancel(it)
            } catch (e: Exception) {}
            it.cancel()
        }
        return removed
    }

    fun rearmAll(context: Context) {
        load(context).filter { it.status == "pending" }.forEach { arm(context, it) }
    }

    /** Sends a due item. Sent items are removed; failures stay listed. */
    fun fire(context: Context, id: Long) {
        val items = load(context)
        val item = items.firstOrNull { it.id == id } ?: return
        if (item.status != "pending") return
        val ok = sendNow(context, item)
        if (ok) items.remove(item) else item.status = "failed"
        save(context, items)
        if (!ok) {
            val fa = context.getSharedPreferences("neon_message_settings", Context.MODE_PRIVATE)
                .getString("language", "fa")
            val body = when (fa) {
                "fa" -> "پیام زمان‌بندی‌شده ارسال نشد"
                "ar" -> "لم يتم إرسال الرسالة المجدولة"
                else -> "Scheduled message was not sent"
            }
            SmsNotifier.notifyIncoming(context, item.address, body)
        }
    }

    private fun sendNow(context: Context, item: Item): Boolean {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.SEND_SMS) !=
            PackageManager.PERMISSION_GRANTED) return false
        return try {
            val sm = SmsRole.smsManager(context, item.subId) ?: return false
            val parts = sm.divideMessage(item.text)
            for (addr in item.address.split(',', ';').map { it.trim() }.filter { it.isNotEmpty() }) {
                if (parts.size <= 1) sm.sendTextMessage(addr, null, item.text, null, null)
                else sm.sendMultipartTextMessage(addr, null, parts, null, null)
                if (SmsRole.isDefault(context)) {
                    try {
                        context.contentResolver.insert(Telephony.Sms.Sent.CONTENT_URI,
                            ContentValues().apply {
                                put(Telephony.Sms.Sent.ADDRESS, addr)
                                put(Telephony.Sms.Sent.BODY, item.text)
                                put(Telephony.Sms.Sent.DATE, System.currentTimeMillis())
                                put(Telephony.Sms.Sent.READ, 1)
                                put(Telephony.Sms.Sent.SEEN, 1)
                            })
                    } catch (e: Exception) {}
                }
            }
            true
        } catch (e: Exception) {
            false
        }
    }
}

class ScheduledSmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ScheduledSms.ACTION_FIRE) return
        val id = intent.getLongExtra("id", -1L)
        if (id < 0) return
        val pending = goAsync()
        Thread {
            try { ScheduledSms.fire(context.applicationContext, id) } finally { pending.finish() }
        }.start()
    }
}

/** Re-arms scheduled texts after reboot or an app update. */
class ScheduledBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            "android.intent.action.QUICKBOOT_POWERON",
            "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED" ->
                ScheduledSms.rearmAll(context.applicationContext)
        }
    }
}
