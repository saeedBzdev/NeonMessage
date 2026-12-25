package com.saeedbz.neonmessage

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.provider.MediaStore
import androidx.core.content.FileProvider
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
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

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
 *    storage (setPin/verifyPin/hasPin/clearPin — PBKDF2WithHmacSHA256 hash;
 *    legacy salted SHA-256 hashes are migrated on first successful login,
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
    private var pendingWallpaperSlot: String? = null
    private var smsObserver: ContentObserver? = null
    private var pendingAttachResult: MethodChannel.Result? = null
    private var pendingCompose: Map<String, Any?>? = null
    private var pendingPhotoResult: MethodChannel.Result? = null
    private var pendingPhotoFile: File? = null

    private var pendingOpen: Map<String, Any?>? = null
    private var pendingBackupResult: MethodChannel.Result? = null
    private var audioPlayer: android.media.MediaPlayer? = null
    private var audioPartId: Long = -1L

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        requestHighRefreshRate()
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
        requestHighRefreshRate()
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

    /**
     * 1.3.6: on 90/120/144 Hz screens, ask for the panel's fastest mode at
     * the current resolution. Many phones (Xiaomi/HyperOS, OnePlus, Samsung
     * "adaptive") keep apps at 60 Hz unless the window asks; Flutter then
     * renders at whatever rate the display runs. The system still caps it
     * (battery saver, the user's own refresh-rate setting, thermal limits),
     * and nothing changes on a 60 Hz screen. Plain window attribute, no
     * library; any OEM error is ignored.
     */
    private fun requestHighRefreshRate() {
        try {
            val d = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            } ?: return
            val current = d.mode
            val best = d.supportedModes
                .filter {
                    it.physicalWidth == current.physicalWidth &&
                        it.physicalHeight == current.physicalHeight
                }
                .maxByOrNull { it.refreshRate } ?: return
            val lp = window.attributes
            if (lp.preferredDisplayModeId == best.modeId) return
            if (best.refreshRate <= current.refreshRate + 0.5f &&
                lp.preferredDisplayModeId == 0) return
            lp.preferredDisplayModeId = best.modeId
            window.attributes = lp
        } catch (e: Exception) {
            // OEM display quirks: keep the system default.
        }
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
        stopAudio()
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
        if (requestCode == REQUEST_CODE_BACKUP_EXPORT || requestCode == REQUEST_CODE_BACKUP_IMPORT) {
            val result = pendingBackupResult
            pendingBackupResult = null
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (result == null) return
            if (uri == null) { result.success(mapOf("ok" to false, "error" to "cancelled")); return }
            val app = applicationContext
            val export = requestCode == REQUEST_CODE_BACKUP_EXPORT
            Thread {
                val progress: (String, Int, Int) -> Unit = { phase, done, total ->
                    runOnUiThread {
                        try {
                            smsChannelRef?.invokeMethod("backupProgress",
                                mapOf("phase" to phase, "done" to done, "total" to total))
                        } catch (e: Exception) {}
                    }
                }
                val r = try {
                    if (export) BackupManager.export(app, uri, appVersion().first, progress)
                    else BackupManager.import(app, uri, progress)
                } catch (e: Exception) {
                    BackupManager.Result(false, error = "exception")
                }
                runOnUiThread {
                    result.success(mapOf("ok" to r.ok, "sms" to r.sms, "mms" to r.mms,
                        "skipped" to r.skipped, "error" to r.error))
                }
            }.start()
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
            val slot = pendingWallpaperSlot
            pendingWallpaperResult = null
            pendingWallpaperSlot = null
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (result == null) return
            if (uri == null) {
                result.success(null)
                return
            }
            Thread {
                val copied = copyPickedWallpaper(uri, slot)
                runOnUiThread { result.success(copied) }
            }.start()
        }
    }

    private fun pickWallpaper(slot: String?, result: MethodChannel.Result) {
        if (pendingWallpaperResult != null) {
            result.error("BUSY", "A wallpaper pick is already in progress", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "image/*"
        }
        pendingWallpaperResult = result
        pendingWallpaperSlot = slot?.takeIf { it.isNotEmpty() }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_CODE_PICK_WALLPAPER)
        } catch (e: Exception) {
            pendingWallpaperResult = null
            pendingWallpaperSlot = null
            result.success(null)
        }
    }

    /**
     * Copy a picked image into filesDir/wallpapers/. The app wallpaper is
     * wallpaper_<time>.img; a conversation's is chat_<sha1(address)>_<time>.img.
     * Only the same slot's previous file is removed, so picking one chat's
     * wallpaper never deletes the app's or another chat's image.
     */
    private fun copyPickedWallpaper(uri: Uri, slot: String?): Map<String, Any?>? {
        return try {
            val dir = File(filesDir, "wallpapers")
            if (!dir.exists()) dir.mkdirs()
            val prefix = if (slot == null) "wallpaper_" else {
                val md = java.security.MessageDigest.getInstance("SHA-1")
                "chat_" + md.digest(slot.toByteArray(Charsets.UTF_8))
                    .joinToString("") { "%02x".format(it) } + "_"
            }
            val dest = File(dir, "$prefix${System.currentTimeMillis()}.img")
            val input = contentResolver.openInputStream(uri) ?: return null
            input.use { stream -> dest.outputStream().use { out -> stream.copyTo(out) } }
            // Remove the slot's older files only after the new copy worked.
            dir.listFiles()?.forEach {
                if (it.name.startsWith(prefix) && it.name != dest.name) it.delete()
            }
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
                    Telephony.Mms.SUBJECT, Telephony.Mms.MESSAGE_TYPE,
                    Telephony.Mms.MESSAGE_SIZE),
                "${Telephony.Mms.THREAD_ID} = ?", arrayOf(threadId.toString()),
                "${Telephony.Mms.DATE} DESC LIMIT $MAX_MMS"
            )?.use { c ->
                while (c.moveToNext()) {
                    val mType = c.getInt(4)
                    val id = c.getLong(0)
                    val box = c.getInt(2)
                    if (mType == MmsDownloader.M_TYPE_NOTIFICATION) {
                        // Incoming MMS not downloaded yet: "Tap to download".
                        out.add(mapOf(
                            "id" to id, "mmsId" to id, "isMms" to true, "body" to "",
                            "date" to c.getLong(1) * 1000L, "mine" to false, "status" to "sent",
                            "subject" to (c.getString(3) ?: ""), "attachKind" to "",
                            "partId" to -1L, "attachName" to "",
                            "mmsState" to MmsDownloader.state(this, id),
                            "mmsSize" to c.getLong(5)
                        ))
                        continue
                    }
                    if (mType != 128 && mType != 132) continue // send-req / retrieve-conf
                    val images = ArrayList<Long>()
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
                                ct.startsWith("image/") && partId >= 0 && kind == "image" -> {
                                    images.add(p.getLong(0)) // further pictures
                                }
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
                        "attachKind" to kind, "partId" to partId, "attachName" to attachName,
                        "moreImages" to images
                    ))
                }
            }
        } catch (e: Exception) {}
        return out
    }

    // ------------------------------------------------------------------
    // 1.3.5: app info, drafts, mark unread, audio parts, backup pickers
    // ------------------------------------------------------------------

    /** (versionName, versionCode) of the running APK. */
    private fun appVersion(): Pair<String, Long> = try {
        val pi = packageManager.getPackageInfo(packageName, 0)
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) pi.longVersionCode
        else @Suppress("DEPRECATION") pi.versionCode.toLong()
        (pi.versionName ?: "") to code
    } catch (e: Exception) { "" to 0L }

    private fun startBackupPicker(export: Boolean, result: MethodChannel.Result) {
        if (pendingBackupResult != null) {
            result.success(mapOf("ok" to false, "error" to "busy")); return
        }
        pendingBackupResult = result
        val intent = if (export) {
            val stamp = java.text.SimpleDateFormat("yyyyMMdd-HHmm", java.util.Locale.US)
                .format(java.util.Date())
            Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "application/zip"
                putExtra(Intent.EXTRA_TITLE, "NeonMessage-backup-$stamp.zip")
            }
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/zip",
                    "application/x-zip-compressed", "application/octet-stream"))
            }
        }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent,
                if (export) REQUEST_CODE_BACKUP_EXPORT else REQUEST_CODE_BACKUP_IMPORT)
        } catch (e: Exception) {
            pendingBackupResult = null
            result.success(mapOf("ok" to false, "error" to "no_picker"))
        }
    }

    /**
     * Mirrors the composer draft into the system SMS provider (Sms.Draft,
     * type 3) so other SMS apps and backups see it. Best effort: the Dart
     * side keeps its own copy. Empty [text] removes it.
     */
    private fun saveProviderDraft(threadId: Long, address: String?, text: String?): Boolean {
        if (address.isNullOrBlank()) return false
        return try {
            val cr = contentResolver
            val where = if (threadId > 0) "${Telephony.Sms.THREAD_ID} = ?" else "${Telephony.Sms.ADDRESS} = ?"
            val arg = if (threadId > 0) threadId.toString() else address
            cr.delete(Telephony.Sms.Draft.CONTENT_URI, where, arrayOf(arg))
            if (text.isNullOrBlank()) return true
            val v = ContentValues().apply {
                put(Telephony.Sms.ADDRESS, address)
                put(Telephony.Sms.BODY, text)
                put(Telephony.Sms.DATE, System.currentTimeMillis())
                put(Telephony.Sms.TYPE, Telephony.Sms.MESSAGE_TYPE_DRAFT)
                put(Telephony.Sms.READ, 1)
                put(Telephony.Sms.SEEN, 1)
                if (threadId > 0) put(Telephony.Sms.THREAD_ID, threadId)
            }
            (cr.insert(Telephony.Sms.Draft.CONTENT_URI, v)?.lastPathSegment?.toLongOrNull() ?: -1L) > 0
        } catch (e: Exception) {
            android.util.Log.w(SmsStore.TAG, "draft mirror failed: ${e.javaClass.simpleName}")
            false
        }
    }

    /** Marks the newest received message of a thread unread. */
    private fun markUnread(threadId: Long): Boolean {
        if (threadId <= 0) return false
        return try {
            var smsId = -1L; var smsDate = 0L
            contentResolver.query(Telephony.Sms.Inbox.CONTENT_URI,
                arrayOf(Telephony.Sms._ID, Telephony.Sms.DATE),
                "${Telephony.Sms.THREAD_ID} = ?", arrayOf(threadId.toString()),
                "${Telephony.Sms.DATE} DESC LIMIT 1")?.use {
                if (it.moveToFirst()) { smsId = it.getLong(0); smsDate = it.getLong(1) }
            }
            var mmsId = -1L; var mmsDate = 0L
            try {
                contentResolver.query(Telephony.Mms.Inbox.CONTENT_URI,
                    arrayOf(Telephony.Mms._ID, Telephony.Mms.DATE),
                    "${Telephony.Mms.THREAD_ID} = ?", arrayOf(threadId.toString()),
                    "${Telephony.Mms.DATE} DESC LIMIT 1")?.use {
                    if (it.moveToFirst()) { mmsId = it.getLong(0); mmsDate = it.getLong(1) * 1000L }
                }
            } catch (e: Exception) {}
            if (mmsId > 0 && mmsDate > smsDate) {
                contentResolver.update(Uri.parse("content://mms/$mmsId"),
                    ContentValues().apply { put(Telephony.Mms.READ, 0) }, null, null) > 0
            } else if (smsId > 0) {
                contentResolver.update(Uri.parse("content://sms/$smsId"),
                    ContentValues().apply { put(Telephony.Sms.READ, 0) }, null, null) > 0
            } else false
        } catch (e: Exception) {
            android.util.Log.w(SmsStore.TAG, "markUnread failed: ${e.javaClass.simpleName}")
            false
        }
    }

    /** Plays (or stops, when already playing) an MMS audio part. */
    private fun toggleAudioPart(partId: Long): Boolean {
        val playing = audioPlayer
        if (playing != null) {
            val same = audioPartId == partId
            stopAudio()
            if (same) return false
        }
        if (partId <= 0) return false
        return try {
            val mp = android.media.MediaPlayer()
            mp.setAudioAttributes(android.media.AudioAttributes.Builder()
                .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH).build())
            mp.setDataSource(this, Uri.parse("content://mms/part/$partId"))
            mp.setOnCompletionListener {
                val id = audioPartId
                stopAudio()
                try { smsChannelRef?.invokeMethod("audioDone", mapOf("partId" to id)) } catch (e: Exception) {}
            }
            mp.prepare()
            mp.start()
            audioPlayer = mp
            audioPartId = partId
            true
        } catch (e: Exception) {
            stopAudio()
            false
        }
    }

    private fun stopAudio() {
        try { audioPlayer?.stop() } catch (e: Exception) {}
        try { audioPlayer?.release() } catch (e: Exception) {}
        audioPlayer = null
        audioPartId = -1L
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
            try {
                contentResolver.query(
                    Telephony.Mms.Inbox.CONTENT_URI, arrayOf(Telephony.Mms.THREAD_ID),
                    "${Telephony.Mms.READ} = 0", null, null
                )?.use { c ->
                    while (c.moveToNext()) {
                        val t = c.getLong(0)
                        unreadByThread[t] = (unreadByThread[t] ?: 0) + 1
                    }
                }
            } catch (e: Exception) {}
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
                "${Telephony.Sms.TYPE} != ${Telephony.Sms.MESSAGE_TYPE_DRAFT}", null,
                "${Telephony.Sms.DATE} DESC"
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
            val noDraft = " AND ${Telephony.Sms.TYPE} != ${Telephony.Sms.MESSAGE_TYPE_DRAFT}"
            val (sel, args) = if (threadId > 0) {
                "${Telephony.Sms.THREAD_ID} = ?$noDraft" to arrayOf(threadId.toString())
            } else if (!address.isNullOrBlank()) {
                "${Telephony.Sms.ADDRESS} = ?$noDraft" to arrayOf(address)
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
                        sI >= 0 && c.getInt(sI) == Telephony.Sms.STATUS_FAILED -> "failed"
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
            try {
                contentResolver.update(
                    Telephony.Mms.CONTENT_URI,
                    ContentValues().apply { put(Telephony.Mms.READ, 1); put(Telephony.Mms.SEEN, 1) },
                    "${Telephony.Mms.THREAD_ID} = ? AND ${Telephony.Mms.READ} = 0",
                    arrayOf(threadId.toString())
                )
            } catch (e: Exception) {}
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

    /** Deletes one SMS row (provider id, or negative fallback id). */
    private fun deleteSmsId(id: Long): Boolean {
        if (id == 0L) return false
        if (id < 0) return SmsStore.deleteById(this, id)
        return try {
            contentResolver.delete(Uri.parse("content://sms/$id"), null, null) > 0
        } catch (e: Exception) {
            android.util.Log.w(SmsStore.TAG, "deleteSmsId failed: ${e.javaClass.simpleName}")
            false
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
    // Only a password hash is stored, under "pin_hash_<scope>"/
    // "pin_salt_<scope>" in the settings preferences. The plain PIN is
    // never stored or logged. Scope is "app" or a thread id (chosen by
    // Dart). The generic settings getAll/set deliberately hide/refuse
    // these keys (see configureFlutterEngine) so the hash does not leak
    // into Dart settings state or get overwritten by accident.
    //
    // Hash format: PBKDF2WithHmacSHA256 (PIN_PBKDF2_ITERATIONS rounds,
    // 16-byte random salt) since the migration; the hash is stored with a
    // "pbkdf2$" prefix. Legacy hashes (plain salted SHA-256, no prefix)
    // are still verified and transparently rehashed to PBKDF2 on the
    // first successful login (see verifyPin) so existing users are not
    // locked out. Comparisons are constant-time via MessageDigest.isEqual.

    private val PIN_PBKDF2_ITERATIONS = 310_000
    private val PIN_HASH_PREFIX = "pbkdf2$"

    private fun hashPinPbkdf2(salt: ByteArray, pin: String): ByteArray {
        val spec = PBEKeySpec(pin.toCharArray(), salt, PIN_PBKDF2_ITERATIONS, 256)
        return try {
            SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
                .generateSecret(spec).encoded
        } finally {
            spec.clearPassword()
        }
    }

    /** Legacy single-pass salted SHA-256 (pre-migration format). */
    private fun hashPinLegacy(salt: ByteArray, pin: String): ByteArray {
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
                    PIN_HASH_PREFIX + Base64.encodeToString(
                        hashPinPbkdf2(salt, pin), Base64.NO_WRAP)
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
            // MessageDigest.isEqual compares in constant time for
            // equal-length inputs, so this does not leak how much matched.
            var rehash: Pair<String, String>? = null
            val ok = if (hashB64.startsWith(PIN_HASH_PREFIX)) {
                val expected = Base64.decode(
                    hashB64.substring(PIN_HASH_PREFIX.length), Base64.NO_WRAP)
                MessageDigest.isEqual(expected, hashPinPbkdf2(salt, pin))
            } else {
                // Legacy plain salted SHA-256 (no prefix). Verify against
                // the old format, then transparently migrate to PBKDF2 on
                // the first successful login (new salt included) so old
                // users are not locked out.
                val expected = Base64.decode(hashB64, Base64.NO_WRAP)
                val legacyOk = MessageDigest.isEqual(expected, hashPinLegacy(salt, pin))
                if (legacyOk) {
                    val newSalt = ByteArray(16)
                    SecureRandom().nextBytes(newSalt)
                    rehash = Pair(
                        Base64.encodeToString(newSalt, Base64.NO_WRAP),
                        PIN_HASH_PREFIX + Base64.encodeToString(
                            hashPinPbkdf2(newSalt, pin), Base64.NO_WRAP)
                    )
                }
                legacyOk
            }
            if (ok && rehash != null) {
                prefs.edit()
                    .putString("pin_salt_$scope", rehash.first)
                    .putString("pin_hash_$scope", rehash.second)
                    .apply()
            }
            ok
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
     * [deliveryReport] is true a delivery PendingIntent is attached per
     * part (SmsSender / DeliveryReceiver write the provider STATUS).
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
            // Outbox row + per-part sent/delivery PendingIntents; the
            // receivers move it to Sent/Failed and write the delivery STATUS.
            SmsSender.send(applicationContext, smsManager, address, text,
                subscriptionId, deliveryReport)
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
                    "pickWallpaper" -> pickWallpaper(call.argument<String>("slot"), result)
                    "playSendSound" -> result.success(
                        SendSound.play(this, call.argument<String>("name"))
                    )
                    "warmSendSound" -> {
                        try { SendSound.warmUp(this) } catch (e: Exception) {}
                        result.success(true)
                    }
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
                    "downloadMms" -> runAsync(result) {
                        MmsDownloader.start(applicationContext,
                            (call.argument<Number>("id") ?: -1).toLong(), auto = false)
                    }
                    "markUnread" -> runAsync(result) {
                        markUnread((call.argument<Number>("threadId") ?: -1).toLong())
                    }
                    "saveDraft" -> runAsync(result) {
                        saveProviderDraft((call.argument<Number>("threadId") ?: -1).toLong(),
                            call.argument<String>("address"), call.argument<String>("text"))
                    }
                    "toggleAudio" -> result.success(
                        toggleAudioPart((call.argument<Number>("partId") ?: -1).toLong()))
                    "stopAudio" -> { stopAudio(); result.success(true) }
                    "appInfo" -> {
                        val (name, code) = appVersion()
                        result.success(mapOf("versionName" to name, "versionCode" to code))
                    }
                    "exportBackup" -> startBackupPicker(true, result)
                    "importBackup" -> startBackupPicker(false, result)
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
                    "deleteSmsId" -> runAsync(result) {
                        deleteSmsId((call.argument<Number>("id") ?: 0).toLong())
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
        private const val REQUEST_CODE_BACKUP_EXPORT = 2607
        private const val REQUEST_CODE_BACKUP_IMPORT = 2608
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
