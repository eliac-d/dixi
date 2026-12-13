package com.tuapp.asistente.actions

import android.content.Context
import android.content.Intent
import android.provider.Settings
import java.text.Normalizer
import java.util.Locale

object AppActions {
    private fun normalize(text: String): String {
        val decomposed = Normalizer.normalize(text.lowercase(Locale.getDefault()), Normalizer.Form.NFD)
        return decomposed.replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "").trim()
    }

    fun openApp(context: Context, query: String): Boolean {
        val clean = query.trim()
        if (clean.isEmpty()) return false
        return runCatching {
            val pm = context.packageManager
            val mainIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            val apps = pm.queryIntentActivities(mainIntent, 0)
            val q = normalize(clean)
            val match = apps.firstOrNull {
                normalize(it.loadLabel(pm).toString()) == q
            } ?: apps.firstOrNull {
                normalize(it.loadLabel(pm).toString()).contains(q)
            } ?: apps.firstOrNull {
                q.contains(normalize(it.loadLabel(pm).toString()))
            } ?: return@runCatching false

            val launchIntent = pm.getLaunchIntentForPackage(match.activityInfo.packageName)
                ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                ?: return@runCatching false
            context.startActivity(launchIntent)
            true
        }.getOrDefault(false)
    }

    fun openSettings(context: Context, section: String): Boolean {
        val action = when (normalize(section)) {
            "wifi", "wi-fi", "internet", "red" -> Settings.ACTION_WIFI_SETTINGS
            "bluetooth" -> Settings.ACTION_BLUETOOTH_SETTINGS
            "sound", "sonido", "volumen", "audio" -> Settings.ACTION_SOUND_SETTINGS
            "display", "pantalla", "brillo" -> Settings.ACTION_DISPLAY_SETTINGS
            "location", "ubicacion", "gps" -> Settings.ACTION_LOCATION_SOURCE_SETTINGS
            "battery", "bateria", "energia" -> Settings.ACTION_BATTERY_SAVER_SETTINGS
            "apps", "aplicaciones" -> Settings.ACTION_APPLICATION_SETTINGS
            else -> Settings.ACTION_SETTINGS
        }
        return runCatching {
            context.startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        }.getOrDefault(false)
    }
}
