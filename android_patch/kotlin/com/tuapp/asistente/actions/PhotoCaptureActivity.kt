package com.tuapp.asistente.actions

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.hardware.Camera
import android.graphics.SurfaceTexture
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import androidx.core.content.ContextCompat

class PhotoCaptureActivity : Activity() {
    private var camera: Camera? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA)
            != PackageManager.PERMISSION_GRANTED
        ) {
            finish()
            return
        }

        val lens = intent.getStringExtra("lens") ?: "back"
        val useFlash = intent.getBooleanExtra("flash", false)
        val cameraId = if (lens == "front") {
            findCameraId(Camera.CameraInfo.CAMERA_FACING_FRONT)
        } else {
            findCameraId(Camera.CameraInfo.CAMERA_FACING_BACK)
        }

        if (cameraId < 0) {
            finish()
            return
        }

        try {
            camera = Camera.open(cameraId)
            val params = camera!!.parameters
            params.flashMode = if (useFlash) {
                Camera.Parameters.FLASH_MODE_ON
            } else {
                Camera.Parameters.FLASH_MODE_AUTO
            }
            camera!!.parameters = params

            val surface = SurfaceTexture(10)
            camera!!.setPreviewTexture(surface)
            camera!!.startPreview()
            camera!!.takePicture(null, null, Camera.PictureCallback { data, cam ->
                Thread {
                    savePhoto(data)
                    runOnUiThread {
                        cam.release()
                        finish()
                    }
                }.start()
            })
        } catch (_: Exception) {
            camera?.release()
            finish()
        }
    }

    private fun findCameraId(facing: Int): Int {
        val info = Camera.CameraInfo()
        for (i in 0 until Camera.getNumberOfCameras()) {
            Camera.getCameraInfo(i, info)
            if (info.facing == facing) return i
        }
        return -1
    }

    private fun savePhoto(data: ByteArray) {
        val name = "Orbit_${System.currentTimeMillis()}.jpg"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, name)
                put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Orbit")
            }
            val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            uri?.let {
                contentResolver.openOutputStream(it)?.use { os -> os.write(data) }
            }
        } else {
            @Suppress("DEPRECATION")
            MediaStore.Images.Media.insertImage(
                contentResolver,
                BitmapFactory.decodeByteArray(data, 0, data.size),
                name,
                null
            )
        }
    }
}