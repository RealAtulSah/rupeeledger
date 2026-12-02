package com.rupeeledger.app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import dev.fluttercommunity.workmanager.BackgroundWorker
import dev.fluttercommunity.workmanager.SharedPreferenceHelper
import dev.fluttercommunity.workmanager.buildTaskInputData
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

class SmsReceiver : BroadcastReceiver() {

    companion object {
        const val PREFS_NAME = "rupeeledger_sms_buffer"
        const val PROCESS_SMS_TASK_NAME = "rupeeledger_process_sms"
        const val SMS_CHANNEL_ID = "rupeeledger_sms_v2"
        const val SMS_NOTIFICATION_ID = 4202

        private const val BUFFER_KEY = "pending_sms_json"
        private const val MAX_BUFFERED_ITEMS = 200
        private const val REQUEST_CODE_OPEN_INBOX = 4202
        private const val REQUEST_CODE_APPROVE_LATEST = 4203

        private val lock = Any()
        private val mainHandler = Handler(Looper.getMainLooper())

        @Volatile
        var eventSink: EventChannel.EventSink? = null

        private val CURRENCY_OR_CHANNEL_KEYWORDS = listOf(
            "rs.", "rs ", "inr", "₹", "rupees",
            "upi", "imps", "neft", "rtgs", "vpa",
            "a/c", "acct", "account", "card",
            "gpay", "phonepe", "paytm", "bhim"
        )

        private val TRANSACTION_KEYWORDS = listOf(
            "debited", "credited", "spent", "withdrawn", "deposited",
            "paid", "received", "sent", "transferred", "purchase",
            "txn", "transaction", "payment", "autopay", "mandate", "emi"
        )

        private val OTP_KEYWORDS = listOf(
            "otp", "one time password", "one-time password", "verification code"
        )

        private val BALANCE_SECTION_REGEX = Regex(
            """\b(?:available\s+bal(?:ance)?|avl\.?\s*bal(?:ance)?|clear\s+bal(?:ance)?|closing\s+bal(?:ance)?|current\s+bal(?:ance)?|a/c\s+bal(?:ance)?)\b""",
            RegexOption.IGNORE_CASE
        )

        private val PRE_CURRENCY_AMOUNT_REGEX = Regex(
            """(?:rs\.?|inr|₹)\s*([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)""",
            RegexOption.IGNORE_CASE
        )

        private val POST_CURRENCY_AMOUNT_REGEX = Regex(
            """\b([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)\s*(?:rs\.?|inr)\b""",
            RegexOption.IGNORE_CASE
        )

        private val MERCHANT_PATTERNS = listOf(
            Regex(
                """\b(?:info\s*[:\-]?\s*)?upi/(?:p2[am]/)?(?:[0-9]{6,}/)?([a-z0-9][a-z0-9 &._@-]{1,40}?)(?=/|\.\s|\.$|[;,\n]|\s+(?:on|dated|via|through|using|ref|upi|utr|rrn|avl|avail|bal|not\s+you|if\s+not|call|sms)\b|$)""",
                RegexOption.IGNORE_CASE
            ),
            Regex(
                """\b(?:to|at|towards|for|via|from|by)\s+(?:vpa\s+)?([a-z0-9._-]+@[a-z0-9.-]+)""",
                RegexOption.IGNORE_CASE
            ),
            Regex(
                """\b(?:spent\s+at|paid\s+to|transferred\s+to|sent\s+to|debited\s+for|purchase\s+at|at|to|towards|from)\s+([a-z0-9][a-z0-9 &.*_-]{1,36}?)(?=\s+(?:on|dated|via|through|using|ref|upi|utr|rrn|avl|avail|bal|not\s+you|if\s+not|call|sms)\b|[.;,\n]|$)""",
                RegexOption.IGNORE_CASE
            )
        )

        fun isLikelyFinancialSms(sender: String, body: String): Boolean {
            val normalized = body.lowercase(Locale.ROOT)
            if (normalized.isBlank()) return false

            val hasTxnWord = TRANSACTION_KEYWORDS.any { normalized.contains(it) }
            val hasCurrencyOrChannel = CURRENCY_OR_CHANNEL_KEYWORDS.any { normalized.contains(it) }

            if (OTP_KEYWORDS.any { normalized.contains(it) } && !hasTxnWord) {
                return false
            }

            return hasTxnWord && (hasCurrencyOrChannel || sender.any { it.isLetter() })
        }

        fun bufferSms(context: Context, sender: String, body: String, receivedAtMs: Long) {
            synchronized(lock) {
                val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val existingJson = prefs.getString(BUFFER_KEY, null)
                val array = try {
                    if (existingJson.isNullOrBlank()) JSONArray() else JSONArray(existingJson)
                } catch (_: Exception) {
                    JSONArray()
                }

                val item = JSONObject().apply {
                    put("sender", sender)
                    put("body", body)
                    put("receivedAtMs", receivedAtMs)
                }
                array.put(item)

                // Trim oldest entries if buffer exceeds cap
                val trimmed = if (array.length() > MAX_BUFFERED_ITEMS) {
                    val start = array.length() - MAX_BUFFERED_ITEMS
                    JSONArray().apply {
                        for (i in start until array.length()) {
                            put(array.get(i))
                        }
                    }
                } else {
                    array
                }

                prefs.edit().putString(BUFFER_KEY, trimmed.toString()).commit()
            }
        }

        fun drainPendingSms(context: Context): List<Map<String, Any>> {
            val rawJson: String?
            synchronized(lock) {
                val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                rawJson = prefs.getString(BUFFER_KEY, null)
                prefs.edit().remove(BUFFER_KEY).commit()
            }

            if (rawJson.isNullOrBlank()) return emptyList()

            return try {
                val array = JSONArray(rawJson)
                val list = mutableListOf<Map<String, Any>>()
                for (i in 0 until array.length()) {
                    val obj = array.optJSONObject(i) ?: continue
                    val sender = obj.optString("sender", "")
                    val body = obj.optString("body", "")
                    val receivedAtMs = obj.optLong("receivedAtMs", 0L)
                    if (body.isNotBlank()) {
                        list.add(
                            mapOf(
                                "sender" to sender,
                                "body" to body,
                                "receivedAtMs" to receivedAtMs
                            )
                        )
                    }
                }
                list
            } catch (_: Exception) {
                emptyList()
            }
        }

        private fun enqueueBackgroundSmsWorker(context: Context) {
            try {
                val appContext = context.applicationContext
                if (SharedPreferenceHelper.getCallbackHandle(appContext) == -1L) {
                    return
                }
                val inputData = buildTaskInputData(
                    dartTask = PROCESS_SMS_TASK_NAME,
                    payload = null,
                    foregroundServiceConfig = null,
                    uniqueName = PROCESS_SMS_TASK_NAME
                )
                val requestBuilder = OneTimeWorkRequest.Builder(BackgroundWorker::class.java)
                    .setInputData(inputData)
                    .addTag(PROCESS_SMS_TASK_NAME)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    requestBuilder.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                }
                WorkManager.getInstance(appContext).enqueueUniqueWork(
                    PROCESS_SMS_TASK_NAME,
                    ExistingWorkPolicy.APPEND_OR_REPLACE,
                    requestBuilder.build()
                )
            } catch (_: Exception) {
                // Safe no-op if WorkManager is not yet initialized
            }
        }

