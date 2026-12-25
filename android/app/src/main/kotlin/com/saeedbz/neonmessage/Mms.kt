package com.saeedbz.neonmessage

import android.app.Activity
import android.app.PendingIntent
import android.app.role.RoleManager
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import androidx.core.content.FileProvider
import java.io.ByteArrayOutputStream
import java.io.File

/** Default-SMS-role check shared by the activity, receivers and services. */
internal object SmsRole {
    fun isDefault(context: Context): Boolean {
        val pkg = context.packageName
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val rm = context.getSystemService(RoleManager::class.java)
                if (rm != null && rm.isRoleAvailable(RoleManager.ROLE_SMS) &&
                    rm.isRoleHeld(RoleManager.ROLE_SMS)
                ) return true
            }
        } catch (e: Exception) {}
        return try {
            Telephony.Sms.getDefaultSmsPackage(context) == pkg
        } catch (e: Exception) {
            false
        }
    }

    fun smsManager(context: Context, subscriptionId: Int): SmsManager? {
        val base: SmsManager? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                context.getSystemService(SmsManager::class.java)
            } else {
                @Suppress("DEPRECATION")
                SmsManager.getDefault()
            }
        if (subscriptionId == -1 ||
            subscriptionId == SubscriptionManager.INVALID_SUBSCRIPTION_ID
        ) return base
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

    val fileAuthority: (Context) -> String = { "${it.packageName}.files" }
}

/**
 * Minimal M-Send.req PDU encoder (OMA MMS Encapsulation 1.2 / WAP-230 WSP
 * encoding). Only what an outgoing MMS needs: send-req headers and one
 * multipart/related body (SMIL + text + optional single attachment).
 */
internal class MmsPduWriter {
    private val out = ByteArrayOutputStream()

    fun octet(b: Int) = out.write(b and 0xFF)
    fun bytes(b: ByteArray) = out.write(b, 0, b.size)
    fun toByteArray(): ByteArray = out.toByteArray()
    val size: Int get() = out.size()

    fun uintvar(value: Long) {
        var v = value
        val tmp = ArrayList<Int>()
        tmp.add((v and 0x7F).toInt())
        v = v shr 7
        while (v > 0) {
            tmp.add(((v and 0x7F) or 0x80).toInt())
            v = v shr 7
        }
        for (i in tmp.indices.reversed()) octet(tmp[i])
    }

    fun valueLength(len: Int) {
        if (len < 31) octet(len) else {
            octet(31) // Length-quote
            uintvar(len.toLong())
        }
    }

    fun textString(s: String) {
        val b = s.toByteArray(Charsets.UTF_8)
        if (b.isNotEmpty() && (b[0].toInt() and 0xFF) >= 0x80) octet(0x7F)
        bytes(b)
        octet(0)
    }

    fun quotedString(s: String) {
        octet(0x22)
        bytes(s.toByteArray(Charsets.US_ASCII))
        octet(0)
    }

    /** Encoded-string-value with the UTF-8 charset (MIBenum 106). */
    fun encodedUtf8(s: String) {
        val inner = MmsPduWriter()
        inner.octet(0xEA) // short-integer 106 = utf-8
        inner.textString(s)
        val b = inner.toByteArray()
        valueLength(b.size)
        bytes(b)
    }
}

internal class MmsPart(
    val contentType: String,
    val data: ByteArray,
    val location: String,
    val contentId: String,
    val isText: Boolean = false
)

internal object MmsPdu {
    private fun wellKnownType(ct: String): Int? = when (ct.lowercase()) {
        "text/plain" -> 0x03
        "image/gif" -> 0x1D
        "image/jpeg", "image/jpg" -> 0x1E
        "image/png" -> 0x20
        else -> null
    }

