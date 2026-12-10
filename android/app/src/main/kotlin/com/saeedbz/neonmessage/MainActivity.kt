package com.saeedbz.neonmessage

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.provider.MediaStore
import androidx.core.content.FileProvider
import android.app.PendingIntent
import android.app.role.RoleManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.os.Handler
import android.os.Looper
import android.net.Uri
import android.os.Build
import android.provider.ContactsContract
import android.provider.OpenableColumns
import android.provider.Telephony
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import android.util.Base64
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.security.SecureRandom

/**
 * Neon Message — Kotlin Android host.
 *
 * Neon Message is a replacement for the stock Android Messages app: a
 * Flutter (Dart) UI with iOS 26 Liquid Glass styling on top of this Kotlin
 * host, which owns everything that must talk to Android directly.
 *
 * Three MethodChannels bridge the Dart UI to native Android:
 *  - "neon_message/permissions": runtime permission check/request. Names:
 *    sms_read, sms_send, sms_receive, contacts, notifications, phone_state
 *    (plus legacy camera/microphone). The glass permission sheet in Dart
 *    calls `request`, which shows the real system dialog here.
 *  - "neon_message/settings": app settings persisted in SharedPreferences
 *    (theme, language, accent, glass intensity, toggles, ...), plus PIN
 *    storage (setPin/verifyPin/hasPin/clearPin — salted SHA-256 hash only,
 *    never the plain PIN) and pickFont (document picker; the chosen font
 *    file is copied into filesDir/fonts/).
 *  - "neon_message/sms": default-SMS-app role + real SMS data:
 *      isDefaultSmsApp()      -> Boolean
 *      requestDefaultSmsApp() -> Boolean (after the user chooses)
 *      getThreads()           -> List<Map> {address, name, body, date, unread}
 *      sendSms({address,text,subscriptionId,deliveryReport,asMms}) -> Boolean
 *      getSims()              -> List<Map> {subscriptionId, slot, carrier,
 *                                 number, displayName}
 *      getDefaultSim()        -> Int subscriptionId, or -1
 *      openUrl({url})         -> Boolean
 *
 * The other default-SMS eligibility components live next to this file:
 * SmsReceiver, MmsReceiver, HeadlessSmsSendService, ComposeSmsActivity.
 */
class MainActivity : FlutterActivity() {

    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingPermissionName: String? = null
    private var pendingRoleResult: MethodChannel.Result? = null
    private var pendingFontResult: MethodChannel.Result? = null
    private var smsChannelRef: MethodChannel? = null
    private var pendingWallpaperResult: MethodChannel.Result? = null
    private var smsObserver: ContentObserver? = null
    private var pendingAttachResult: MethodChannel.Result? = null
    private var pendingCompose: Map<String, Any?>? = null
    private var pendingPhotoResult: MethodChannel.Result? = null
    private var pendingPhotoFile: File? = null

    private var pendingOpen: Map<String, Any?>? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        captureCompose(intent)
        // Cold start from a notification tap: Dart asks for it with
        // takeOpenThread once the home screen is up.
        if (savedInstanceState == null) captureOpen(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (captureCompose(intent)) {
            try { smsChannelRef?.invokeMethod("composeIntent", null) } catch (e: Exception) {}
        }
        // Warm start from a notification tap.
        if (captureOpen(intent)) {
            try { smsChannelRef?.invokeMethod("openThread", null) } catch (e: Exception) {}
        }
    }

    override fun onResume() {
        super.onResume()
        syncPendingAsync()
        // The list also reloads on Dart's own resume event; this covers a
        // change that happened while the engine was paused.
        try { smsChannelRef?.invokeMethod("smsChanged", null) } catch (e: Exception) {}
    }

    /**
     * Retries the fallback store into the provider and rescues messages
     * that 1.3.1/1.3.2 only notified, off the main thread. Dart is told to
     * reload when anything changed (SmsStore.listener / content observer).
     */
    private fun syncPendingAsync() {
        val app = applicationContext
        Thread {
            try { SmsStore.recoverFromNotifications(app) } catch (e: Exception) {}
            try { SmsStore.flushPending(app) } catch (e: Exception) {}
        }.start()
    }

    /** Notification tap extras (SmsNotifier.openThreadIntent). */
    private fun captureOpen(i: Intent?): Boolean {
        if (i == null || !i.hasExtra(SmsNotifier.EXTRA_OPEN_ADDRESS)) return false
        val address = i.getStringExtra(SmsNotifier.EXTRA_OPEN_ADDRESS) ?: ""
        val threadId = i.getLongExtra(SmsNotifier.EXTRA_OPEN_THREAD, -1L)
        i.removeExtra(SmsNotifier.EXTRA_OPEN_ADDRESS)
        i.removeExtra(SmsNotifier.EXTRA_OPEN_THREAD)
        if (address.isEmpty() && threadId <= 0) return false
        // Thread id may be unknown at notify time; resolve it now if possible.
        var tid = threadId
        if (tid <= 0 && address.isNotEmpty()) {
            try {
                contentResolver.query(
                    Telephony.Sms.CONTENT_URI, arrayOf(Telephony.Sms.THREAD_ID, Telephony.Sms.ADDRESS),
                    null, null, "${Telephony.Sms.DATE} DESC LIMIT 500"
                )?.use { c ->
                    while (c.moveToNext()) {
                        if (SmsStore.sameAddress(c.getString(1) ?: "", address)) { tid = c.getLong(0); break }
                    }
                }
            } catch (e: Exception) {}
        }
        pendingOpen = mapOf("address" to address, "threadId" to tid)
        return true
    }

    /** Compose extras forwarded by ComposeSmsActivity (sms: links, shares). */
    private fun captureCompose(i: Intent?): Boolean {
        val address = i?.getStringExtra(ComposeSmsActivity.EXTRA_COMPOSE_ADDRESS)
        val body = i?.getStringExtra(ComposeSmsActivity.EXTRA_COMPOSE_BODY)
        if (address.isNullOrEmpty() && body.isNullOrEmpty()) return false
        pendingCompose = mapOf("address" to (address ?: ""), "body" to (body ?: ""))
        i?.removeExtra(ComposeSmsActivity.EXTRA_COMPOSE_ADDRESS)
        i?.removeExtra(ComposeSmsActivity.EXTRA_COMPOSE_BODY)
        return true
    }

    override fun onDestroy() {
        SmsStore.listener = null
        smsObserver?.let { try { contentResolver.unregisterContentObserver(it) } catch (e: Exception) {} }
        smsObserver = null
        smsChannelRef = null
        MmsSender.listener = null
        super.onDestroy()
    }

    // ------------------------------------------------------------------
    // Permissions
    // ------------------------------------------------------------------