        private fun postDetectedSmsNotification(context: Context, sender: String, body: String) {
            val appContext = context.applicationContext
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val granted = ContextCompat.checkSelfPermission(
                    appContext,
                    Manifest.permission.POST_NOTIFICATIONS
                ) == PackageManager.PERMISSION_GRANTED
                if (!granted) return
            }

            val notificationManagerCompat = NotificationManagerCompat.from(appContext)
            if (!notificationManagerCompat.areNotificationsEnabled()) return

            ensureSmsNotificationChannel(appContext)

            val amount = extractAmountPreview(body)
            val merchant = extractMerchantPreview(body)
            val previewText = buildPreviewText(sender, amount, merchant)

            val openInboxIntent = createDeepLinkPendingIntent(
                context = appContext,
                requestCode = REQUEST_CODE_OPEN_INBOX,
                uriString = "rupeeledger://sms-inbox"
            )
            val approveLatestIntent = createDeepLinkPendingIntent(
                context = appContext,
                requestCode = REQUEST_CODE_APPROVE_LATEST,
                uriString = "rupeeledger://sms-inbox?action=approveLatest"
            )

            val smallIcon = if (appContext.applicationInfo.icon != 0) {
                R.mipmap.ic_launcher
            } else {
                android.R.drawable.ic_dialog_info
            }

            val notification = NotificationCompat.Builder(appContext, SMS_CHANNEL_ID)
                .setSmallIcon(smallIcon)
                .setContentTitle("₹ledger — Bank/UPI SMS Detected")
                .setContentText(previewText)
                .setStyle(NotificationCompat.BigTextStyle().bigText(previewText))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setAutoCancel(true)
                .setContentIntent(openInboxIntent)
                .addAction(0, "Add Now", approveLatestIntent)
                .build()

