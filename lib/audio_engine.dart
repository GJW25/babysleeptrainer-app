import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

// This is our custom audio source that generates a continuous stream of white noise.
class WhiteNoiseSource extends StreamAudioSource {
  final _byteStreamController = StreamController<List<int>>();
  final _random = Random();

  WhiteNoiseSource() {
    // This timer continuously generates random bytes to create a white noise effect.
    Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!_byteStreamController.isClosed) {
        final buffer =
            List<int>.generate(8192, (i) => _random.nextInt(256) - 128);
        _byteStreamController.add(buffer);
      } else {
        timer.cancel();
      }
    });
  }

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    return StreamAudioResponse(
      sourceLength: null, // Indefinite length for a continuous stream
      contentLength: null,
      offset: 0,
      stream: _byteStreamController.stream,
      contentType: 'audio/x-raw,rate=44100,channels=1,signed=true,bits=8',
    );
  }
}

// The main class for controlling all audio playback logic.
class AudioEngine {
  final _audioPlayer = AudioPlayer();
  Timer? _volumeTimer;

  AudioEngine() {
    _audioPlayer.setLoopMode(LoopMode.one);
  }

  void dispose() {
    _volumeTimer?.cancel();
    _audioPlayer.dispose();
  }

  Future<void> stop() async {
    _volumeTimer?.cancel();
    if (_audioPlayer.playing) {
      await _audioPlayer.stop();
    }
  }

  // Ramps the volume from its current level to a new target over 3 seconds.
  Future<void> triggerRampUp(double targetVolumePercent) async {
    _volumeTimer?.cancel();
    final double startVolume = _audioPlayer.playing ? _audioPlayer.volume : 0.0;
    final double targetVolume = (targetVolumePercent / 100.0).clamp(0.0, 1.0);
    const rampDuration = Duration(seconds: 3);
    const steps = 30; // 30 steps over 3 seconds = one step every 100ms
    final stepDuration =
        Duration(milliseconds: rampDuration.inMilliseconds ~/ steps);
    final volumeStep = (targetVolume - startVolume) / steps;

    if (!_audioPlayer.playing) {
      try {
        await _audioPlayer.setAudioSource(WhiteNoiseSource(), preload: false);
        _audioPlayer.setVolume(startVolume);
        _audioPlayer.play();
      } catch (e) {
        print("Error setting audio source: $e");
        return;
      }
    }

    int currentStep = 0;
    _volumeTimer = Timer.periodic(stepDuration, (timer) {
      currentStep++;
      if (currentStep > steps) {
        timer.cancel();
        _audioPlayer.setVolume(targetVolume);
      } else {
        _audioPlayer.setVolume(
            (startVolume + (volumeStep * currentStep)).clamp(0.0, 1.0));
      }
    });
  }

  // Handles the linear fade and oscillation during the 'Playing' state.
  void startPlaying({
    required double playingVolumePercent,
    required double playTimeMinutes,
    required bool oscillationEnabled,
    required double oscillationVolumePercent,
    required double oscillationPeriodSeconds,
    required VoidCallback onFinished,
  }) {
    _volumeTimer?.cancel();

    final double startVolume = (playingVolumePercent / 100.0).clamp(0.0, 1.0);
    final double endVolume = startVolume * 0.05;
    final playDurationMs = playTimeMinutes * 60 * 1000;
    final startTime = DateTime.now().millisecondsSinceEpoch;

    _volumeTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      final elapsedMs = DateTime.now().millisecondsSinceEpoch - startTime;

      if (elapsedMs >= playDurationMs) {
        timer.cancel();
        startFadeOut(onFinished: onFinished);
        return;
      }

      final double fadeProgress = elapsedMs / playDurationMs;
      final double baseVolume =
          startVolume - (fadeProgress * (startVolume - endVolume));
      double finalVolume = baseVolume;

      if (oscillationEnabled) {
        final double oscillationDepth =
            (oscillationVolumePercent / 100.0) * baseVolume;
        // Ensure period is not zero to avoid division by zero
        final double period =
            oscillationPeriodSeconds > 0 ? oscillationPeriodSeconds : 1.0;
        final double phase = (elapsedMs / (period * 1000)) * 2 * pi;
        final double sineOffset = sin(phase) * oscillationDepth;
        finalVolume += sineOffset;
      }

      _audioPlayer.setVolume(finalVolume.clamp(0.0, 1.0));
    });
  }

  // Fades the sound completely to zero over 5 seconds.
  void startFadeOut({required VoidCallback onFinished}) {
    _volumeTimer?.cancel();

    _volumeTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      double currentVolume = _audioPlayer.volume;
      if (currentVolume > 0.01) {
        _audioPlayer
            .setVolume(max(0, currentVolume - 0.02)); // Fade in 50 steps
      } else {
        timer.cancel();
        stop();
        onFinished();
      }
    });
  }
}