    /** Runtime permission for a Dart-side name, or null if none is needed. */
    private fun permissionFor(name: String): String? = when (name) {
        "sms_read" -> Manifest.permission.READ_SMS
        "sms_send" -> Manifest.permission.SEND_SMS
        "sms_receive" -> Manifest.permission.RECEIVE_SMS
        "contacts" -> Manifest.permission.READ_CONTACTS
        // Needed to list SIM cards (SubscriptionManager) for dual-SIM sending.
        "phone_state" -> Manifest.permission.READ_PHONE_STATE
        "notifications" ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                Manifest.permission.POST_NOTIFICATIONS
            } else {
                null // Not a runtime permission before Android 13.
            }
        // Legacy names kept for backward compatibility.
        else -> null
    }

    private fun isKnownPermissionName(name: String): Boolean = name in KNOWN_PERMISSION_NAMES

    private fun isGranted(name: String): Boolean {
        if (!isKnownPermissionName(name)) return false
        val permission = permissionFor(name) ?: return true
        return ContextCompat.checkSelfPermission(this, permission) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun hasPermission(permission: String): Boolean =
        ContextCompat.checkSelfPermission(this, permission) ==
            PackageManager.PERMISSION_GRANTED

    // ------------------------------------------------------------------
    // Default SMS app role
    // ------------------------------------------------------------------

    /**
     * Role check: RoleManager.isRoleHeld(ROLE_SMS) on Android 10+ OR the
     * classic Telephony default package. Some MIUI builds update one of the
     * two noticeably later than the other, so either one counts.
     */
    private fun isDefaultSmsApp(): Boolean = SmsRole.isDefault(this)

    /**
     * Ask Android to make Neon Message the default SMS app.
     *
     * Android 10+ uses the RoleManager ROLE_SMS request dialog; older
     * versions use the ACTION_CHANGE_DEFAULT intent. Either way the pending
     * Dart result is resolved in [onActivityResult] once the user has
     * chosen, with the *actual* resulting state (not just the dialog's
     * result code, which is unreliable on some OEM builds).
     */
    private fun requestDefaultSmsApp(result: MethodChannel.Result) {
        if (isDefaultSmsApp()) {
            result.success(true)
            return
        }
        if (pendingRoleResult != null) {
            result.error("BUSY", "A default-SMS request is already in progress", null)
            return
        }
        val intent: Intent? = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val roleManager = getSystemService(RoleManager::class.java)
                if (roleManager != null && roleManager.isRoleAvailable(RoleManager.ROLE_SMS)) {
                    roleManager.createRequestRoleIntent(RoleManager.ROLE_SMS)
                } else {
                    null
                }
            } else {
                Intent(Telephony.Sms.Intents.ACTION_CHANGE_DEFAULT)
                    .putExtra(Telephony.Sms.Intents.EXTRA_PACKAGE_NAME, packageName)
            }
        } catch (e: Exception) {
            null
        }
        if (intent == null) {
            result.success(false)
            return
        }
        pendingRoleResult = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_CODE_ROLE_SMS)
        } catch (e: Exception) {
            pendingRoleResult = null
            result.success(false)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_CODE_ROLE_SMS) {
            // Trust the real role state over resultCode. Some Xiaomi/MIUI
            // builds publish the new default package a moment after the
            // dialog closes, so re-check after a short delay (and once
            // more) before resolving.
            val result = pendingRoleResult
            pendingRoleResult = null
            if (result != null) {
                if (isDefaultSmsApp()) {
                    result.success(true)
                } else {
                    val h = Handler(Looper.getMainLooper())
                    h.postDelayed({
                        if (isDefaultSmsApp()) {
                            result.success(true)
                        } else {
                            h.postDelayed({ result.success(isDefaultSmsApp()) }, 1000)
                        }
                    }, 500)
                }
            }
        }
        if (requestCode == REQUEST_CODE_PICK_ATTACHMENT) {
            val result = pendingAttachResult
            pendingAttachResult = null
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (result == null) return
            if (uri == null) { result.success(null); return }
            Thread {
                val copied = copyAttachment(uri)
                runOnUiThread { result.success(copied) }
            }.start()
        }
        if (requestCode == REQUEST_CODE_TAKE_PHOTO) {
            val result = pendingPhotoResult
            val file = pendingPhotoFile
            pendingPhotoResult = null
            pendingPhotoFile = null
            if (result == null) return
            if (resultCode == Activity.RESULT_OK && file != null && file.exists() && file.length() > 0) {
                result.success(mapOf<String, Any?>(
                    "path" to file.absolutePath, "name" to file.name,
                    "mime" to "image/jpeg", "size" to file.length()))
            } else {
                file?.delete()
                result.success(null)
            }
        }
        if (requestCode == REQUEST_CODE_PICK_FONT) {
            val result = pendingFontResult
            pendingFontResult = null
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (result == null) return
            if (uri == null) {
                result.success(null) // User cancelled the picker.
                return
            }
            // Copy off the platform thread; a font file is small, but there
            // is no reason to block the UI on provider I/O.
            Thread {
                val copied = copyPickedFont(uri)
                runOnUiThread { result.success(copied) }
            }.start()
        }
        if (requestCode == REQUEST_CODE_PICK_WALLPAPER) {
            val result = pendingWallpaperResult
            pendingWallpaperResult = null
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (result == null) return
            if (uri == null) {
                result.success(null)
                return
            }
            Thread {
                val copied = copyPickedWallpaper(uri)
                runOnUiThread { result.success(copied) }
            }.start()
        }
    }

    private fun pickWallpaper(result: MethodChannel.Result) {
        if (pendingWallpaperResult != null) {
            result.error("BUSY", "A wallpaper pick is already in progress", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "image/*"
        }
        pendingWallpaperResult = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_CODE_PICK_WALLPAPER)
        } catch (e: Exception) {
            pendingWallpaperResult = null
            result.success(null)
        }
    }

    /** Copy a picked image into filesDir/wallpapers/ (old ones removed). */
    private fun copyPickedWallpaper(uri: Uri): Map<String, Any?>? {
        return try {
            val dir = File(filesDir, "wallpapers")
            if (!dir.exists()) dir.mkdirs()
            dir.listFiles()?.forEach { it.delete() }
            val dest = File(dir, "wallpaper_${System.currentTimeMillis()}.img")
            val input = contentResolver.openInputStream(uri) ?: return null
            input.use { stream -> dest.outputStream().use { out -> stream.copyTo(out) } }
            mapOf<String, Any?>("path" to dest.absolutePath)
        } catch (e: Exception) {
            null
        }
    }

    // ------------------------------------------------------------------
    // Attachments (system pickers; no storage/camera permission needed)
    // ------------------------------------------------------------------

    /** Document picker for "image" or "audio"; resolved in onActivityResult. */
    private fun pickAttachment(kind: String?, result: MethodChannel.Result) {
        if (pendingAttachResult != null) {
            result.error("BUSY", "A pick is already in progress", null); return
        }
        val mime = if (kind == "audio") "audio/*" else "image/*"
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mime
        }
        pendingAttachResult = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_CODE_PICK_ATTACHMENT)
        } catch (e: Exception) {
            // Fallback for devices without a DocumentsUI handler.
            try {
                @Suppress("DEPRECATION")
                startActivityForResult(
                    Intent(Intent.ACTION_GET_CONTENT).setType(mime)
                        .addCategory(Intent.CATEGORY_OPENABLE),
                    REQUEST_CODE_PICK_ATTACHMENT)
            } catch (e2: Exception) {
                pendingAttachResult = null
                result.success(null)
            }
        }
    }

    /**
     * ACTION_IMAGE_CAPTURE into a FileProvider uri. Allowed without the
     * CAMERA permission because the manifest does not declare CAMERA.
     */
    private fun takePhoto(result: MethodChannel.Result) {
        if (pendingPhotoResult != null) {
            result.error("BUSY", "Camera already open", null); return
        }
        try {
            val dir = File(cacheDir, "attachments").apply { mkdirs() }
            val file = File(dir, "photo_${System.currentTimeMillis()}.jpg")
            val uri = FileProvider.getUriForFile(this, SmsRole.fileAuthority(this), file)
            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, uri)
                clipData = ClipData.newRawUri("photo", uri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            pendingPhotoResult = result
            pendingPhotoFile = file
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_CODE_TAKE_PHOTO)
        } catch (e: Exception) {
            pendingPhotoResult = null
            pendingPhotoFile?.delete()
            pendingPhotoFile = null
            result.success(mapOf("error" to "no_camera"))
        }
    }

    /** Copy a picked file into cacheDir/attachments; {path,name,mime,size}. */
    private fun copyAttachment(uri: Uri): Map<String, Any?>? {
        return try {
            var name: String? = null
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { c -> if (c.moveToFirst()) { val i = c.getColumnIndex(OpenableColumns.DISPLAY_NAME); if (i >= 0) name = c.getString(i) } }
            val mime = contentResolver.getType(uri) ?: "application/octet-stream"
            val safe = File(name ?: "attachment").name
                .replace(Regex("[^A-Za-z0-9._-]"), "_").ifBlank { "attachment" }.takeLast(60)
            val dir = File(cacheDir, "attachments").apply { mkdirs() }
            // Keep the folder small: drop copies older than a day.
            dir.listFiles()?.forEach {
                if (System.currentTimeMillis() - it.lastModified() > 86_400_000L) it.delete()
            }
            val dest = File(dir, "${System.currentTimeMillis()}_$safe")
            val input = contentResolver.openInputStream(uri) ?: return null
            var total = 0L
            input.use { inp ->
                dest.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = inp.read(buf)
                        if (n < 0) break
                        total += n
                        if (total > MAX_ATTACHMENT_BYTES) { dest.delete(); return mapOf("error" to "too_large") }
                        out.write(buf, 0, n)
                    }
                }
            }
            mapOf("path" to dest.absolutePath, "name" to (name ?: safe), "mime" to mime, "size" to total)
        } catch (e: Exception) {
            null
        }
    }

    // ------------------------------------------------------------------
    // MMS reading (sent/received MMS already in the provider)
    // ------------------------------------------------------------------

    private fun getMmsMessages(threadId: Long): List<Map<String, Any?>> {
        if (threadId <= 0) return emptyList()
        val out = ArrayList<Map<String, Any?>>()
        try {
            contentResolver.query(
                Telephony.Mms.CONTENT_URI,
                arrayOf(Telephony.Mms._ID, Telephony.Mms.DATE, Telephony.Mms.MESSAGE_BOX,
                    Telephony.Mms.SUBJECT, Telephony.Mms.MESSAGE_TYPE),
                "${Telephony.Mms.THREAD_ID} = ?", arrayOf(threadId.toString()),
                "${Telephony.Mms.DATE} DESC LIMIT $MAX_MMS"
            )?.use { c ->
                while (c.moveToNext()) {
                    val mType = c.getInt(4)
                    if (mType != 128 && mType != 132) continue // send-req / retrieve-conf
                    val id = c.getLong(0)
                    val box = c.getInt(2)
                    var text = ""
                    var kind = ""
                    var partId = -1L
                    var attachName = ""
                    contentResolver.query(
                        Uri.parse("content://mms/part"),
                        arrayOf(Telephony.Mms.Part._ID, Telephony.Mms.Part.CONTENT_TYPE,
                            Telephony.Mms.Part.TEXT, Telephony.Mms.Part.NAME,
                            Telephony.Mms.Part.CONTENT_LOCATION),
                        "${Telephony.Mms.Part.MSG_ID} = ?", arrayOf(id.toString()), null
                    )?.use { p ->
                        while (p.moveToNext()) {
                            val ct = (p.getString(1) ?: "").lowercase()
                            when {
                                ct == "text/plain" -> {
                                    val t = p.getString(2) ?: ""
                                    text = if (text.isEmpty()) t else "$text\n$t"
                                }
                                ct == "application/smil" -> {}
                                partId < 0 && (ct.startsWith("image/") || ct.startsWith("audio/") ||
                                    ct.startsWith("video/")) -> {
                                    partId = p.getLong(0)
                                    kind = ct.substringBefore('/')
                                    attachName = p.getString(3) ?: p.getString(4) ?: ""
                                }
                                partId < 0 && ct.isNotEmpty() -> {
                                    partId = p.getLong(0)
                                    kind = "file"
                                    attachName = p.getString(3) ?: p.getString(4) ?: ""
                                }
                            }
                        }
                    }
                    val status = when (box) {
                        Telephony.Mms.MESSAGE_BOX_OUTBOX -> "sending"
                        Telephony.Mms.MESSAGE_BOX_FAILED -> "failed"
                        else -> "sent"
                    }
                    out.add(mapOf(
                        "id" to id, "mmsId" to id, "isMms" to true,
                        "body" to text, "date" to c.getLong(1) * 1000L,
                        "mine" to (box != Telephony.Mms.MESSAGE_BOX_INBOX),
                        "status" to status, "subject" to (c.getString(3) ?: ""),
                        "attachKind" to kind, "partId" to partId, "attachName" to attachName
                    ))
                }
            }
        } catch (e: Exception) {}
        return out
    }

    private fun getMmsPart(partId: Long): ByteArray? {
        if (partId <= 0) return null
        return try {
            contentResolver.openInputStream(Uri.parse("content://mms/part/$partId"))?.use { inp ->
                val bos = java.io.ByteArrayOutputStream()
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val n = inp.read(buf)
                    if (n < 0) break
                    bos.write(buf, 0, n)
                    if (bos.size() > MAX_ATTACHMENT_BYTES) return null
                }
                bos.toByteArray()
            }
        } catch (e: Exception) {
            null
        }
    }

    private fun deleteMms(id: Long): Boolean {
        // No default-app gate (unreliable on HyperOS): the provider decides.
        if (id <= 0) return false
        return try {
            contentResolver.delete(Uri.parse("content://mms/$id"), null, null) > 0
        } catch (e: Exception) {
            android.util.Log.w(SmsStore.TAG, "deleteMms failed: ${e.javaClass.simpleName}")
            false
        }
    }

    // ------------------------------------------------------------------
    // Reading threads
    // ------------------------------------------------------------------

    /**
     * Latest message per address from the SMS inbox, newest first.
     *
     * Simplest sensible grouping: scan the inbox ordered by date DESC and
     * group by address in Kotlin — the first row seen for an address is its
     * latest message, and unread rows (read = 0) are counted along the way.
     * Capped at [MAX_THREADS] threads / [MAX_SCAN_ROWS] scanned rows.
     *
     * Returns an empty list when READ_SMS is not granted or anything fails,
     * so the Dart side can fall back to demo data.
     *
     * Note: inbox-only, so a thread containing only sent messages does not
     * appear. Widening this to Telephony.Sms.CONTENT_URI (all types) is a
     * small follow-up if Saeed wants sent-only threads listed.
     */
    private fun phoneKey(number: String): String {
        val d = number.filter { it.isDigit() }
        return if (d.length > 9) d.takeLast(9) else d
    }

    /** One query for all contact names, cached for two minutes. */
    private fun contactNames(): Map<String, String> {
        if (!hasPermission(Manifest.permission.READ_CONTACTS)) return emptyMap()
        val now = System.currentTimeMillis()
        if (now - contactMapAt < 120_000 && contactMap.isNotEmpty()) return contactMap
        val map = HashMap<String, String>()
        try {
            contentResolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                arrayOf(
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                    ContactsContract.CommonDataKinds.Phone.NUMBER
                ),
                null, null, null
            )?.use { c ->
                val nI = c.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                val pI = c.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                while (c.moveToNext()) {
                    val num = c.getString(pI) ?: continue
                    val name = c.getString(nI) ?: continue
                    val key = phoneKey(num)
                    if (key.isNotEmpty()) map.putIfAbsent(key, name)
                }
            }
        } catch (e: Exception) {}
        contactMap = map
        contactMapAt = now
        return map
    }

    /**
     * Fast path: the provider's own conversation table (one row per
     * thread) + canonical addresses, instead of scanning every SMS.
     */
    private fun getThreadsFast(): List<Map<String, Any?>>? {
        return try {
            val addrById = HashMap<Long, String>()
            contentResolver.query(
                Uri.parse("content://mms-sms/canonical-addresses"),
                arrayOf("_id", "address"), null, null, null
            )?.use { c ->
                while (c.moveToNext()) addrById[c.getLong(0)] = c.getString(1) ?: ""
            } ?: return null
            val unreadByThread = HashMap<Long, Int>()
            contentResolver.query(
                Telephony.Sms.Inbox.CONTENT_URI,
                arrayOf(Telephony.Sms.THREAD_ID),
                "${Telephony.Sms.READ} = 0", null, null
            )?.use { c ->
                while (c.moveToNext()) {
                    val t = c.getLong(0)
                    unreadByThread[t] = (unreadByThread[t] ?: 0) + 1
                }
            }
            val names = contactNames()
            val out = ArrayList<Map<String, Any?>>()
            contentResolver.query(
                Uri.parse("content://mms-sms/conversations?simple=true"),
                arrayOf("_id", "date", "recipient_ids", "snippet", "message_count"),
                null, null, "date DESC"
            )?.use { c ->
                while (c.moveToNext() && out.size < MAX_THREADS) {
                    if (c.getInt(4) <= 0) continue
                    val threadId = c.getLong(0)
                    val ids = (c.getString(2) ?: "").trim().split(" ")
                        .mapNotNull { it.toLongOrNull() }
                    val address = ids.mapNotNull { addrById[it] }
                        .filter { it.isNotEmpty() }.joinToString(", ")
                    if (address.isEmpty()) continue
                    val first = address.substringBefore(",")
                    out.add(
                        mapOf(
                            "threadId" to threadId,
                            "address" to address,
                            "name" to (names[phoneKey(first)] ?: ""),
                            "body" to (c.getString(3) ?: ""),
                            "date" to c.getLong(1),
                            "mine" to false,
                            "unread" to (unreadByThread[threadId] ?: 0)
                        )
                    )
                }
            } ?: return null
            if (out.isEmpty()) null else out
        } catch (e: Exception) {
            null
        }
    }

    /**
     * Provider threads + messages still waiting in the fallback store
     * (SmsStore), so a message whose provider write failed is still listed.
     */
    private fun getThreads(): List<Map<String, Any?>> {
        val base = getProviderThreads()
        val pending = try { SmsStore.all(this) } catch (e: Exception) { emptyList() }
        if (pending.isEmpty()) return base
        return try {
            val out = base.map { HashMap(it) }.toMutableList()
            val names by lazy {
                if (hasPermission(Manifest.permission.READ_CONTACTS)) contactNames() else emptyMap()
            }
            for ((_, group) in pending.groupBy { SmsStore.phoneKey(it.address) }) {
                val newest = group.maxByOrNull { it.date } ?: continue
                val unread = group.count { it.type == SmsStore.TYPE_INBOX && !it.read }
                val row = out.firstOrNull {
                    SmsStore.sameAddress((it["address"] as? String) ?: "", newest.address)
                }
                if (row != null) {
                    if (newest.date > ((row["date"] as? Long) ?: 0L)) {
                        row["body"] = newest.body
                        row["date"] = newest.date
                        row["mine"] = newest.type != SmsStore.TYPE_INBOX
                    }
                    row["unread"] = ((row["unread"] as? Int) ?: 0) + unread
                } else {
                    out.add(hashMapOf<String, Any?>(
                        "threadId" to -1L,
                        "address" to newest.address,
                        "name" to (names[phoneKey(newest.address)] ?: ""),
                        "body" to newest.body,
                        "date" to newest.date,
                        "mine" to (newest.type != SmsStore.TYPE_INBOX),
                        "unread" to unread
                    ))
                }
            }
            out.sortByDescending { (it["date"] as? Long) ?: 0L }
            out
        } catch (e: Exception) {
            base
        }
    }

    private fun getProviderThreads(): List<Map<String, Any?>> {
        if (!hasPermission(Manifest.permission.READ_SMS)) return emptyList()
        getThreadsFast()?.let { return it }
        return try {
            val canReadContacts = hasPermission(Manifest.permission.READ_CONTACTS)
            val nameCache = HashMap<String, String?>()
            val latest = LinkedHashMap<Long, ThreadAccumulator>()
            contentResolver.query(
                Telephony.Sms.CONTENT_URI,
                arrayOf(
                    Telephony.Sms.THREAD_ID, Telephony.Sms.ADDRESS,
                    Telephony.Sms.BODY, Telephony.Sms.DATE,
                    Telephony.Sms.READ, Telephony.Sms.TYPE
                ),
                null, null, "${Telephony.Sms.DATE} DESC"
            )?.use { c ->
                val tI = c.getColumnIndex(Telephony.Sms.THREAD_ID)
                val aI = c.getColumnIndex(Telephony.Sms.ADDRESS)
                val bI = c.getColumnIndex(Telephony.Sms.BODY)
                val dI = c.getColumnIndex(Telephony.Sms.DATE)
                val rI = c.getColumnIndex(Telephony.Sms.READ)
                val yI = c.getColumnIndex(Telephony.Sms.TYPE)
                var scanned = 0
                while (c.moveToNext() && scanned < MAX_SCAN_ROWS) {
                    scanned++
                    val threadId = c.getLong(tI)
                    val type = c.getInt(yI)
                    val unread = type == Telephony.Sms.MESSAGE_TYPE_INBOX && c.getInt(rI) == 0
                    val acc = latest[threadId]
                    if (acc == null) {
                        if (latest.size >= MAX_THREADS) continue
                        latest[threadId] = ThreadAccumulator(
                            address = c.getString(aI) ?: "",
                            body = c.getString(bI) ?: "",
                            date = c.getLong(dI),
                            mine = type != Telephony.Sms.MESSAGE_TYPE_INBOX,
                            unread = if (unread) 1 else 0
                        )
                    } else {
                        if (unread) acc.unread++
                        if (acc.address.isEmpty()) acc.address = c.getString(aI) ?: ""
                    }
                }
            }
            latest.map { (threadId, acc) ->
                val name = if (canReadContacts && acc.address.isNotEmpty()) {
                    nameCache.getOrPut(acc.address) {
                        contactNames()[phoneKey(acc.address)] ?: lookupContactName(acc.address)
                    }
                } else null
                mapOf<String, Any?>(
                    "threadId" to threadId,
                    "address" to acc.address,
                    "name" to (name ?: ""),
                    "body" to acc.body,
                    "date" to acc.date,
                    "mine" to acc.mine,
                    "unread" to acc.unread
                )
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    private class ThreadAccumulator(
        var address: String,
        val body: String,
        val date: Long,
        val mine: Boolean,
        var unread: Int
    )

    /** Every SMS of one conversation, oldest first (capped). */
    private fun getMessages(threadId: Long, address: String?): List<Map<String, Any?>> {
        val base = getProviderMessages(threadId, address)
        if (address.isNullOrBlank()) return base
        val pending = try { SmsStore.forAddress(this, address) } catch (e: Exception) { emptyList() }
        if (pending.isEmpty()) return base
        val out = ArrayList(base)
        for (p in pending) {
            // A sent SMS the system recorded itself is already in [base].
            val dup = base.any {
                it["body"] == p.body && (it["mine"] == true) == (p.type != SmsStore.TYPE_INBOX) &&
                    kotlin.math.abs(((it["date"] as? Long) ?: 0L) - p.date) < 10 * 60 * 1000L
            }
            if (!dup) out.add(p.toMessageMap())
        }
        out.sortBy { (it["date"] as? Long) ?: 0L }
        return out
    }

    private fun getProviderMessages(threadId: Long, address: String?): List<Map<String, Any?>> {
        if (!hasPermission(Manifest.permission.READ_SMS)) return emptyList()
        return try {
            val (sel, args) = if (threadId > 0) {
                "${Telephony.Sms.THREAD_ID} = ?" to arrayOf(threadId.toString())
            } else if (!address.isNullOrBlank()) {
                "${Telephony.Sms.ADDRESS} = ?" to arrayOf(address)
            } else return emptyList()
            val out = ArrayList<Map<String, Any?>>()
            contentResolver.query(
                Telephony.Sms.CONTENT_URI,
                arrayOf(
                    Telephony.Sms._ID, Telephony.Sms.BODY, Telephony.Sms.DATE,
                    Telephony.Sms.TYPE, Telephony.Sms.STATUS
                ),
                sel, args, "${Telephony.Sms.DATE} DESC LIMIT $MAX_MESSAGES"
            )?.use { c ->
                val iI = c.getColumnIndex(Telephony.Sms._ID)
                val bI = c.getColumnIndex(Telephony.Sms.BODY)
                val dI = c.getColumnIndex(Telephony.Sms.DATE)
                val yI = c.getColumnIndex(Telephony.Sms.TYPE)
                val sI = c.getColumnIndex(Telephony.Sms.STATUS)
                while (c.moveToNext()) {
                    val type = c.getInt(yI)
                    val status = when {
                        type == Telephony.Sms.MESSAGE_TYPE_FAILED -> "failed"
                        type == Telephony.Sms.MESSAGE_TYPE_OUTBOX ||
                            type == Telephony.Sms.MESSAGE_TYPE_QUEUED -> "sending"
                        sI >= 0 && c.getInt(sI) == Telephony.Sms.STATUS_COMPLETE -> "delivered"
                        else -> "sent"
                    }
                    out.add(
                        mapOf(
                            "id" to c.getLong(iI),
                            "body" to (c.getString(bI) ?: ""),
                            "date" to c.getLong(dI),
                            "mine" to (type != Telephony.Sms.MESSAGE_TYPE_INBOX),
                            "status" to status
                        )
                    )
                }
            }
            var tid = threadId
            if (tid <= 0 && !address.isNullOrBlank()) {
                try {
                    contentResolver.query(Telephony.Sms.CONTENT_URI, arrayOf(Telephony.Sms.THREAD_ID),
                        "${Telephony.Sms.ADDRESS} = ?", arrayOf(address), null)?.use { c ->
                        if (c.moveToFirst()) tid = c.getLong(0)
                    }
                } catch (e: Exception) {}
            }
            val mms = getMmsMessages(tid)
            if (mms.isNotEmpty()) {
                out.addAll(mms)
                out.sortByDescending { (it["date"] as? Long) ?: 0L }
                while (out.size > MAX_MESSAGES) out.removeAt(out.size - 1)
            }
            out.reverse()
            out
        } catch (e: Exception) {
            emptyList()
        }
    }

    /** Mark a conversation read (default SMS app only). */
    private fun markRead(threadId: Long, address: String?): Boolean {
        // No default-app gate (unreliable on HyperOS): the provider decides.
        SmsStore.markRead(this, address)
        if (threadId <= 0) return true
        return try {
            val v = ContentValues().apply {
                put(Telephony.Sms.READ, 1)
                put(Telephony.Sms.SEEN, 1)
            }
            contentResolver.update(
                Telephony.Sms.CONTENT_URI, v,
                "${Telephony.Sms.THREAD_ID} = ? AND ${Telephony.Sms.READ} = 0",
                arrayOf(threadId.toString())
            )
            true
        } catch (e: Exception) {
            android.util.Log.w(SmsStore.TAG, "markRead failed: ${e.javaClass.simpleName}")
            false
        }
    }

    /** Permanently delete SMS matching address + body (provider + fallback store). */
    private fun deleteSms(address: String?, body: String?): Boolean {
        if (address.isNullOrBlank() || body == null) return false
        val hadPending = SmsStore.forAddress(this, address).any { it.body == body }
        SmsStore.delete(this, address, body)
        return try {
            contentResolver.delete(
                Telephony.Sms.CONTENT_URI,
                "${Telephony.Sms.ADDRESS} = ? AND ${Telephony.Sms.BODY} = ?",
                arrayOf(address, body)
            ) > 0 || hadPending
        } catch (e: Exception) {
            android.util.Log.w(SmsStore.TAG, "deleteSms failed: ${e.javaClass.simpleName}")
            hadPending
        }
    }

    /** Phone contacts with a number, sorted by name. */
    private fun getContacts(): List<Map<String, Any?>> {
        if (!hasPermission(Manifest.permission.READ_CONTACTS)) return emptyList()
        return try {
            val out = ArrayList<Map<String, Any?>>()
            val seen = HashSet<String>()
            contentResolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                arrayOf(
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                    ContactsContract.CommonDataKinds.Phone.NUMBER
                ),
                null, null,
                "${ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME} COLLATE LOCALIZED ASC"
            )?.use { c ->
                val nI = c.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                val pI = c.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                while (c.moveToNext() && out.size < MAX_CONTACTS) {
                    val number = c.getString(pI) ?: continue
                    val name = c.getString(nI) ?: number
                    val key = name + "|" + number.filter { it.isDigit() || it == '+' }
                    if (!seen.add(key)) continue
                    out.add(mapOf("name" to name, "number" to number))
                }
            }
            out
        } catch (e: Exception) {
            emptyList()
        }
    }

    private fun runAsync(result: MethodChannel.Result, block: () -> Any?) {
        Thread {
            val value = try { block() } catch (e: Exception) { null }
            runOnUiThread { result.success(value) }
        }.start()
    }

    /** Display name for a phone number via PhoneLookup, or null. */
    private fun lookupContactName(address: String): String? {
        return try {
            val uri = Uri.withAppendedPath(
                ContactsContract.PhoneLookup.CONTENT_FILTER_URI,
                Uri.encode(address)
            )
            contentResolver.query(
                uri,
                arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    cursor.getString(
                        cursor.getColumnIndex(ContactsContract.PhoneLookup.DISPLAY_NAME)
                    )
                } else {
                    null
                }
            }
        } catch (e: Exception) {
            null
        }
    }

    // ------------------------------------------------------------------
    // SIM cards (dual-SIM sending)
    // ------------------------------------------------------------------

    /**
     * Active SIM subscriptions for the Dart SIM picker. Empty list when
     * READ_PHONE_STATE is not granted, on very old Android, or on any
     * failure — the Dart side then falls back to its demo SIMs.
     */
    @Suppress("DEPRECATION") // SubscriptionInfo.number, deprecated in API 33.
    private fun getSims(): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP_MR1) {
            return emptyList()
        }
        if (!hasPermission(Manifest.permission.READ_PHONE_STATE)) {
            return emptyList()
        }
        return try {
            val manager = getSystemService(Context.TELEPHONY_SUBSCRIPTION_SERVICE)
                as? SubscriptionManager ?: return emptyList()
            val infos = manager.activeSubscriptionInfoList ?: return emptyList()
            infos.map { info ->
                mapOf<String, Any?>(
                    "subscriptionId" to info.subscriptionId,
                    "slot" to info.simSlotIndex,
                    "carrier" to (info.carrierName?.toString() ?: ""),
                    "number" to (info.number ?: ""),
                    "displayName" to (info.displayName?.toString() ?: "")
                )
            }
        } catch (e: SecurityException) {
            emptyList()
        } catch (e: Exception) {
            emptyList()
        }
    }

    /** Default SMS subscription id, or -1 when there is none / unknown. */
    private fun getDefaultSim(): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return -1
        return try {
            val id = SubscriptionManager.getDefaultSmsSubscriptionId()
            if (id == SubscriptionManager.INVALID_SUBSCRIPTION_ID) -1 else id
        } catch (e: Exception) {
            -1
        }
    }

    // ------------------------------------------------------------------
    // PIN storage (settings channel)
    // ------------------------------------------------------------------
    //
    // Only a salted SHA-256 hash is stored, under
    // "pin_hash_<scope>"/"pin_salt_<scope>" in the settings preferences.
    // The plain PIN is never stored or logged. Scope is "app" or a thread
    // id (chosen by Dart). The generic settings getAll/set deliberately
    // hide/refuse these keys (see configureFlutterEngine) so the hash does
    // not leak into Dart settings state or get overwritten by accident.

    private fun hashPin(salt: ByteArray, pin: String): ByteArray {
        val digest = MessageDigest.getInstance("SHA-256")
        digest.update(salt)
        return digest.digest(pin.toByteArray(Charsets.UTF_8))
    }

    private fun setPin(prefs: SharedPreferences, scope: String?, pin: String?): Boolean {
        if (scope.isNullOrBlank() || pin.isNullOrEmpty()) return false
        return try {
            val salt = ByteArray(16)
            SecureRandom().nextBytes(salt)
            prefs.edit()
                .putString(
                    "pin_salt_$scope",
                    Base64.encodeToString(salt, Base64.NO_WRAP)
                )
                .putString(
                    "pin_hash_$scope",
                    Base64.encodeToString(hashPin(salt, pin), Base64.NO_WRAP)
                )
                .apply()
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun verifyPin(
        prefs: SharedPreferences,
        scope: String?,
        pin: String?
    ): Boolean {
        if (scope.isNullOrBlank() || pin.isNullOrEmpty()) return false
        return try {
            val saltB64 = prefs.getString("pin_salt_$scope", null) ?: return false
            val hashB64 = prefs.getString("pin_hash_$scope", null) ?: return false
            val salt = Base64.decode(saltB64, Base64.NO_WRAP)
            val expected = Base64.decode(hashB64, Base64.NO_WRAP)
            // MessageDigest.isEqual compares in constant time for
            // equal-length inputs, so this does not leak how much matched.
            MessageDigest.isEqual(expected, hashPin(salt, pin))
        } catch (e: Exception) {
            false
        }
    }

    private fun hasPin(prefs: SharedPreferences, scope: String?): Boolean {
        if (scope.isNullOrBlank()) return false
        return prefs.contains("pin_hash_$scope") &&
            prefs.contains("pin_salt_$scope")
    }

    private fun clearPin(prefs: SharedPreferences, scope: String?): Boolean {
        if (scope.isNullOrBlank()) return false
        prefs.edit()
            .remove("pin_hash_$scope")
            .remove("pin_salt_$scope")
            .apply()
        return true
    }

    // ------------------------------------------------------------------
    // Custom font picker (settings channel)
    // ------------------------------------------------------------------

    /**
     * Open the system document picker for a font file. The pending Dart
     * result is resolved in [onActivityResult] with {path, name} after the
     * file has been copied into filesDir/fonts/, or null on cancel/failure.
     */
    private fun pickFont(result: MethodChannel.Result) {
        if (pendingFontResult != null) {
            result.error("BUSY", "A font pick is already in progress", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            // Font files are reported under many mime types (and often as
            // application/octet-stream), so accept everything and narrow
            // with EXTRA_MIME_TYPES as a hint to the picker.
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("font/*", "application/octet-stream")
            )
        }
        pendingFontResult = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_CODE_PICK_FONT)
        } catch (e: Exception) {
            pendingFontResult = null
            result.success(null)
        }
    }

    /** Copy a picked font into filesDir/fonts/; {path, name} or null. */
    private fun copyPickedFont(uri: Uri): Map<String, Any?>? {
        return try {
            var displayName: String? = null
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) displayName = cursor.getString(idx)
                }
            }
            val name = displayName?.takeIf { it.isNotBlank() } ?: "custom-font"
            // Keep only a safe file name (no path separators from provider).
            val safeName = File(name).name
                .replace(Regex("[^A-Za-z0-9._-]"), "_")
                .ifBlank { "custom-font" }
            val dir = File(filesDir, "fonts")
            if (!dir.exists()) dir.mkdirs()
            // Timestamp prefix: re-picking never clobbers a font in use.
            val dest = File(dir, "${System.currentTimeMillis()}_$safeName")
            val input = contentResolver.openInputStream(uri) ?: return null
            input.use { stream ->
                dest.outputStream().use { out -> stream.copyTo(out) }
            }
            mapOf<String, Any?>("path" to dest.absolutePath, "name" to name)
        } catch (e: Exception) {
            null
        }
    }

    // ------------------------------------------------------------------
    // Opening links
    // ------------------------------------------------------------------

    /**
     * Open an http(s) link in the browser. Other schemes are refused: URLs
     * come from message bodies (untrusted), so this must not become a
     * generic "fire any intent" hole (tel:, intent:, file:, ...).
     */
    private fun openUrl(url: String?): Boolean {
        if (url.isNullOrBlank()) return false
        return try {
            val uri = Uri.parse(url.trim())
            val scheme = uri.scheme?.lowercase()
            if (scheme != "http" && scheme != "https") return false
            startActivity(Intent(Intent.ACTION_VIEW, uri))
            true
        } catch (e: Exception) {
            false
        }
    }

    // ------------------------------------------------------------------
    // Sending
    // ------------------------------------------------------------------

    /**
     * Send an SMS via SmsManager (multipart for long texts). When Neon
     * Message is the default SMS app the message is also written to the
     * Sent box (only the default app may write to the provider); that write
     * is best-effort and never fails the send.
     *
     * [subscriptionId] picks the SIM (-1 = system default). When
     * [deliveryReport] is true a delivery PendingIntent is attached; the
     * broadcast lands in DeliveryReceiver (currently a logging skeleton —
     * it does not yet update message status in the provider/UI).
     *
     * [asMms] is ignored here: real MMS goes through the "sendMms" channel
     * method (MmsSender in Mms.kt — PDU + sendMultimediaMessage).
     */
    private fun sendSms(
        address: String?,
        text: String?,
        subscriptionId: Int = -1,
        deliveryReport: Boolean = false,
        asMms: Boolean = false
    ): Boolean {
        if (address.isNullOrBlank() || text.isNullOrEmpty()) return false
        if (!hasPermission(Manifest.permission.SEND_SMS)) return false
        return try {
            val smsManager = smsManagerFor(subscriptionId) ?: return false

            val parts = smsManager.divideMessage(text)
            if (parts.size <= 1) {
                smsManager.sendTextMessage(
                    address,
                    null,
                    text,
                    null,
                    if (deliveryReport) deliveryPendingIntent(0) else null
                )
            } else {
                val deliveryIntents: ArrayList<PendingIntent?>? =
                    if (deliveryReport) {
                        ArrayList(parts.indices.map { deliveryPendingIntent(it) })
                    } else {
                        null
                    }
                smsManager.sendMultipartTextMessage(
                    address,
                    null,
                    parts,
                    null,
                    deliveryIntents
                )
            }

            // Always recorded in Sent; no default-app gate (unreliable on
            // HyperOS). A failed write goes to the fallback store.
            SmsStore.recordSent(applicationContext, address, text, subscriptionId)
            true
        } catch (e: Exception) {
            false
        }
    }

    /** SmsManager for [subscriptionId] (-1/invalid = system default). */
    private fun smsManagerFor(subscriptionId: Int): SmsManager? {
        val base: SmsManager? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                getSystemService(SmsManager::class.java)
            } else {
                @Suppress("DEPRECATION")
                SmsManager.getDefault()
            }
        if (subscriptionId == -1 ||
            subscriptionId == SubscriptionManager.INVALID_SUBSCRIPTION_ID
        ) {
            return base
        }
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                base?.createForSubscriptionId(subscriptionId) ?: base
            } else {
                @Suppress("DEPRECATION")
                SmsManager.getSmsManagerForSubscriptionId(subscriptionId)
            }
        } catch (e: Exception) {
            base
        }
    }

    /**
     * Delivery-report PendingIntent for one message part. Fires
     * [ACTION_SMS_DELIVERED] at DeliveryReceiver with resultCode
     * Activity.RESULT_OK when the carrier confirms delivery. No address or
     * body extras — nothing sensitive rides in the broadcast.
     */
    private fun deliveryPendingIntent(partIndex: Int): PendingIntent {
        val intent = Intent(ACTION_SMS_DELIVERED).setPackage(packageName)
        // Unique request code per send/part so concurrent sends do not
        // overwrite each other's PendingIntent.
        val requestCode =
            ((System.currentTimeMillis() % 1_000_000L).toInt() * 16) + partIndex
        return PendingIntent.getBroadcast(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    // ------------------------------------------------------------------
    // Flutter channels
    // ------------------------------------------------------------------

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "neon_message/permissions")
            .setMethodCallHandler { call, result ->
                val name = call.argument<String>("name") ?: ""
                when (call.method) {
                    "check" -> result.success(isGranted(name))
                    "request" -> {
                        val permission = permissionFor(name)
                        when {
                            !isKnownPermissionName(name) -> result.success(false)
                            permission == null -> result.success(true)
                            isGranted(name) -> result.success(true)
                            pendingPermissionResult != null ->
                                result.error(
                                    "BUSY",
                                    "Another permission request is in progress",
                                    null
                                )
                            else -> {
                                pendingPermissionResult = result
                                pendingPermissionName = name
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(permission),
                                    REQUEST_CODE_PERMISSION
                                )
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        val prefs = getSharedPreferences("neon_message_settings", Context.MODE_PRIVATE)
        MethodChannel(messenger, "neon_message/settings")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // PIN hash/salt keys are filtered out: Dart settings
                    // state never needs them (see PIN section above).
                    "getAll" -> result.success(
                        HashMap(
                            prefs.all.filterKeys { key ->
                                !key.startsWith("pin_hash_") &&
                                    !key.startsWith("pin_salt_")
                            }
                        )
                    )
                    "setPin" -> result.success(
                        setPin(
                            prefs,
                            call.argument<String>("scope"),
                            call.argument<String>("pin")
                        )
                    )
                    "verifyPin" -> result.success(
                        verifyPin(
                            prefs,
                            call.argument<String>("scope"),
                            call.argument<String>("pin")
                        )
                    )
                    "hasPin" -> result.success(
                        hasPin(prefs, call.argument<String>("scope"))
                    )
                    "clearPin" -> result.success(
                        clearPin(prefs, call.argument<String>("scope"))
                    )
                    "pickFont" -> pickFont(result)
                    "pickWallpaper" -> pickWallpaper(result)
                    "getAppIcon" -> result.success(IconSwitcher.current(this))
                    "setAppIcon" -> result.success(
                        IconSwitcher.set(this, call.argument<String>("icon"))
                    )
                    "set" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<Any>("value")
                        if (key != null &&
                            (key.startsWith("pin_hash_") ||
                                key.startsWith("pin_salt_"))
                        ) {
                            // PIN material only moves through setPin/clearPin.
                            result.error(
                                "FORBIDDEN",
                                "PIN keys cannot be set directly",
                                null
                            )
                        } else if (key == null || value == null) {
                            result.error("BAD_ARGS", "key/value required", null)
                        } else {
                            val editor = prefs.edit()
                            when (value) {
                                is Boolean -> editor.putBoolean(key, value)
                                is Int -> editor.putInt(key, value)
                                is Long -> editor.putLong(key, value)
                                is Double -> editor.putFloat(key, value.toFloat())
                                is Float -> editor.putFloat(key, value)
                                is String -> editor.putString(key, value)
                                else -> editor.putString(key, value.toString())
                            }
                            editor.apply()
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        val smsChannel = MethodChannel(messenger, "neon_message/sms")
        smsChannelRef = smsChannel
        if (smsObserver == null) {
            smsObserver = object : ContentObserver(Handler(Looper.getMainLooper())) {
                override fun onChange(selfChange: Boolean) {
                    try { smsChannelRef?.invokeMethod("smsChanged", null) } catch (e: Exception) {}
                }
            }
            try {
                contentResolver.registerContentObserver(
                    Uri.parse("content://sms"), true, smsObserver!!
                )
                contentResolver.registerContentObserver(
                    Uri.parse("content://mms"), true, smsObserver!!
                )
            } catch (e: Exception) {}
        }
        SmsStore.listener = {
            try { smsChannelRef?.invokeMethod("smsChanged", null) } catch (e: Exception) {}
        }
        syncPendingAsync()
        MmsSender.listener = { token, ok ->
            try {
                smsChannelRef?.invokeMethod("mmsResult", mapOf("token" to token, "ok" to ok))
            } catch (e: Exception) {}
        }
        smsChannel
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickAttachment" -> pickAttachment(call.argument<String>("kind"), result)
                    "takePhoto" -> takePhoto(result)
                    "takeOpenThread" -> {
                        result.success(pendingOpen)
                        pendingOpen = null
                    }
                    "takeCompose" -> {
                        result.success(pendingCompose)
                        pendingCompose = null
                    }
                    "sendMms" -> {
                        val app = applicationContext
                        Thread {
                            val r = try {
                                MmsSender.send(
                                    app,
                                    address = call.argument<String>("address") ?: "",
                                    text = call.argument<String>("text"),
                                    subject = call.argument<String>("subject"),
                                    attachmentPath = call.argument<String>("path"),
                                    attachmentMime = call.argument<String>("mime"),
                                    attachmentName = call.argument<String>("name"),
                                    subscriptionId = call.argument<Int>("subscriptionId") ?: -1,
                                    token = call.argument<String>("token") ?: ""
                                )
                            } catch (e: Exception) {
                                MmsSender.Result(false, "exception")
                            }
                            runOnUiThread {
                                result.success(mapOf("ok" to r.ok, "error" to r.error))
                            }
                        }.start()
                    }
                    "mmsMaxSize" -> result.success(
                        MmsSender.maxMessageSize(this, call.argument<Int>("subscriptionId") ?: -1))
                    "getMmsPart" -> runAsync(result) {
                        getMmsPart((call.argument<Number>("partId") ?: -1).toLong())
                    }
                    "deleteMms" -> runAsync(result) {
                        deleteMms((call.argument<Number>("id") ?: -1).toLong())
                    }
                    "scheduleSms" -> runAsync(result) {
                        ScheduledSms.add(
                            applicationContext,
                            call.argument<String>("address") ?: "",
                            call.argument<String>("text") ?: "",
                            (call.argument<Number>("at") ?: 0).toLong(),
                            call.argument<Int>("subscriptionId") ?: -1
                        )?.toMap()
                    }
                    "cancelScheduled" -> runAsync(result) {
                        ScheduledSms.cancel(applicationContext,
                            (call.argument<Number>("id") ?: -1).toLong())
                    }
                    "getScheduled" -> runAsync(result) {
                        val addr = call.argument<String>("address")
                        ScheduledSms.load(applicationContext)
                            .filter { addr.isNullOrEmpty() || it.address == addr }
                            .map { it.toMap() }
                    }
                    "canExactAlarm" -> result.success(ScheduledSms.canExact(this))
                    "isDefaultSmsApp" -> result.success(isDefaultSmsApp())
                    "requestDefaultSmsApp" -> requestDefaultSmsApp(result)
                    // Provider queries can be slow on huge inboxes; they run
                    // on the platform thread here for simplicity (capped
                    // scan). Move to a background thread if it ever janks.
                    "getThreads" -> runAsync(result) { getThreads() }
                    "getMessages" -> runAsync(result) {
                        getMessages(
                            (call.argument<Number>("threadId") ?: -1).toLong(),
                            call.argument<String>("address")
                        )
                    }
                    "getContacts" -> runAsync(result) { getContacts() }
                    "deleteSms" -> runAsync(result) {
                        deleteSms(call.argument<String>("address"), call.argument<String>("body"))
                    }
                    "markRead" -> runAsync(result) {
                        markRead((call.argument<Number>("threadId") ?: -1).toLong(),
                            call.argument<String>("address"))
                    }
                    "getSims" -> result.success(getSims())
                    "getDefaultSim" -> result.success(getDefaultSim())
                    "openUrl" -> result.success(
                        openUrl(call.argument<String>("url"))
                    )
                    "sendSms" -> result.success(
                        sendSms(
                            address = call.argument<String>("address"),
                            text = call.argument<String>("text"),
                            subscriptionId =
                                call.argument<Int>("subscriptionId") ?: -1,
                            deliveryReport =
                                call.argument<Boolean>("deliveryReport")
                                    ?: false,
                            asMms = call.argument<Boolean>("asMms") ?: false
                        )
                    )
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_CODE_PERMISSION) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
            pendingPermissionName = null
        }
    }

    companion object {
        private const val REQUEST_CODE_PERMISSION = 2601
        private const val REQUEST_CODE_ROLE_SMS = 2602
        private const val REQUEST_CODE_PICK_FONT = 2603
        private const val REQUEST_CODE_PICK_WALLPAPER = 2604
        private const val REQUEST_CODE_PICK_ATTACHMENT = 2605
        private const val REQUEST_CODE_TAKE_PHOTO = 2606
        private const val MAX_ATTACHMENT_BYTES = 20L * 1024 * 1024
        private const val MAX_MMS = 300

        // number (last 9 digits) -> contact name, refreshed at most every 2 min
        @Volatile private var contactMap: Map<String, String> = emptyMap()
        @Volatile private var contactMapAt = 0L
        private const val MAX_THREADS = 500
        private const val MAX_SCAN_ROWS = 20000
        private const val MAX_MESSAGES = 2000
        private const val MAX_CONTACTS = 5000

        /** Delivery-report broadcast; handled by DeliveryReceiver. */
        const val ACTION_SMS_DELIVERED =
            "com.saeedbz.neonmessage.SMS_DELIVERED"

        private val KNOWN_PERMISSION_NAMES = setOf(
            "sms_read", "sms_send", "sms_receive",
            "contacts", "notifications", "phone_state"
        )
    }
}
