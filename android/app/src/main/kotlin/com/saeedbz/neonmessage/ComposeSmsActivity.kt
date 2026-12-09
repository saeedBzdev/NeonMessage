package com.saeedbz.neonmessage

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/**
 * Entry point for ACTION_SENDTO sms:/smsto:/mms:/mmsto: links (Contacts'
 * "message" action, sms: links in a browser) and ACTION_SEND text/plain
 * shares. Android requires the default SMS app to handle SENDTO.
 *
 * No UI of its own (Theme.NoDisplay): it forwards to MainActivity with
 *   "compose_address" (String?) — recipient(s) from the sms: URI
 *   "compose_body"    (String?) — sms_body / EXTRA_TEXT / ?body=
 * MainActivity hands them to Dart ("takeCompose"), which opens the
 * conversation (or the new-message page) pre-filled.
 */
class ComposeSmsActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val data = intent?.data
        val address = data?.let { parseAddress(it) }
        val body = intent?.getStringExtra("sms_body")
            ?: intent?.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
            ?: data?.let { parseBody(it) }

        val forward = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            if (!address.isNullOrEmpty()) putExtra(EXTRA_COMPOSE_ADDRESS, address)
            if (!body.isNullOrEmpty()) putExtra(EXTRA_COMPOSE_BODY, body)
        }
        startActivity(forward)
        finish()
    }

    private fun parseAddress(data: Uri): String? {
        val raw = data.schemeSpecificPart ?: return null
        // sms:+1234?body=... — strip any query part, decode the rest.
        val address = Uri.decode(raw.substringBefore('?')).trim()
            .split(';').joinToString(", ") { it.trim() }
        return address.ifEmpty { null }
    }

    private fun parseBody(data: Uri): String? {
        val raw = data.schemeSpecificPart ?: return null
        val q = raw.substringAfter('?', "")
        if (q.isEmpty()) return null
        for (pair in q.split('&')) {
            val k = pair.substringBefore('=')
            if (k == "body") return Uri.decode(pair.substringAfter('=', ""))
        }
        return null
    }

    companion object {
        const val EXTRA_COMPOSE_ADDRESS = "compose_address"
        const val EXTRA_COMPOSE_BODY = "compose_body"
    }
}
