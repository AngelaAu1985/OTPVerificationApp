package com.example.otpverification

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.google.android.gms.auth.api.phone.SmsRetriever
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.api.Status

class SmsReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "SmsReceiver"
        private const val OTP_REGEX = "^<#>.*(\\d{6}).*YourAppHash.*$"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (SmsRetriever.SMS_RETRIEVED_ACTION != intent.action) return

        val extras = intent.extras ?: return
        val status = extras.get(SmsRetriever.EXTRA_STATUS) as? Status ?: return

        when (status.statusCode) {
            CommonStatusCodes.SUCCESS -> {
                // دریافت پیامک با موفقیت
                val message = extras.getString(SmsRetriever.EXTRA_SMS_MESSAGE) ?: return
                val otp = extractOTP(message)
                if (otp != null) {
                    // ارسال OTP به Flutter از طریق MethodChannel
                    OTPVerificationPlugin.channel?.invokeMethod("onOtpReceived", otp)
                }
            }
            CommonStatusCodes.TIMEOUT -> {
                // زمان انتظار تمام شد
                OTPVerificationPlugin.channel?.invokeMethod("onOtpTimeout", null)
            }
            else -> {
                // خطا
                OTPVerificationPlugin.channel?.invokeMethod("onOtpError", status.statusMessage)
            }
        }
    }

    private fun extractOTP(message: String): String? {
        val regex = Regex(OTP_REGEX)
        val match = regex.find(message)
        return match?.groupValues?.get(1)
    }
}