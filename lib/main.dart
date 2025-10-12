import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'controls_panel.dart';

enum AppState { notListening, listening, activated, playing }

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

class _MyHomePageState extends State<MyHomePage> {
  static const _audioChannel = EventChannel('com.babysleeptrainer/audio');
  static const _wakelockChannel =
      MethodChannel('com.babysleeptrainer/wakelock');
  StreamSubscription? _micSubscription;

  AppState _appState = AppState.notListening;
  Timer? _activationTimer;
  Timer? _playingTimer;

  int _detectedSoundLevel = 0;
  double _disturbanceLevel = 0.0;

  // --- State for new algorithm ---
  final List<int> _rawSamples = [];
  final List<double> _halfSecondAverages = [];

  // For debug canvas
  double _rawWeightedSum = 0.0;
  double _variableX = 0.1; // This is the 'x' you designed

  // --- UI Control State ---
  double _sensitivity = 50.0;
  double _playingVolume = 80.0;
  double _playTime = 10.0;
  bool _oscillationEnabled = true;
  double _oscillationVolume = 75.0;
  double _oscillationPeriod = 9.0;
  bool _screensaverEnabled = false;

  @override
  void dispose() {
    _stopMonitoring();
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

  Future<void> _startMonitoring() async {
    final status = await Permission.microphone.request();
    if (status != PermissionStatus.granted) {
      return;
    }

    try {
      await _wakelockChannel.invokeMethod('enable');
    } on PlatformException catch (e) {
      print("Failed to enable wakelock: '${e.message}'.");
    }

    _micSubscription = _audioChannel.receiveBroadcastStream().listen((rms) {
      if (mounted) {
        final rawRms = rms as double;
        final instantaneousLevel = _convertRmsToDisplayLevel(rawRms);

        // --- UPDATED: 0.5 Second Smoothing Logic ---
        _rawSamples.add(instantaneousLevel);
        if (_rawSamples.length >= 2) {
          final avg = _rawSamples.reduce((a, b) => a + b) / _rawSamples.length;
          _rawSamples.clear();

          setState(() {
            _detectedSoundLevel =
                avg.round(); // Update the display with the smoothed value
          });

          _collectAndCalculateDisturbance(avg);
        }
      }
    });

    if (mounted) setState(() => _appState = AppState.listening);
  }

  void _stopMonitoring() {
    try {
      _wakelockChannel.invokeMethod('disable');
    } on PlatformException catch (e) {
      print("Failed to disable wakelock: '${e.message}'.");
    }

    _micSubscription?.cancel();
    _activationTimer?.cancel();
    _playingTimer?.cancel();
    _micSubscription = null;
    _activationTimer = null;
    _playingTimer = null;

    if (mounted) {
      setState(() {
        _appState = AppState.notListening;
        _detectedSoundLevel = 0;
        _disturbanceLevel = 0;
        _rawSamples.clear();
        _halfSecondAverages.clear();
      });
    }
  }

  void _collectAndCalculateDisturbance(double halfSecondAvg) {
    if (_halfSecondAverages.length >= 10) {
      _halfSecondAverages.removeAt(0); // Remove the oldest
    }
    _halfSecondAverages.add(halfSecondAvg);

    setState(() {
      _disturbanceLevel = _calculateDisturbanceLevel();
    });

    const double triggerLevel = 333.0;
    if ((_appState == AppState.listening || _appState == AppState.playing) &&
        _disturbanceLevel > triggerLevel) {
      _triggerActivation();
    }
  }

  // --- NEW, DEFINITIVE DISTURBANCE ALGORITHM ---
  double _calculateDisturbanceLevel() {
    if (_halfSecondAverages.isEmpty) return 0;

    // 1. Calculate the variable 'x' based on the sensitivity slider
    final normalizedSlider =
        (_sensitivity - 1) / 99.0; // Slider 1-100 -> 0.0-1.0
    final double x =
        0.1 + (normalizedSlider * (0.6 - 0.1)); // Maps 0-1 to 0.1-0.6
    _variableX = x; // Store for debug canvas

    // 2. Calculate the raw "sum product" with the new linear decay
    double weightedSum = 0;
    for (int i = 0; i < _halfSecondAverages.length; i++) {
      // The weight now goes from 'x' (oldest) to '1' (newest)
      final weight = x + (i / 9.0) * (1.0 - x);
      weightedSum += _halfSecondAverages[i] * weight;
    }
    _rawWeightedSum = weightedSum; // Store for debug canvas

    // 3. Scale the result to our 0-550 range.
    // Theoretical max of weightedSum at x=0.6 is 800 (10 samples of 100 * avg weight of 0.8)
    const double theoreticalMaxSum = 800.0;
    const double maxDisturbanceScore = 550.0;
    double scaledScore =
        (weightedSum / theoreticalMaxSum) * maxDisturbanceScore;

    return min(maxDisturbanceScore, scaledScore);
  }

  void _triggerActivation() {
    if (_appState == AppState.activated) return;
    print("STATE CHANGE: Activated");
    _playingTimer?.cancel();
    setState(() => _appState = AppState.activated);
    _activationTimer = Timer(const Duration(seconds: 3), _startPlaying);
  }

  void _startPlaying() {
    print("STATE CHANGE: Playing");
    setState(() => _appState = AppState.playing);
    final playDuration = Duration(seconds: (_playTime * 60).toInt());
    _playingTimer = Timer(playDuration, _returnToListening);
  }

  void _returnToListening() {
    print("STATE CHANGE: Returning to Listening");
    setState(() => _appState = AppState.listening);
  }

  String _getAppStateName() {
    switch (_appState) {
      case AppState.notListening:
        return "Not Listening";
      case AppState.listening:
        return "Listening";
      case AppState.activated:
        return "Activated";
      case AppState.playing:
        return "Playing";
    }
  }

  @override
  Widget build(BuildContext context) {
    const double triggerLevel = 333.0;
    const double maxLevel = 550.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Baby Sleep Trainer', style: TextStyle(fontSize: 20)),
        centerTitle: true,
        backgroundColor: const Color(0xFF333333),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _appState != AppState.notListening
                    ? Colors.red.shade700
                    : const Color(0xFF00796B),
                padding:
                    const EdgeInsets.symmetric(horizontal: 40, vertical: 15),
                minimumSize: const Size.fromHeight(50),
              ),
              onPressed: _appState != AppState.notListening
                  ? _stopMonitoring
                  : _startMonitoring,
              child: Text(
                _appState != AppState.notListening ? 'Stop' : 'Start',
                style: const TextStyle(fontSize: 18, color: Colors.white),
              ),
            ),
            const SizedBox(height: 20),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Text(_getAppStateName(),
                        style: const TextStyle(
                            fontSize: 40,
                            color: Colors.white,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    Container(
                      width: 100,
                      height: 200,
                      decoration: BoxDecoration(
                        color: const Color(0xFF333333),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.shade700),
                      ),
                      child: Stack(
                        alignment: Alignment.bottomCenter,
                        children: [
                          ShaderMask(
                            shaderCallback: (Rect bounds) {
                              return const LinearGradient(
                                colors: [
                                  Colors.green,
                                  Colors.yellow,
                                  Colors.orange,
                                  Colors.red
                                ],
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                              ).createShader(
                                  Rect.fromLTRB(0, 0, bounds.width, 200));
                            },
                            blendMode: BlendMode.srcIn,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 250),
                              width: double.infinity,
                              height: (200 * (_disturbanceLevel / maxLevel))
                                  .clamp(0.0, 200.0),
                              color: Colors.white,
                            ),
                          ),
                          Positioned(
                            bottom: 200 * (triggerLevel / maxLevel),
                            child: Container(
                              width: 100,
                              height: 2,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Detected Sound: ${_detectedSoundLevel.toStringAsFixed(0)}',
                      style: const TextStyle(fontSize: 16, color: Colors.grey),
                    ),
                    const SizedBox(height: 30),
                    ControlsPanel(
                      sensitivity: _sensitivity,
                      onSensitivityChanged: (val) =>
                          setState(() => _sensitivity = val),
                      playingVolume: _playingVolume,
                      onPlayingVolumeChanged: (val) =>
                          setState(() => _playingVolume = val),
                      playTime: _playTime,
                      onPlayTimeChanged: (val) =>
                          setState(() => _playTime = val),
                      oscillationEnabled: _oscillationEnabled,
                      onOscillationEnabledChanged: (val) =>
                          setState(() => _oscillationEnabled = val),
                      oscillationVolume: _oscillationVolume,
                      onOscillationVolumeChanged: (val) =>
                          setState(() => _oscillationVolume = val),
                      oscillationPeriod: _oscillationPeriod,
                      onOscillationPeriodChanged: (val) =>
                          setState(() => _oscillationPeriod = val),
                      screensaverEnabled: _screensaverEnabled,
                      onScreensaverEnabledChanged: (val) =>
                          setState(() => _screensaverEnabled = val),
                    ),
                    const SizedBox(height: 20),
                    _buildDebugCanvas(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDebugCanvas() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: const Color(0xFF2a2a2a),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey.shade700)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Tuning Canvas',
              style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16)),
          const SizedBox(height: 10),
          Text(
              'Variable \'x\' (Oldest Weight): ${_variableX.toStringAsFixed(2)}',
              style: const TextStyle(color: Colors.white)),
          Text('Raw Weighted Sum: ${_rawWeightedSum.toStringAsFixed(2)}',
              style: const TextStyle(color: Colors.white)),
          const Divider(color: Colors.grey),
          Text(
              'Final Disturbance Score: ${_disturbanceLevel.toStringAsFixed(2)} / 550',
              style: const TextStyle(
                  color: Colors.orangeAccent, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
