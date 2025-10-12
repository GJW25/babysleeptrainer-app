import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:permission_handler/permission_handler.dart';

// This is a custom audio source for generating white noise for the just_audio player.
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

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Baby Sleep Trainer',
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        primaryColor: const Color(0xFF00796B),
        scaffoldBackgroundColor: const Color(0xFF212121),
        sliderTheme: SliderThemeData(
          activeTrackColor: const Color(0xFF00796B),
          inactiveTrackColor: Colors.grey.shade700,
          thumbColor: Colors.white,
        ),
        switchTheme: SwitchThemeData(
          thumbColor: MaterialStateProperty.all(Colors.white),
          trackColor: MaterialStateProperty.resolveWith((states) {
            return states.contains(MaterialState.selected)
                ? const Color(0xFF00796B)
                : Colors.grey.shade700;
          }),
        ),
      ),
      home: const MyHomePage(),
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key});

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

enum AudioState { idle, rampingUp, playing, fadingOut }

class _MyHomePageState extends State<MyHomePage> {
  static const _audioChannel = EventChannel('com.babysleeptrainer/audio');
  static const _wakelockChannel =
      MethodChannel('com.babysleeptrainer/wakelock');
  StreamSubscription? _micSubscription;

  // --- Audio Player State ---
  final _audioPlayer = AudioPlayer();
  AudioState _audioState = AudioState.idle;
  Timer? _playbackTimer;
  Timer? _fadeOutTimer;

  bool _isMonitoring = false;
  int _detectedSoundLevel = 0;
  double _disturbanceLevel = 0.0;
  final List<double> _halfSecondAverages = [];

  // --- UI Control State ---
  double _sensitivity = 50.0;
  double _playTime = 0.5; // Default to 30 seconds
  bool _oscillationEnabled = true;
  double _oscillationVolume = 75.0;
  double _oscillationPeriod = 9.0;
  bool _screensaverEnabled = false;

  @override
  void initState() {
    super.initState();
    _audioPlayer.setLoopMode(LoopMode.one);
  }

  @override
  void dispose() {
    _stopMonitoring();
    _audioPlayer.dispose();
    super.dispose();
  }

  int _convertRmsToDisplayLevel(double rms) {
    if (rms <= 0) return 0;
    final double minLog = log(10);
    final double maxLog = log(3500);
    final double currentLog = log(rms.toDouble());
    if (maxLog <= minLog) return 0;
    final double normalized =
        ((currentLog - minLog) / (maxLog - minLog)).clamp(0.0, 1.0);
    return (normalized * 100).toInt();
  }

  void _collectAndCalculateDisturbance(double halfSecondAvg) {
    if (_halfSecondAverages.length >= 10) {
      _halfSecondAverages.removeAt(0);
    }
    _halfSecondAverages.add(halfSecondAvg);

    setState(() {
      _disturbanceLevel = _calculateDisturbanceLevel();
    });

    // Check if the disturbance has crossed the threshold
    const double triggerLevel = 333.0;
    if (_isMonitoring && _disturbanceLevel > triggerLevel) {
      _triggerSoundPlayback();
    }
  }

  double _calculateDisturbanceLevel() {
    if (_halfSecondAverages.isEmpty) return 0;

    double weightedSum = 0;
    for (int i = 0; i < _halfSecondAverages.length; i++) {
      final weight = 0.5 + (i / 9.0) * 0.5;
      weightedSum += _halfSecondAverages[i] * weight;
    }

    final normalizedSlider = (_sensitivity - 1) / 99.0;
    const double minMultiplier = 1.2;
    const double maxMultiplier = 2.0;
    final sensitivityMultiplier =
        minMultiplier + (normalizedSlider * (maxMultiplier - minMultiplier));

    double finalScore = weightedSum * sensitivityMultiplier;

    const double maxWeightedSum = 750.0;
    double scaledScore =
        (finalScore / (maxWeightedSum * maxMultiplier)) * 550.0;

    return min(550, scaledScore);
  }

  Future<void> _startMonitoring() async {
    // ... (This function is unchanged)
  }

  void _stopMonitoring() {
    // ... (This function is unchanged, but now also stops the sound player correctly)
    _playbackTimer?.cancel();
    _fadeOutTimer?.cancel();
    _audioPlayer.stop();
    _audioState = AudioState.idle;
  }

  // --- NEW: Sound Playback State Machine ---
  void _triggerSoundPlayback() {
    // If the sound is off, start the ramp-up process.
    if (_audioState == AudioState.idle) {
      _startRampUp();
    }
    // If it's already playing or fading, the trigger just resets the fade-out timer.
    _resetFadeOutTimer();
  }

  void _startRampUp() async {
    if (_audioState != AudioState.idle) return; // Prevent multiple starts

    print("State: Ramping Up");
    _audioState = AudioState.rampingUp;

    try {
      await _audioPlayer.setAudioSource(WhiteNoiseSource(), preload: false);
      _audioPlayer.setVolume(0);
      _audioPlayer.play();

      _playbackTimer =
          Timer.periodic(const Duration(milliseconds: 100), (timer) {
        double currentVolume = _audioPlayer.volume;
        double targetVolume = _oscillationVolume / 100.0;
        if (currentVolume < targetVolume) {
          _audioPlayer.setVolume(min(
              targetVolume, currentVolume + 0.02)); // Ramp up over ~5 seconds
        } else {
          timer.cancel();
          _startPlaying();
        }
      });
    } catch (e) {
      print("Error starting audio source: $e");
      _audioState = AudioState.idle;
    }
  }

  void _startPlaying() {
    print("State: Playing");
    _audioState = AudioState.playing;
    _resetFadeOutTimer();

    // Handle oscillation
    _playbackTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (_oscillationEnabled) {
        final double baseVolume = _oscillationVolume / 100.0;
        final double period = _oscillationPeriod;
        final double depth = 0.2; // 20% oscillation depth

        final double sine = sin(
            DateTime.now().millisecondsSinceEpoch / (1000 * period) * 2 * pi);
        final double newVolume = baseVolume + (sine * baseVolume * depth);

        _audioPlayer.setVolume(newVolume.clamp(0.0, 1.0));
      }
    });
  }

  void _resetFadeOutTimer() {
    _fadeOutTimer?.cancel();
    final int fadeOutDurationMs = (_playTime * 60 * 1000).toInt();
    _fadeOutTimer =
        Timer(Duration(milliseconds: fadeOutDurationMs), _startFadeOut);
  }

  void _startFadeOut() {
    if (_audioState == AudioState.fadingOut || _audioState == AudioState.idle)
      return;

    print("State: Fading Out");
    _audioState = AudioState.fadingOut;
    _playbackTimer?.cancel();
    _fadeOutTimer?.cancel();

    _playbackTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      double currentVolume = _audioPlayer.volume;
      if (currentVolume > 0.01) {
        _audioPlayer.setVolume(
            max(0, currentVolume - 0.02)); // Fade out over ~5 seconds
      } else {
        timer.cancel();
        _audioPlayer.stop();
        _audioState = AudioState.idle;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        // ... (The rest of your UI is unchanged from the last working version) ...
        );
  }

  // --- Helper widgets for building the UI are unchanged ---
}
