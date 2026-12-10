package com.saeedbz.neonmessage

import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import android.os.Build
import android.util.Log

/**
 * Short "message sent" sounds (res/raw/send_*.wav, synthesized by
 * tools/make_send_sounds.py — original, no samples). Played through a
 * SoundPool with sonification audio attributes, and skipped entirely when
 * the phone is on silent / vibrate or Do Not Disturb filters sounds.
 */
internal object SendSound {

    val NAMES = listOf("swoosh", "pop", "bubble", "chime", "glass")

    private var pool: SoundPool? = null
    private val ids = HashMap<String, Int>()
    private val loaded = HashSet<Int>()
    private var playOnLoad: Int = 0

    private fun res(name: String): Int = when (name) {
        "swoosh" -> R.raw.send_swoosh
        "pop" -> R.raw.send_pop
        "bubble" -> R.raw.send_bubble
        "chime" -> R.raw.send_chime
        "glass" -> R.raw.send_glass
        else -> 0
    }

    @Synchronized
    fun warmUp(context: Context) {
        if (pool != null) return
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val p = SoundPool.Builder().setMaxStreams(2).setAudioAttributes(attrs).build()
        p.setOnLoadCompleteListener { sp, sampleId, status ->
            synchronized(this) {
                if (status == 0) loaded.add(sampleId)
                if (status == 0 && sampleId == playOnLoad) {
                    playOnLoad = 0
                    sp.play(sampleId, 1f, 1f, 1, 0, 1f)
                }
            }
        }
        pool = p
        for (n in NAMES) {
            try { ids[n] = p.load(context.applicationContext, res(n), 1) } catch (e: Exception) {
                Log.w(SmsStore.TAG, "sound load failed: ${e.javaClass.simpleName}")
            }
        }
    }

    /** True when the device currently allows a UI sound. */
    fun allowed(context: Context): Boolean {
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        if (am != null && am.ringerMode != AudioManager.RINGER_MODE_NORMAL) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val nm = context.getSystemService(NotificationManager::class.java)
            val f = try { nm?.currentInterruptionFilter } catch (e: Exception) { null }
            if (f != null && f != NotificationManager.INTERRUPTION_FILTER_ALL &&
                f != NotificationManager.INTERRUPTION_FILTER_UNKNOWN) return false
        }
        return true
    }

    /** Plays [name] ("off" = nothing). Returns false when muted / unknown. */
    @Synchronized
    fun play(context: Context, name: String?): Boolean {
        if (name == null || name !in NAMES) return false
        if (!allowed(context)) return false
        warmUp(context)
        val p = pool ?: return false
        val id = ids[name] ?: return false
        if (id in loaded) p.play(id, 1f, 1f, 1, 0, 1f) else playOnLoad = id
        return true
    }
}
