package com.glavakartela.fourpda

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private val notifChannelName = "com.glavakartela.fourpda/notifications"
    private val filesChannelName = "com.glavakartela.fourpda/files"
    private val notifChannelId = "fourpda_alerts"
    private val pickThemeRequestCode = 4071
    private var nextId = 1000
    private var pendingFileResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, notifChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "show") {
                    val title = call.argument<String>("title") ?: "4PDA"
                    val body = call.argument<String>("body") ?: ""
                    showNotification(title, body)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, filesChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "pickThemeFile") {
                    if (pendingFileResult != null) {
                        result.error("BUSY", "Выбор файла уже открыт", null)
                        return@setMethodCallHandler
                    }
                    pendingFileResult = result
                    try {
                        // Storage Access Framework (ACTION_OPEN_DOCUMENT) не требует
                        // разрешений на доступ к памяти на Android 8–16.
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(
                                Intent.EXTRA_MIME_TYPES,
                                arrayOf(
                                    "application/zip",
                                    "application/x-zip-compressed",
                                    "application/json",
                                    "text/plain",
                                    "text/x-dart",
                                    "application/octet-stream",
                                    "*/*"
                                )
                            )
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, pickThemeRequestCode)
                    } catch (e: Exception) {
                        pendingFileResult = null
                        result.error("PICKER_ERROR", e.message ?: "Не удалось открыть проводник", null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == pickThemeRequestCode) {
            val res = pendingFileResult
            pendingFileResult = null
            if (res == null) return
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                res.success(null)
                return
            }
            val uri = data.data!!
            try {
                val name = resolveDisplayName(uri) ?: "custom_theme"
                val bytes = readUriBytes(uri, 25 * 1024 * 1024)
                res.success(mapOf("name" to name, "bytes" to bytes))
            } catch (e: Exception) {
                res.error("READ_ERROR", e.message ?: "Не удалось прочитать файл", null)
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun resolveDisplayName(uri: Uri): String? {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) return cursor.getString(idx)
            }
        }
        return uri.lastPathSegment?.substringAfterLast('/')
    }

    private fun readUriBytes(uri: Uri, maxBytes: Int): ByteArray {
        contentResolver.openInputStream(uri)?.use { input ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(16 * 1024)
            var total = 0
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                total += n
                if (total > maxBytes) {
                    throw IllegalArgumentException("Файл темы слишком большой (> 25 МБ)")
                }
                out.write(buf, 0, n)
            }
            return out.toByteArray()
        } ?: throw IllegalStateException("Не удалось открыть поток файла")
    }

    private fun showNotification(title: String, body: String) {
        val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(
                notifChannelId,
                "4PDA Notifications",
                NotificationManager.IMPORTANCE_DEFAULT
            )
            mgr.createNotificationChannel(ch)
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, notifChannelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notif = builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .build()
        mgr.notify(nextId++, notif)
    }
}
