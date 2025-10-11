package com.example.baby_sleep_trainer

import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val AUDIO_CHANNEL = "com.babysleeptrainer/audio"
    private val WAKELOCK_CHANNEL = "com.babysleeptrainer/wakelock"
    private var audioStreamHandler: AudioStreamHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Setup for Microphone Stream
        audioStreamHandler = AudioStreamHandler(this)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_CHANNEL)
            .setStreamHandler(audioStreamHandler)

        // Setup for Wakelock
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WAKELOCK_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "enable" -> {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(null)
                }
                "disable" -> {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}