package com.tuapp.asistente

import android.content.Context
import com.tuapp.asistente.actions.CommsActions
import com.tuapp.asistente.actions.SystemActions
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

object BridgeAdditions {
    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "callPhoneDirect" -> {
                result.success(CommsActions.callPhoneDirect(context, call.argument<String>("number") ?: ""))
                return true
            }
            "takePhoto" -> {
                result.success(SystemActions.takePhoto(context, call.argument<String>("lens"), call.argument<Boolean>("flash")))
                return true
            }
            "toggleWifi" -> {
                result.success(SystemActions.toggleWifi(context, call.argument<Boolean>("enabled")))
                return true
            }
            "toggleBluetooth" -> {
                result.success(SystemActions.toggleBluetooth(context, call.argument<Boolean>("enabled")))
                return true
            }
            "toggleAirplane" -> {
                result.success(SystemActions.toggleAirplane(context, call.argument<Boolean>("enabled")))
                return true
            }
            "setBrightness" -> {
                result.success(SystemActions.setBrightness(context, call.argument<String>("direction"), call.argument<Int>("level")))
                return true
            }
            "getBattery" -> {
                result.success(SystemActions.getBattery(context))
                return true
            }
        }
        return false
    }
}