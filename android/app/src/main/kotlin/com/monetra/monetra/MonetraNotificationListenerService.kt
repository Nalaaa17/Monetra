package com.monetra.monetra

import android.app.Notification
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

class MonetraNotificationListenerService : NotificationListenerService() {
    companion object {
        const val PREFS_NAME = "monetra_notif_drafts"
        const val KEY_DRAFTS = "pending_drafts"

        private val BANK_PACKAGES = mapOf(
            "id.bmri.livin" to "Mandiri",
            "com.bca" to "BCA",
            "com.bca.mybca.omni.android" to "BCA",
            "id.co.bri.brimo" to "BRI",
            "id.co.bankbkemobile.digitalbank" to "SeaBank",
            "com.jago.digitalBanking" to "Jago",
            "com.gojek.app" to "GoPay",
            "com.gojek.gopay" to "GoPay",
            "ovo.id" to "OVO",
            "id.dana" to "DANA",
            "com.shopee.id" to "ShopeePay",
            "src.com.bni" to "BNI",
            "id.co.bni.wondr" to "BNI",
            "com.bcadigital.blu" to "blu",
            "com.telkom.mwallet" to "LinkAja"
        )

        private val AMOUNT_REGEX = Regex(
            """(?:RP|IDR)\.?\s*([0-9][0-9.,]{1,15})""",
            RegexOption.IGNORE_CASE
        )

        private val INCOME_KEYWORDS = listOf(
            "dana masuk", "transfer masuk", "saldo masuk", "uang masuk",
            "kredit", "diterima", "top up berhasil", "cashback", "menerima"
        )

        private val TX_KEYWORDS = listOf(
            "rp", "idr", "transaksi", "pembayaran", "bayar", "transfer",
            "debit", "qris", "berhasil", "keluar", "masuk", "top up"
        )
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val bankName = BANK_PACKAGES[sbn.packageName] ?: return

        val extras = sbn.notification?.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim() ?: ""
        val text = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim()
            ?: extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim()
            ?: ""

        val combined = "$title $text".trim()
        if (combined.isBlank()) return

        val lower = combined.lowercase()
        if (TX_KEYWORDS.none { lower.contains(it) }) return

        val match = AMOUNT_REGEX.find(combined) ?: return
        val rawNum = match.groupValues[1]
        val amount = parseRupiah(rawNum)
        if (amount <= 0L) return

        val type = if (INCOME_KEYWORDS.any { lower.contains(it) }) "income" else "expense"
        val note = if (title.isNotEmpty() && text.isNotEmpty()) {
            "$bankName: $text".take(90)
        } else {
            "$bankName: $combined".take(90)
        }

        saveDraft(
            bankName = bankName,
            type = type,
            amount = amount,
            note = note,
            timestamp = sbn.postTime
        )
    }

    private fun parseRupiah(raw: String): Long {
        var cleaned = raw.trim()
        // Hilangkan sen di belakang koma/titik (mis. 45.000,00 -> 45.000)
        if (cleaned.contains(",") && cleaned.substringAfterLast(",").length == 2) {
            cleaned = cleaned.substringBeforeLast(",")
        }
        val digits = cleaned.replace(Regex("[^0-9]"), "")
        return digits.toLongOrNull() ?: 0L
    }

    private fun saveDraft(
        bankName: String,
        type: String,
        amount: Long,
        note: String,
        timestamp: Long
    ) {
        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val existingRaw = prefs.getString(KEY_DRAFTS, "[]") ?: "[]"
        val arr = try {
            JSONArray(existingRaw)
        } catch (_: Exception) {
            JSONArray()
        }

        // Deduplikasi notifikasi ganda dalam rentang 30 detik
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val prevAmount = obj.optLong("amount", -1)
            val prevBank = obj.optString("bankName", "")
            val prevTime = obj.optLong("timestamp", 0)
            if (prevAmount == amount && prevBank == bankName && kotlin.math.abs(timestamp - prevTime) < 30_000) {
                return
            }
        }

        val item = JSONObject().apply {
            put("id", UUID.randomUUID().toString())
            put("bankName", bankName)
            put("type", type)
            put("amount", amount)
            put("note", note)
            put("timestamp", timestamp)
        }

        val updated = JSONArray()
        updated.put(item)
        val limit = minOf(arr.length(), 29)
        for (i in 0 until limit) {
            updated.put(arr.get(i))
        }

        prefs.edit().putString(KEY_DRAFTS, updated.toString()).apply()
    }
}
