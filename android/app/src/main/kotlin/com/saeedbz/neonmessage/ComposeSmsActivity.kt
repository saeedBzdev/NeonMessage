package com.saeedbz.neonmessage

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/**
 * Entry point for ACTION_SENDTO with sms:/smsto:/mms:/mmsto: links — e.g.
 * tapping a phone number's "message" action in Contacts, or an sms: link
 * in a browser. Android requires the default SMS app to handle this.
 *
 * This activity has no UI of its own (Theme.NoDisplay in the manifest): it
 * forwards to MainActivity, passing the recipient and any pre-filled body
 * as extras for the Dart side to pick up:
 *   "compose_address" (String?) — recipient(s) from the sms: URI
 *   "compose_body"    (String?) — sms_body extra / EXTRA_TEXT, if present
 *
 * TODO(Dart): read these extras (e.g. via a small MethodChannel call or
 * initial-route arguments) and open the compose screen pre-filled. Until
 * then the app simply opens on its home screen.
 */
class ComposeSmsActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val address = intent?.data?.let { parseAddress(it) }
        val body = intent?.getStringExtra("sms_body")
            ?: intent?.getStringExtra(Intent.EXTRA_TEXT)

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
        return address.ifEmpty { null }
    }

    companion object {
        const val EXTRA_COMPOSE_ADDRESS = "compose_address"
        const val EXTRA_COMPOSE_BODY = "compose_body"
    }
}