    fun encodeSendReq(
        recipients: List<String>,
        subject: String?,
        transactionId: String,
        parts: List<MmsPart>
    ): ByteArray {
        val w = MmsPduWriter()
        w.octet(0x8C); w.octet(0x80)              // X-Mms-Message-Type: m-send-req
        w.octet(0x98); w.textString(transactionId) // X-Mms-Transaction-ID
        w.octet(0x8D); w.octet(0x92)              // X-Mms-MMS-Version: 1.2
        w.octet(0x89); w.octet(0x01); w.octet(0x81) // From: insert-address-token
        for (r in recipients) {                   // To: <number>/TYPE=PLMN
            w.octet(0x97)
            w.textString("${r.filter { it.isDigit() || it == '+' }}/TYPE=PLMN")
        }
        if (!subject.isNullOrEmpty()) {           // Subject (utf-8)
            w.octet(0x96); w.encodedUtf8(subject)
        }
        w.octet(0x8A); w.octet(0x80)              // X-Mms-Message-Class: personal
        w.octet(0x8F); w.octet(0x81)              // X-Mms-Priority: normal
        w.octet(0x86); w.octet(0x81)              // X-Mms-Delivery-Report: no
        w.octet(0x90); w.octet(0x81)              // X-Mms-Read-Report: no

        // Content-Type: application/vnd.wap.multipart.related;
        //   start=<smil>; type=application/smil   (must be the last header)
        val ct = MmsPduWriter()
        ct.octet(0xB3)
        ct.octet(0x8A); ct.textString("<smil>")
        ct.octet(0x89); ct.textString("application/smil")
        val ctb = ct.toByteArray()
        w.octet(0x84); w.valueLength(ctb.size); w.bytes(ctb)

        // Multipart body
        w.uintvar(parts.size.toLong())
        for (p in parts) {
            val h = MmsPduWriter()
            // Part Content-Type (general form, with charset for text)
            val pct = MmsPduWriter()
            val wk = wellKnownType(p.contentType)
            if (wk != null) pct.octet(0x80 or wk) else pct.textString(p.contentType)
            if (p.isText) { pct.octet(0x81); pct.octet(0xEA) }
            pct.octet(0x85); pct.textString(p.location) // name
            val pctb = pct.toByteArray()
            h.valueLength(pctb.size); h.bytes(pctb)
            h.octet(0x8E); h.textString(p.location)    // Content-Location
            h.octet(0xC0); h.quotedString(p.contentId) // Content-ID
            val hb = h.toByteArray()
            w.uintvar(hb.size.toLong())
            w.uintvar(p.data.size.toLong())
            w.bytes(hb)
            w.bytes(p.data)
        }
        return w.toByteArray()
    }

    fun smil(attachLocation: String?, attachKind: String?, textLocation: String?): String {
        val sb = StringBuilder()
        sb.append("<smil><head><layout><root-layout/>")
        sb.append("<region id=\"Image\" top=\"0\" left=\"0\" height=\"80%\" width=\"100%\" fit=\"meet\"/>")
        sb.append("<region id=\"Text\" top=\"80%\" left=\"0\" height=\"20%\" width=\"100%\" fit=\"scroll\"/>")
        sb.append("</layout></head><body><par dur=\"5000ms\">")
        if (attachLocation != null) {
            when (attachKind) {
                "image" -> sb.append("<img src=\"$attachLocation\" region=\"Image\"/>")
                "audio" -> sb.append("<audio src=\"$attachLocation\"/>")
                else -> sb.append("<ref src=\"$attachLocation\"/>")
            }
        }
        if (textLocation != null) sb.append("<text src=\"$textLocation\" region=\"Text\"/>")
        sb.append("</par></body></smil>")
        return sb.toString()
    }
}

/**
 * Real MMS sending: attachment prepared (images re-encoded to fit the
 * carrier size limit), M-Send.req PDU written to cacheDir/mms, exposed
 * through FileProvider and handed to SmsManager.sendMultimediaMessage.
 * As default SMS app the message is written to the MMS outbox first and
 * moved to Sent / Failed when the system reports the real result.
 */
internal object MmsSender {
    const val ACTION_MMS_SENT = "com.saeedbz.neonmessage.MMS_SENT"

    /** Monotonic request-code source so concurrent MMS sends never share a
     *  PendingIntent (a millisecond timestamp collapsed two sends). */
    private val sendReqCounter = java.util.concurrent.atomic.AtomicLong(0L)
    fun sendRequestCode(): Int = (sendReqCounter.incrementAndGet() % Int.MAX_VALUE).toInt()

    @Volatile var listener: ((token: String, ok: Boolean) -> Unit)? = null

    class Result(val ok: Boolean, val error: String? = null)

    fun maxMessageSize(context: Context, subscriptionId: Int): Int {
        try {
            @Suppress("DEPRECATION")
            val b = SmsRole.smsManager(context, subscriptionId)?.carrierConfigValues
            val v = b?.getInt(SmsManager.MMS_CONFIG_MAX_MESSAGE_SIZE, 0) ?: 0
            if (v > 0) return v
        } catch (e: Exception) {}
        return 300 * 1024
    }

    private fun kindOf(mime: String): String = when {
        mime.startsWith("image/") -> "image"
        mime.startsWith("audio/") -> "audio"
        mime.startsWith("video/") -> "video"
        else -> "file"
    }

