package com.tuapp.asistente.actions

import android.app.ActivityManager
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Environment
import android.os.StatFs
import java.io.File

object HardwareActions {

    fun getHardwareInfo(context: Context): Map<String, Any> {
        val app = context.applicationContext
        val am = app.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mi = ActivityManager.MemoryInfo()
        am.getMemoryInfo(mi)

        val ramTotalMb = (mi.totalMem / (1024 * 1024)).toInt()
        val ramAvailMb = (mi.availMem / (1024 * 1024)).toInt()

        val filesDir = app.filesDir
        val stat = StatFs(filesDir.path)
        val storageFreeGb = stat.availableBytes / (1024.0 * 1024.0 * 1024.0)
        val storageTotalGb = stat.totalBytes / (1024.0 * 1024.0 * 1024.0)

        val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        var online = false
        var netType = "none"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val active = cm.activeNetwork
            val caps = active?.let { cm.getNetworkCapabilities(it) }
            if (caps != null) {
                online = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                        caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                netType = when {
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
                    else -> "other"
                }
            }
        } else {
            @Suppress("DEPRECATION")
            val info = cm.activeNetworkInfo
            online = info?.isConnected == true
            netType = when (info?.type) {
                ConnectivityManager.TYPE_WIFI -> "wifi"
                ConnectivityManager.TYPE_MOBILE -> "cellular"
                else -> "none"
            }
        }

        val tier = when {
            ramTotalMb < 3000 -> "ultra-light"
            ramTotalMb < 5000 -> "light"
            ramTotalMb < 8000 -> "medium"
            ramTotalMb < 12000 -> "large"
            else -> "flagship"
        }

        val extDir = app.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: filesDir
        val modelsDir = File(extDir, "models").absolutePath

        return mapOf(
            "ramTotalMb" to ramTotalMb,
            "ramAvailMb" to ramAvailMb,
            "lowMemory" to mi.lowMemory,
            "storageFreeGb" to storageFreeGb,
            "storageTotalGb" to storageTotalGb,
            "cpuCores" to Runtime.getRuntime().availableProcessors(),
            "abis" to Build.SUPPORTED_ABIS.toList(),
            "online" to online,
            "networkType" to netType,
            "tier" to tier,
            "sdkInt" to Build.VERSION.SDK_INT,
            "modelsDir" to modelsDir
        )
    }
}