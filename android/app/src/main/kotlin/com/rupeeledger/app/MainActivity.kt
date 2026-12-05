package com.rupeeledger.app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {

    companion object {
        private const val SMS_METHOD_CHANNEL = "com.rupeeledger.app/sms_methods"
        private const val SMS_EVENT_CHANNEL = "com.rupeeledger.app/sms_events"
        private const val SECURITY_METHOD_CHANNEL = "com.rupeeledger.app/security"
        private const val LAUNCHER_METHOD_CHANNEL = "com.rupeeledger.app/launcher"
        private const val SMS_PERMISSION_REQUEST_CODE = 4201
    }

    private var pendingSmsPermissionResult: MethodChannel.Result? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        @Suppress("DEPRECATION")
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, SMS_METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasSmsPermission" -> {
                    result.success(hasSmsPermissions())
                }
                "requestSmsPermission" -> {
                    if (hasSmsPermissions()) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    if (pendingSmsPermissionResult != null) {
                        result.error(
                            "PERMISSION_IN_PROGRESS",
                            "An SMS permission request is already in progress",
                            null
                        )
                        return@setMethodCallHandler
                    }
                    pendingSmsPermissionResult = result
                    ActivityCompat.requestPermissions(
                        this,
                        arrayOf(
                            Manifest.permission.READ_SMS,
                            Manifest.permission.RECEIVE_SMS
                        ),
                        SMS_PERMISSION_REQUEST_CODE
                    )
                }
                "scanInbox" -> {
                    if (!hasSmsPermissions()) {
                        result.error(
                            "PERMISSION_DENIED",
                            "READ_SMS permission is required to scan the inbox",
                            null
                        )
                        return@setMethodCallHandler
                    }
                    val sinceEpochMs = call.argument<Number>("sinceEpochMs")?.toLong()
                        ?: (call.arguments as? Number)?.toLong()
                    scanInboxAsync(sinceEpochMs, result)
                }
                "drainPendingBackgroundSms" -> {
                    val pending = SmsReceiver.drainPendingSms(applicationContext)
                    result.success(pending)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, SMS_EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    SmsReceiver.eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    SmsReceiver.eventSink = null
                }
            }
        )

        MethodChannel(messenger, SECURITY_METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "setScreenshotProtection" -> {
                    val enabled = call.argument<Boolean>("enabled")
                        ?: (call.arguments as? Boolean)
                        ?: false
                    runOnUiThread {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(true)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, LAUNCHER_METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "openUrl" -> {
                    val url = (call.argument<String>("url") ?: (call.arguments as? String))?.trim()
                    if (url.isNullOrEmpty()) {
                        result.error("INVALID_URL", "URL must not be empty", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val uri = Uri.parse(url)
                        val scheme = uri.scheme?.lowercase()
                        if (scheme != "http" && scheme != "https") {
                            result.error("INVALID_URL", "Unsupported URL scheme", null)
                            return@setMethodCallHandler
                        }
                        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                            addCategory(Intent.CATEGORY_BROWSABLE)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("LAUNCH_FAILED", e.message ?: "Unable to open URL", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun hasSmsPermissions(): Boolean {
        val readGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.READ_SMS
        ) == PackageManager.PERMISSION_GRANTED
        val receiveGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECEIVE_SMS
        ) == PackageManager.PERMISSION_GRANTED
        return readGranted && receiveGranted
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SMS_PERMISSION_REQUEST_CODE) {
            val pending = pendingSmsPermissionResult
            pendingSmsPermissionResult = null
            if (pending != null) {
                val granted = grantResults.isNotEmpty() &&
                    grantResults.all { it == PackageManager.PERMISSION_GRANTED } &&
                    hasSmsPermissions()
                pending.success(granted)
            }
        }
    }

    private fun scanInboxAsync(sinceEpochMs: Long?, result: MethodChannel.Result) {
        ioExecutor.execute {
            try {
                val messages = mutableListOf<Map<String, Any>>()
                val inboxUri: Uri = Telephony.Sms.Inbox.CONTENT_URI
                val projection = arrayOf(
                    Telephony.Sms.ADDRESS,
                    Telephony.Sms.BODY,
                    Telephony.Sms.DATE
                )
                val selection = if (sinceEpochMs != null) "${Telephony.Sms.DATE} > ?" else null
                val selectionArgs = if (sinceEpochMs != null) arrayOf(sinceEpochMs.toString()) else null
                val sortOrder = "${Telephony.Sms.DATE} DESC"

                contentResolver.query(inboxUri, projection, selection, selectionArgs, sortOrder)?.use { cursor ->
                    val addressIdx = cursor.getColumnIndex(Telephony.Sms.ADDRESS)
                    val bodyIdx = cursor.getColumnIndex(Telephony.Sms.BODY)
                    val dateIdx = cursor.getColumnIndex(Telephony.Sms.DATE)

                    while (cursor.moveToNext()) {
                        val sender = if (addressIdx >= 0) cursor.getString(addressIdx).orEmpty() else ""
                        val body = if (bodyIdx >= 0) cursor.getString(bodyIdx).orEmpty() else ""
                        val receivedAtMs = if (dateIdx >= 0) cursor.getLong(dateIdx) else 0L

                        if (body.isNotBlank()) {
                            messages.add(
                                mapOf(
                                    "sender" to sender,
                                    "body" to body,
                                    "receivedAtMs" to receivedAtMs
                                )
                            )
                        }
                    }
                }

                mainHandler.post { result.success(messages) }
            } catch (e: SecurityException) {
                mainHandler.post {
                    result.error("PERMISSION_DENIED", e.message ?: "SMS permission denied", null)
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("SCAN_ERROR", e.message ?: "Failed to query SMS inbox", null)
                }
            }
        }
    }

    override fun onDestroy() {
        SmsReceiver.eventSink = null
        ioExecutor.shutdown()
        super.onDestroy()
    }
}
