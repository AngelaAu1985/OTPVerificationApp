package com.example.otpverification

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity: FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        OTPVerificationPlugin.registerWith(flutterEngine.plugins)
    }
}
OTPVerificationPlugin.registerWith(registrarFor("com.example.otpverification.OTPVerificationPlugin"))