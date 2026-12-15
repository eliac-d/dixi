package com.tuapp.asistente.actions

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.provider.ContactsContract
import android.telecom.TelecomManager
import androidx.core.content.ContextCompat
import java.text.Normalizer

object CommsActions {
    private fun normalize(s: String): String {
        val n = Normalizer.normalize(s.lowercase(), Normalizer.Form.NFD)
        return n.replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "").trim()
    }

    private fun resolvePhoneNumber(context: Context, target: String): String? {
        val clean = target.trim()
        if (clean.isEmpty()) return null
        val digits = clean.replace(Regex("[^0-9+]"), "")
        if (digits.length >= 5) return digits

        return runCatching {
            val uri = ContactsContract.CommonDataKinds.Phone.CONTENT_URI
            val projection = arrayOf(
                ContactsContract.CommonDataKinds.Phone.NUMBER,
                ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME
            )
            val normTarget = normalize(clean)
            context.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                while (cursor.moveToNext()) {
                    val number = cursor.getString(0) ?: continue
                    val name = cursor.getString(1) ?: continue
                    val normName = normalize(name)
                    if (normName.contains(normTarget) || normTarget.contains(normName)) {
                        val d = number.replace(Regex("[^0-9+]"), "")
                        if (d.length >= 5) return d
                    }
                }
            }
            null
        }.getOrNull()
    }

    fun callPhoneDirect(context: Context, target: String): Boolean {
        val number = resolvePhoneNumber(context, target) ?: return false
        val hasCall = ContextCompat.checkSelfPermission(
            context, Manifest.permission.CALL_PHONE
        ) == PackageManager.PERMISSION_GRANTED

        return runCatching {
            val action = if (hasCall) Intent.ACTION_CALL else Intent.ACTION_DIAL
            val intent = Intent(action, Uri.parse("tel:$number")).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        }.getOrElse {
            runCatching {
                val tm = context.getSystemService(Context.TELECOM_SERVICE) as TelecomManager
                tm.placeCall(Uri.parse("tel:$number"), Bundle())
                true
            }.getOrDefault(false)
        }
    }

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
                context.startActivity(
                    Intent(Intent.ACTION_VIEW, Uri.parse(url))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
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
        val appLaunched = runCatching {
            val uri = if (clean.isEmpty()) Uri.parse("geo:0,0") else Uri.parse("geo:0,0?q=${Uri.encode(clean)}")
            val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                setPackage("com.google.android.apps.maps")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        }.getOrDefault(false)
        if (appLaunched) return true

        val url = if (clean.isEmpty()) "https://www.google.com/maps" else
            "https://www.google.com/maps/search/?api=1&query=${Uri.encode(clean)}"
        return runCatching {
            context.startActivity(
                Intent(Intent.ACTION_VIEW, Uri.parse(url))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            true
        }.getOrDefault(false)
    }

    fun openUrl(context: Context, url: String): Boolean {
        val clean = url.trim()
        if (clean.isEmpty()) return false
        val finalUrl = if (clean.startsWith("http://") || clean.startsWith("https://")) {
            clean
        } else "https://$clean"
        return runCatching {
            context.startActivity(
                Intent(Intent.ACTION_VIEW, Uri.parse(finalUrl))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            true
        }.getOrDefault(false)
    }
}