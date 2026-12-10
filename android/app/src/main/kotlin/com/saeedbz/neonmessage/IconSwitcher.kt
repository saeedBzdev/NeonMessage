package com.saeedbz.neonmessage

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager

/**
 * Selectable launcher icon (Settings > Display > App icon).
 *
 * The manifest declares one <activity-alias> per variant, all targeting
 * MainActivity with a MAIN/LAUNCHER filter; only ".LauncherBlue" is
 * enabled by default. Switching enables the chosen alias first and then
 * disables the others (so there is never a moment with no launcher entry),
 * all with DONT_KILL_APP. The launcher may take a few seconds to redraw.
 * MainActivity itself and the default-SMS components are never touched.
 */
internal object IconSwitcher {
    val VARIANTS = listOf("blue", "purple", "dark", "green")

    private fun alias(context: Context, variant: String) =
        ComponentName(
            context.packageName,
            "com.saeedbz.neonmessage.Launcher" + variant.replaceFirstChar { it.uppercase() }
        )

    /** Variant whose alias is currently enabled (manifest default = blue). */
    fun current(context: Context): String {
        val pm = context.packageManager
        for (v in VARIANTS) {
            val state = try {
                pm.getComponentEnabledSetting(alias(context, v))
            } catch (e: Exception) {
                continue
            }
            val enabled = when (state) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> v == "blue"
                else -> false
            }
            if (enabled) return v
        }
        return "blue"
    }

    fun set(context: Context, variant: String?): Boolean {
        if (variant == null || variant !in VARIANTS) return false
        val pm = context.packageManager
        return try {
            pm.setComponentEnabledSetting(
                alias(context, variant),
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP
            )
            for (v in VARIANTS) {
                if (v == variant) continue
                pm.setComponentEnabledSetting(
                    alias(context, v),
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP
                )
            }
            context.getSharedPreferences("neon_message_settings", Context.MODE_PRIVATE)
                .edit().putString("appIcon", variant).apply()
            true
        } catch (e: Exception) {
            false
        }
    }
}
