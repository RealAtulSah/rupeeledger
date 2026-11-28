package com.rupeeledger.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

class SmsReceiver : BroadcastReceiver() {

    companion object {
        const val PREFS_NAME = "rupeeledger_sms_buffer"
        private const val BUFFER_KEY = "pending_sms_json"
        private const val MAX_BUFFERED_ITEMS = 200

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
                        bufferSms(context, sender, fullBody, receivedAtMs)
                    }
                }
            } else {
                bufferSms(context, sender, fullBody, receivedAtMs)
            }
        }
    }
}
