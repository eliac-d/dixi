package com.tuapp.asistente.actions

import android.content.Context
import android.content.Intent
import android.net.Uri

object CommsActions {
    fun dialPhone(context: Context, number: String): Boolean {
        val clean = number.replace(Regex("[^0-9+]"), "")
        if (clean.isEmpty()) return false
        return runCatching {
            val intent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:$clean")).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        }.getOrDefault(false)
    }

    fun openWhatsApp(context: Context, phone: String, text: String): Boolean {
        val cleanPhone = phone.replace(Regex("[^0-9]"), "")
        return runCatching {
            if (cleanPhone.isNotEmpty()) {
                val url = "https://wa.me/$cleanPhone?text=${Uri.encode(text)}"
                context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            } else if (text.isNotEmpty()) {
                val intent = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    setPackage("com.whatsapp")
                    putExtra(Intent.EXTRA_TEXT, text)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
            } else {
                return AppActions.openApp(context, "WhatsApp")
            }
            true
        }.getOrDefault(false)
    }

    fun openMaps(context: Context, query: String): Boolean {
        val clean = query.trim()
        if (clean.isEmpty()) return false
        val appLaunched = runCatching {
            val uri = Uri.parse("geo:0,0?q=${Uri.encode(clean)}")
            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                setPackage("com.google.android.apps.maps")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        }.getOrDefault(false)
        if (appLaunched) return true

        return runCatching {
            val url = "https://www.google.com/maps/search/?api=1&query=${Uri.encode(clean)}"
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        }.getOrDefault(false)
    }

    fun openUrl(context: Context, url: String): Boolean {
        val clean = url.trim()
        if (clean.isEmpty()) return false
        val finalUrl = if (clean.startsWith("http://") || clean.startsWith("https://")) {
            clean
        } else {
            "https://$clean"
        }
        return runCatching {
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(finalUrl)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        }.getOrDefault(false)
    }
}
