package com.monetra.monetra

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.monetra.monetra/share"
        private const val EVENT_CHANNEL = "com.monetra.monetra/share/events"
        private const val NOTIF_LISTENER_CHANNEL = "com.monetra.monetra/notif_listener"
    }

    private var pendingShare: Map<String, String?>? = null
    private var eventSink: EventChannel.EventSink? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Ekstrak payload share sebelum super.onCreate agar URI content:// tidak diteruskan
        // sebagai route deep-link ke GoRouter.
        pendingShare = extractSharePayload(intent)
        sanitizeShareIntent(intent)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialShare" -> {
                        val payload = pendingShare
                        pendingShare = null
                        result.success(payload)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NOTIF_LISTENER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isPermissionGranted" -> {
                        val enabled = Settings.Secure.getString(
                            contentResolver,
                            "enabled_notification_listeners"
                        ) ?: ""
                        result.success(enabled.contains(packageName))
                    }
                    "openSettings" -> {
                        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    }
                    "getPendingDrafts" -> {
                        val prefs = getSharedPreferences(
                            MonetraNotificationListenerService.PREFS_NAME,
                            Context.MODE_PRIVATE
                        )
                        val raw = prefs.getString(
                            MonetraNotificationListenerService.KEY_DRAFTS,
                            "[]"
                        ) ?: "[]"
                        result.success(raw)
                    }
                    "removeDraft" -> {
                        val id = call.argument<String>("id")
                        if (id != null) {
                            val prefs = getSharedPreferences(
                                MonetraNotificationListenerService.PREFS_NAME,
                                Context.MODE_PRIVATE
                            )
                            val raw = prefs.getString(
                                MonetraNotificationListenerService.KEY_DRAFTS,
                                "[]"
                            ) ?: "[]"
                            val arr = JSONArray(raw)
                            val next = JSONArray()
                            for (i in 0 until arr.length()) {
                                val obj = arr.optJSONObject(i) ?: continue
                                if (obj.optString("id") != id) {
                                    next.put(obj)
                                }
                            }
                            prefs.edit().putString(
                                MonetraNotificationListenerService.KEY_DRAFTS,
                                next.toString()
                            ).apply()
                        }
                        result.success(true)
                    }
                    "clearAllDrafts" -> {
                        val prefs = getSharedPreferences(
                            MonetraNotificationListenerService.PREFS_NAME,
                            Context.MODE_PRIVATE
                        )
                        prefs.edit().putString(
                            MonetraNotificationListenerService.KEY_DRAFTS,
                            "[]"
                        ).apply()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        val payload = extractSharePayload(intent)
        sanitizeShareIntent(intent)
        super.onNewIntent(intent)
        setIntent(intent)
        if (payload == null) return
        val sink = eventSink
        if (sink != null) {
            sink.success(payload)
        } else {
            pendingShare = payload
        }
    }

    private fun sanitizeShareIntent(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND) {
            intent.data = null
            intent.clipData = null
        }
    }

    private fun extractSharePayload(intent: Intent?): Map<String, String?>? {
        if (intent?.action != Intent.ACTION_SEND) return null

        val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)
        val imageUri = readStreamUri(intent)
        val imagePath = imageUri?.let { copyUriToCache(it) }

        if (imagePath == null && sharedText.isNullOrBlank()) {
            return null
        }

        return mapOf(
            "imagePath" to imagePath,
            "text" to sharedText
        )
    }

    @Suppress("DEPRECATION")
    private fun readStreamUri(intent: Intent): Uri? {
        val extraStream = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
        }
        if (extraStream != null) return extraStream

        val clipUri = intent.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.uri
        if (clipUri != null) return clipUri

        return intent.data
    }

    private fun copyUriToCache(uri: Uri): String? {
        return try {
            val mime = contentResolver.getType(uri)?.lowercase() ?: ""
            val uriLower = uri.toString().lowercase()
            val ext = when {
                mime.contains("png") || uriLower.endsWith(".png") -> ".png"
                mime.contains("webp") || uriLower.endsWith(".webp") -> ".webp"
                else -> ".jpg"
            }
            val dir = File(cacheDir, "shared_receipts")
            if (!dir.exists()) {
                dir.mkdirs()
            }
            val outFile = File(dir, "receipt_${System.currentTimeMillis()}$ext")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return null
            outFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }
}
