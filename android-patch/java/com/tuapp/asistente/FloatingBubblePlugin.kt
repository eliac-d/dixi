package com.tuapp.asistente

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin

@CapacitorPlugin(name = "NativeFloatingBubble")
class FloatingBubblePlugin : Plugin() {

    @PluginMethod
    fun show(call: PluginCall) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(context)) {
            val intent = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + context.packageName))
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
            call.reject("Permiso de superposición requerido")
            return
        }
        
        val intent = Intent(context, FloatingBubbleService::class.java)
        context.startService(intent)
        call.resolve()
    }

    @PluginMethod
    fun hide(call: PluginCall) {
        val intent = Intent(context, FloatingBubbleService::class.java)
        context.stopService(intent)
        call.resolve()
    }
}