            try {
                notificationManagerCompat.notify(SMS_NOTIFICATION_ID, notification)
            } catch (_: SecurityException) {
                // Guard against runtime notification permission revocation
            }
        }

        private fun ensureSmsNotificationChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            val channel = NotificationChannel(
                SMS_CHANNEL_ID,
                "Detected SMS Transactions",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Instant on-device alerts for detected bank and UPI SMS"
                enableVibration(true)
            }
            manager.createNotificationChannel(channel)
        }

        private fun createDeepLinkPendingIntent(
            context: Context,
            requestCode: Int,
            uriString: String
        ): PendingIntent {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(uriString), context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            return PendingIntent.getActivity(context, requestCode, intent, flags)
        }

        private fun extractAmountPreview(body: String): String? {
            val balMatch = BALANCE_SECTION_REGEX.find(body)
            val searchSlice = if (balMatch != null && balMatch.range.first > 0) {
                body.substring(0, balMatch.range.first)
            } else {
                body
            }
            val match = PRE_CURRENCY_AMOUNT_REGEX.find(searchSlice)
                ?: POST_CURRENCY_AMOUNT_REGEX.find(searchSlice)
                ?: PRE_CURRENCY_AMOUNT_REGEX.find(body)
                ?: POST_CURRENCY_AMOUNT_REGEX.find(body)
            return match?.groupValues?.getOrNull(1)?.trim()?.takeIf { it.isNotEmpty() }
        }

        private fun extractMerchantPreview(body: String): String? {
            for (pattern in MERCHANT_PATTERNS) {
                val raw = pattern.find(body)?.groupValues?.getOrNull(1)?.trim() ?: continue
                val cleaned = raw.replace(Regex("""\s+"""), " ").trim(' ', '.', '-', ':')
                if (cleaned.length >= 2 && !cleaned.equals("your", ignoreCase = true)) {
                    return cleaned
                }
            }
            return null
        }

        private fun buildPreviewText(sender: String, amount: String?, merchant: String?): String {
            return when {
                amount != null && merchant != null ->
                    "₹$amount • $merchant — Tap to review or Add Now"
                amount != null && sender.isNotBlank() ->
                    "₹$amount ($sender) — Tap to review or Add Now"
                amount != null ->
                    "₹$amount — Tap to review or Add Now"
                merchant != null ->
                    "$merchant — Tap to review or Add Now"
                sender.isNotBlank() ->
                    "From $sender — Tap to review or Add Now"
                else ->
                    "Tap to review or Add Now"
            }
        }
    }

    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) return
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return

        val pdus = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        if (pdus.isEmpty()) return

        // Group multipart PDUs by originating address
        val groupedBodies = linkedMapOf<String, StringBuilder>()
        val groupedTimestamps = linkedMapOf<String, Long>()

        for (sms in pdus) {
            val sender = sms.displayOriginatingAddress ?: sms.originatingAddress ?: ""
            val bodyPart = sms.displayMessageBody ?: sms.messageBody ?: ""
            val ts = if (sms.timestampMillis > 0L) sms.timestampMillis else System.currentTimeMillis()

            groupedBodies.getOrPut(sender) { StringBuilder() }.append(bodyPart)
            groupedTimestamps.putIfAbsent(sender, ts)
        }

        for ((sender, bodyBuilder) in groupedBodies) {
            val fullBody = bodyBuilder.toString()
            val receivedAtMs = groupedTimestamps[sender] ?: System.currentTimeMillis()

            if (!isLikelyFinancialSms(sender, fullBody)) {
                continue
            }

            val sink = eventSink
            if (sink != null) {
                val payload = mapOf<String, Any>(
                    "sender" to sender,
                    "body" to fullBody,
                    "receivedAtMs" to receivedAtMs
                )
                mainHandler.post {
                    val activeSink = eventSink
                    if (activeSink != null) {
                        activeSink.success(payload)
                    } else {
                        handleBackgroundSms(context, sender, fullBody, receivedAtMs)
                    }
                }
            } else {
                handleBackgroundSms(context, sender, fullBody, receivedAtMs)
            }
        }
    }

    private fun handleBackgroundSms(
        context: Context,
        sender: String,
        body: String,
        receivedAtMs: Long
    ) {
        bufferSms(context, sender, body, receivedAtMs)
        enqueueBackgroundSmsWorker(context)
        postDetectedSmsNotification(context, sender, body)
    }
}
