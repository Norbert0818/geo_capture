package com.example.geo_capture

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val galleryWorker = Executors.newSingleThreadExecutor()
    private var awaitingPermission: Pair<MethodCall, MethodChannel.Result>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "geocapture/gallery")
            .setMethodCallHandler { call, result ->
                if (call.method != "savePair") { result.notImplemented(); return@setMethodCallHandler }
                if (Build.VERSION.SDK_INT < 29 && (checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED || checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED)) {
                    if (awaitingPermission != null) {
                        result.error("gallery_busy", "A permission request is already open.", null)
                    } else {
                        awaitingPermission = call to result
                        requestPermissions(arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.WRITE_EXTERNAL_STORAGE), 7301)
                    }
                } else { savePair(call, result) }
            }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != 7301) return
        val pending = awaitingPermission ?: return
        awaitingPermission = null
        if (grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }) savePair(pending.first, pending.second)
        else pending.second.error("gallery_permission_denied", "Photos remain in the app; gallery permission was denied.", null)
    }

    private fun savePair(call: MethodCall, result: MethodChannel.Result) {
        galleryWorker.execute {
            try {
                val id = requireNotNull(call.argument<String>("photoId"))
                require(Regex("[a-fA-F0-9-]{36}").matches(id))
                val capturedAt = requireNotNull(call.argument<Number>("capturedAt")).toLong()
                val original = requireNotNull(call.argument<ByteArray>("original"))
                val stamped = requireNotNull(call.argument<ByteArray>("stamped"))
                val mime = requireNotNull(call.argument<String>("originalMimeType"))
                require(mime == "image/jpeg" || mime == "image/png")
                require(original.isNotEmpty() && stamped.isNotEmpty())
                saveImage(id, "original", original, mime, capturedAt)
                saveImage(id, "stamped", stamped, "image/jpeg", capturedAt)
                runOnUiThread { result.success(null) }
            } catch (error: Exception) {
                runOnUiThread { result.error("gallery_save_failed", "Photos remain in the app. Retry saving to the gallery.", null) }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun saveImage(id: String, variant: String, bytes: ByteArray, mime: String, capturedAt: Long) {
        val extension = if (mime == "image/png") "png" else "jpg"
        val name = "GeoCapture_${capturedAt}_${id}_${variant}.$extension"
        val folder = "${Environment.DIRECTORY_PICTURES}/GeoCapture/${if (variant == "original") "Originals" else "Stamped"}/"
        val collection = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val selection: String
        val arguments: Array<String>
        if (Build.VERSION.SDK_INT >= 29) {
            selection = "${MediaStore.Images.Media.DISPLAY_NAME}=? AND ${MediaStore.Images.Media.RELATIVE_PATH}=?"
            arguments = arrayOf(name, folder)
        } else {
            selection = "${MediaStore.Images.Media.DISPLAY_NAME}=? AND ${MediaStore.Images.Media.DESCRIPTION}=?"
            arguments = arrayOf(name, "GeoCapture:$id")
        }
        val existing = contentResolver.query(collection, arrayOf(MediaStore.Images.Media._ID), selection, arguments, null)?.use {
            if (it.moveToFirst()) ContentUris.withAppendedId(collection, it.getLong(0)) else null
        }
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, name)
            put(MediaStore.Images.Media.MIME_TYPE, mime)
            put(MediaStore.Images.Media.DATE_TAKEN, capturedAt)
            put(MediaStore.Images.Media.DESCRIPTION, "GeoCapture:$id")
            if (Build.VERSION.SDK_INT >= 29) {
                put(MediaStore.Images.Media.RELATIVE_PATH, folder)
                put(MediaStore.Images.Media.IS_PENDING, 1)
            } else {
                val directory = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "GeoCapture/${if (variant == "original") "Originals" else "Stamped"}")
                check(directory.exists() || directory.mkdirs())
                put(MediaStore.Images.Media.DATA, File(directory, name).absolutePath)
            }
        }
        val uri = existing ?: requireNotNull(contentResolver.insert(collection, values))
        try {
            if (existing != null && Build.VERSION.SDK_INT >= 29) contentResolver.update(uri, values, null, null)
            requireNotNull(contentResolver.openOutputStream(uri, "wt")).use { it.write(bytes) }
            if (Build.VERSION.SDK_INT >= 29) contentResolver.update(uri, ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }, null, null)
        } catch (error: Exception) {
            // Remove only this failed output; the authoritative app DB copy is kept.
            contentResolver.delete(uri, null, null)
            throw error
        }
    }

    override fun onDestroy() {
        galleryWorker.shutdown()
        super.onDestroy()
    }
}