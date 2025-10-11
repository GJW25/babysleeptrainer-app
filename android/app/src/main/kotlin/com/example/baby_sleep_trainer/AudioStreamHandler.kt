package com.example.baby_sleep_trainer

import android.Manifest
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import androidx.core.app.ActivityCompat
import io.flutter.plugin.common.EventChannel
import io.flutter.embedding.android.FlutterActivity
import kotlin.concurrent.thread

class AudioStreamHandler(private val activity: FlutterActivity) : EventChannel.StreamHandler {
    private var eventSink: EventChannel.EventSink? = null
    private var audioRecord: AudioRecord? = null
    private var isRecording = false

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        this.eventSink = events
        startRecording()
    }

    override fun onCancel(arguments: Any?) {
        stopRecording()
        eventSink = null
    }

    private fun startRecording() {
        if (ActivityCompat.checkSelfPermission(activity, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            eventSink?.error("PERMISSIONS_DENIED", "Microphone permission not granted", null)
            return
        }

        val bufferSize = AudioRecord.getMinBufferSize(16000, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        audioRecord = AudioRecord(MediaRecorder.AudioSource.MIC, 16000, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, bufferSize)

        isRecording = true
        audioRecord?.startRecording()

        thread(start = true) {
            val buffer = ShortArray(bufferSize)
            while (isRecording) {
                val readSize = audioRecord?.read(buffer, 0, buffer.size) ?: 0
                if (readSize > 0) {
                    var sum = 0.0
                    for (sample in buffer) {
                        sum += sample * sample
                    }
                    val rms = Math.sqrt(sum / buffer.size)
                    activity.runOnUiThread {
                        eventSink?.success(rms)
                    }
                }
            }
        }
    }

    private fun stopRecording() {
        isRecording = false
        audioRecord?.stop()
        audioRecord?.release()
        audioRecord = null
    }
}