    private fun rotationOf(path: String): Int = try {
        when (ExifInterface(path).getAttributeInt(
            ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90
            ExifInterface.ORIENTATION_ROTATE_180 -> 180
            ExifInterface.ORIENTATION_ROTATE_270 -> 270
            else -> 0
        }
    } catch (e: Exception) { 0 }

    /** JPEG re-encode until it fits [budget] bytes; null when impossible. */
    private fun shrinkImage(path: String, budget: Int): ByteArray? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var maxDim = 1600
        while (maxDim >= 240) {
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= maxDim ||
                bounds.outHeight / (sample * 2) >= maxDim) sample *= 2
            val decoded = BitmapFactory.decodeFile(path,
                BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
            val scale = maxDim.toFloat() / maxOf(decoded.width, decoded.height)
            val m = Matrix()
            if (scale < 1f) m.postScale(scale, scale)
            val rot = rotationOf(path)
            if (rot != 0) m.postRotate(rot.toFloat())
            val bmp = if (scale < 1f || rot != 0)
                Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, m, true)
            else decoded
            var q = 85
            while (q >= 35) {
                val bos = ByteArrayOutputStream()
                bmp.compress(Bitmap.CompressFormat.JPEG, q, bos)
                if (bos.size() <= budget) {
                    if (bmp !== decoded) bmp.recycle()
                    decoded.recycle()
                    return bos.toByteArray()
                }
                q -= 12
            }
            if (bmp !== decoded) bmp.recycle()
            decoded.recycle()
            maxDim = (maxDim * 0.7).toInt()
        }
        return null
    }

    private fun safeName(name: String, fallback: String): String {
        val n = File(name).name.replace(Regex("[^A-Za-z0-9._-]"), "_")
        return if (n.isBlank() || n.all { it == '_' || it == '.' }) fallback else n.take(40)
    }

    fun send(
        context: Context,
        address: String,
        text: String?,
        subject: String?,
        attachmentPath: String?,
        attachmentMime: String?,
        attachmentName: String?,
        subscriptionId: Int,
        token: String
    ): Result {
        val recipients = address.split(',', ';').map { it.trim() }.filter { it.isNotEmpty() }
        if (recipients.isEmpty()) return Result(false, "no_recipient")
        if (text.isNullOrEmpty() && attachmentPath.isNullOrEmpty() && subject.isNullOrEmpty())
            return Result(false, "empty")
        val manager = SmsRole.smsManager(context, subscriptionId) ?: return Result(false, "no_sms_manager")
        val limit = maxMessageSize(context, subscriptionId)
        val textBytes = (text ?: "").toByteArray(Charsets.UTF_8)

        // ---- Attachment ----
        var attachData: ByteArray? = null
        var attachCt: String? = null
        var attachLoc: String? = null
        var attachKind: String? = null
        if (!attachmentPath.isNullOrEmpty()) {
            val f = File(attachmentPath)
            if (!f.exists()) return Result(false, "attachment_missing")
            val mime = (attachmentMime ?: "application/octet-stream").lowercase()
            attachKind = kindOf(mime)
            val budget = limit - textBytes.size - 6 * 1024
            if (attachKind == "image" && (f.length() > budget || mime == "image/heic" ||
                    mime == "image/heif" || mime == "image/webp")) {
                attachData = shrinkImage(f.absolutePath, budget) ?: return Result(false, "too_large")
                attachCt = "image/jpeg"
                attachLoc = "image_0.jpg"
            } else {
                if (f.length() > budget) return Result(false, "too_large")
                attachData = f.readBytes()
                attachCt = mime
                val ext = f.extension.ifBlank { "bin" }
                attachLoc = safeName(attachmentName ?: f.name, "${attachKind}_0.$ext")
            }
        }

        val textLoc = if (textBytes.isNotEmpty()) "text_0.txt" else null
        val smil = MmsPdu.smil(attachLoc, attachKind, textLoc)
        val parts = ArrayList<MmsPart>()
        parts.add(MmsPart("application/smil", smil.toByteArray(Charsets.UTF_8), "smil.xml", "<smil>"))
        if (attachData != null) {
            parts.add(MmsPart(attachCt!!, attachData, attachLoc!!, "<${attachLoc.substringBefore('.')}>"))
        }
        if (textLoc != null) parts.add(MmsPart("text/plain", textBytes, textLoc, "<text_0>", isText = true))

        val tid = "T" + java.lang.Long.toHexString(System.currentTimeMillis()) +
            Integer.toHexString((Math.random() * 0xFFFF).toInt())
        val pdu = MmsPdu.encodeSendReq(recipients, subject, tid, parts)
        if (pdu.size > limit) return Result(false, "too_large")

        val dir = File(context.cacheDir, "mms").apply { mkdirs() }
        val pduFile = File(dir, "send_$tid.pdu")
        try { pduFile.writeBytes(pdu) } catch (e: Exception) { return Result(false, "io") }
        val contentUri = try {
            FileProvider.getUriForFile(context, SmsRole.fileAuthority(context), pduFile)
        } catch (e: Exception) { pduFile.delete(); return Result(false, "provider") }
        for (pkg in listOf("com.android.phone", "com.android.mms.service")) {
            try {
                context.grantUriPermission(pkg, contentUri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (e: Exception) {}
        }

        // Persist to the MMS outbox. No default-app gate (unreliable on
        // HyperOS): the provider decides. If the row could not be written
        // for a real error (exception / null uri) a local placeholder keeps
        // the sent message in the chat. A write AppOps rejected (fake ".../0"
        // uri) means we are really not the default app, and then the system
        // MMS service records the message itself — no placeholder.
        val persisted = persistOutbox(
            context, recipients, text, subject, attachData, attachCt, attachLoc,
            smil, tid, subscriptionId)
        val stored: Uri? = persisted.uri
        val placeholderId: Long = if (stored == null && !persisted.rejected) {
            try {
                SmsStore.recordSentMmsPlaceholder(context, address,
                    listOfNotNull(subject?.takeIf { it.isNotBlank() }, text?.takeIf { it.isNotBlank() })
                        .joinToString("\n").ifEmpty { "MMS message" }, subscriptionId)
            } catch (e: Exception) { 0L }
        } else 0L

        val intent = Intent(context, MmsSentReceiver::class.java).apply {
            action = ACTION_MMS_SENT
            putExtra("pdu_path", pduFile.absolutePath)
            putExtra("token", token)
            if (stored != null) putExtra("mms_uri", stored.toString())
            if (placeholderId != 0L) putExtra("pending_id", placeholderId)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
        val pi = PendingIntent.getBroadcast(context,
            // Unique per in-flight send: a monotonically increasing counter
            // (a timestamp collapses when two MMS sends start in the same
            // millisecond and would silently replace each other's PendingIntent).
            sendRequestCode(), intent, flags)
        return try {
            manager.sendMultimediaMessage(context, contentUri, null, null, pi)
            Result(true)
        } catch (e: Exception) {
            pduFile.delete()
            stored?.let { markBox(context, it, Telephony.Mms.MESSAGE_BOX_FAILED) }
            if (placeholderId != 0L) SmsStore.setType(context, placeholderId, SmsStore.TYPE_FAILED)
            Result(false, "send_exception")
        }
    }

    private fun persistOutbox(
        context: Context, recipients: List<String>, text: String?, subject: String?,
        attachData: ByteArray?, attachCt: String?, attachLoc: String?,
        smil: String, tid: String, subscriptionId: Int
    ): Persisted {
        return try {
            val cr = context.contentResolver
            val threadId = Telephony.Threads.getOrCreateThreadId(context, recipients.toSet())
            val now = System.currentTimeMillis()
            val v = ContentValues().apply {
                put(Telephony.Mms.THREAD_ID, threadId)
                put(Telephony.Mms.DATE, now / 1000)
                put(Telephony.Mms.MESSAGE_BOX, Telephony.Mms.MESSAGE_BOX_OUTBOX)
                put(Telephony.Mms.READ, 1)
                put(Telephony.Mms.SEEN, 1)
                put(Telephony.Mms.MESSAGE_TYPE, 128)
                put(Telephony.Mms.MMS_VERSION, 0x12)
                put(Telephony.Mms.CONTENT_TYPE, "application/vnd.wap.multipart.related")
                put(Telephony.Mms.TRANSACTION_ID, tid)
                put(Telephony.Mms.MESSAGE_CLASS, "personal")
                put(Telephony.Mms.PRIORITY, 129)
                put(Telephony.Mms.DELIVERY_REPORT, 129)
                put(Telephony.Mms.READ_REPORT, 129)
                put(Telephony.Mms.TEXT_ONLY, if (attachData == null) 1 else 0)
                if (!subject.isNullOrEmpty()) {
                    put(Telephony.Mms.SUBJECT, subject)
                    put(Telephony.Mms.SUBJECT_CHARSET, 106)
                }
            }
            if (subscriptionId != -1) v.put(Telephony.Mms.SUBSCRIPTION_ID, subscriptionId)
            val inserted: Uri? = try {
                cr.insert(Telephony.Mms.Outbox.CONTENT_URI, v)
            } catch (e: Exception) {
                v.remove(Telephony.Mms.SUBSCRIPTION_ID)
                cr.insert(Telephony.Mms.Outbox.CONTENT_URI, v)
            }
            val uri = inserted ?: run {
                android.util.Log.w(SmsStore.TAG, "MMS outbox insert failed: null_uri")
                return Persisted(null, false)
            }
            val id = uri.lastPathSegment
            if ((id?.toLongOrNull() ?: -1L) <= 0L) {
                android.util.Log.w(SmsStore.TAG, "MMS outbox insert failed: rejected_uri")
                return Persisted(null, true)
            }
            val partUri = Uri.parse("content://mms/$id/part")
            cr.insert(partUri, ContentValues().apply {
                put(Telephony.Mms.Part.SEQ, -1)
                put(Telephony.Mms.Part.CONTENT_TYPE, "application/smil")
                put(Telephony.Mms.Part.CONTENT_ID, "<smil>")
                put(Telephony.Mms.Part.CONTENT_LOCATION, "smil.xml")
                put(Telephony.Mms.Part.TEXT, smil)
            })
            if (attachData != null) {
                val p = cr.insert(partUri, ContentValues().apply {
                    put(Telephony.Mms.Part.SEQ, 0)
                    put(Telephony.Mms.Part.CONTENT_TYPE, attachCt)
                    put(Telephony.Mms.Part.NAME, attachLoc)
                    put(Telephony.Mms.Part.CONTENT_LOCATION, attachLoc)
                    put(Telephony.Mms.Part.CONTENT_ID, "<${attachLoc?.substringBefore('.')}>")
                })
                if (p != null) cr.openOutputStream(p)?.use { it.write(attachData) }
            }
            if (!text.isNullOrEmpty()) {
                cr.insert(partUri, ContentValues().apply {
                    put(Telephony.Mms.Part.SEQ, 0)
                    put(Telephony.Mms.Part.CONTENT_TYPE, "text/plain")
                    put(Telephony.Mms.Part.CHARSET, 106)
                    put(Telephony.Mms.Part.CONTENT_LOCATION, "text_0.txt")
                    put(Telephony.Mms.Part.CONTENT_ID, "<text_0>")
                    put(Telephony.Mms.Part.TEXT, text)
                })
            }
            val addrUri = Uri.parse("content://mms/$id/addr")
            cr.insert(addrUri, ContentValues().apply {
                put(Telephony.Mms.Addr.ADDRESS, "insert-address-token")
                put(Telephony.Mms.Addr.TYPE, 137)
                put(Telephony.Mms.Addr.CHARSET, 106)
            })
            for (r in recipients) {
                cr.insert(addrUri, ContentValues().apply {
                    put(Telephony.Mms.Addr.ADDRESS, r)
                    put(Telephony.Mms.Addr.TYPE, 151)
                    put(Telephony.Mms.Addr.CHARSET, 106)
                })
            }
            Persisted(uri, false)
        } catch (e: Exception) {
            android.util.Log.w(SmsStore.TAG, "MMS outbox insert failed: ${e.javaClass.simpleName}")
            Persisted(null, false)
        }
    }

    private class Persisted(val uri: Uri?, val rejected: Boolean)

    fun markBox(context: Context, uri: Uri, box: Int) {
        try {
            context.contentResolver.update(uri, ContentValues().apply {
                put(Telephony.Mms.MESSAGE_BOX, box)
                if (box == Telephony.Mms.MESSAGE_BOX_SENT) {
                    put(Telephony.Mms.DATE_SENT, System.currentTimeMillis() / 1000)
                }
            }, null, null)
        } catch (e: Exception) {
            try {
                context.contentResolver.update(uri, ContentValues().apply {
                    put(Telephony.Mms.MESSAGE_BOX, box)
                }, null, null)
            } catch (e2: Exception) {}
        }
    }
}

/** Result of SmsManager.sendMultimediaMessage (our own PendingIntent). */
class MmsSentReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != MmsSender.ACTION_MMS_SENT) return
        val ok = resultCode == Activity.RESULT_OK
        intent.getStringExtra("pdu_path")?.let { try { File(it).delete() } catch (e: Exception) {} }
        intent.getStringExtra("mms_uri")?.let {
            MmsSender.markBox(context, Uri.parse(it),
                if (ok) Telephony.Mms.MESSAGE_BOX_SENT else Telephony.Mms.MESSAGE_BOX_FAILED)
        }
        val pendingId = intent.getLongExtra("pending_id", 0L)
        if (pendingId != 0L && !ok) SmsStore.setType(context, pendingId, SmsStore.TYPE_FAILED)
        val token = intent.getStringExtra("token") ?: return
        Handler(Looper.getMainLooper()).post {
            try { MmsSender.listener?.invoke(token, ok) } catch (e: Exception) {}
        }
    }
}
