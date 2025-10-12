import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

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

  bool _isMonitoring = false;
  int _detectedSoundLevel = 0;
  double _disturbanceLevel = 0.0;

  // Logic for disturbance calculation
  final List<int> _currentSecondSamples = [];
  final List<Map<String, dynamic>> _secondAverages = [];
  final int _disturbancePeriodInSeconds = 6; // Locked to 6 seconds

  // --- State for UI controls ---
  double _sensitivity = 10.0; // Default to a low sensitivity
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
        // --- NEW EXPONENTIAL SENSITIVITY CURVE ---
        final rawLevel = (rms as double) * 2;
        final normalizedSensitivity = _sensitivity / 100.0; // 0.0 to 1.0
        final curve = pow(
            normalizedSensitivity, 3); // Power of 3 for more low-end control
        final calibratedLevel = (rawLevel * curve).clamp(0, 100).toInt();

        setState(() {
          _detectedSoundLevel = calibratedLevel;
        });

        _collectAndAverageSamples(calibratedLevel);
      }
    });

    if (mounted) setState(() => _isMonitoring = true);
  }

  void _stopMonitoring() {
    try {
      _wakelockChannel.invokeMethod('disable');
    } on PlatformException catch (e) {
      print("Failed to disable wakelock: '${e.message}'.");
    }

    _micSubscription?.cancel();
    _micSubscription = null;
    if (mounted) {
      setState(() {
        _isMonitoring = false;
        _detectedSoundLevel = 0;
        _disturbanceLevel = 0;
        _currentSecondSamples.clear();
        _secondAverages.clear();
      });
    }
  }

  void _collectAndAverageSamples(int level) {
    _currentSecondSamples.add(level);
    // Our stream provides data every 250ms, so 4 samples = 1 second
    if (_currentSecondSamples.length >= 4) {
      final avg = _currentSecondSamples.reduce((a, b) => a + b) /
          _currentSecondSamples.length;
      final now = DateTime.now().millisecondsSinceEpoch;

      _secondAverages.add({'timestamp': now, 'level': avg});
      _currentSecondSamples.clear();

      // Prune old averages outside the disturbance period
      _secondAverages.removeWhere((record) =>
          record['timestamp'] < (now - (_disturbancePeriodInSeconds * 1000)));

      setState(() {
        _disturbanceLevel = _calculateDisturbanceLevel();
      });
    }
  }

  // --- NEW REWRITTEN DISTURBANCE ALGORITHM ---
  double _calculateDisturbanceLevel() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_secondAverages.isEmpty) return 0;

    double weightedSum = 0;

    for (final record in _secondAverages) {
      final age = now - record['timestamp']; // Age in milliseconds
      final ageRatio = (age / (_disturbancePeriodInSeconds * 1000))
          .clamp(0.0, 1.0); // 0.0 (newest) to 1.0 (oldest)

      // Linear discount from 100 (newest) down to 10 (oldest)
      final weight = 100.0 - (ageRatio * 90.0);

      weightedSum += (record['level'] as double) * weight;
    }

    // A tuning parameter. A lower value makes the algorithm more sensitive overall.
    const MAX_SCORE = 30000;

    double finalScore = (weightedSum / MAX_SCORE) * 100;
    return min(100, finalScore);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Baby Sleep Trainer'),
        backgroundColor: const Color(0xFF333333),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isMonitoring
                      ? Colors.red.shade700
                      : const Color(0xFF00796B),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 40, vertical: 15),
                  minimumSize: const Size.fromHeight(50),
                ),
                onPressed: _isMonitoring ? _stopMonitoring : _startMonitoring,
                child: Text(
                  _isMonitoring ? 'Stop Monitoring' : 'Start Monitoring',
                  style: const TextStyle(fontSize: 18, color: Colors.white),
                ),
              ),
              const SizedBox(height: 20),
              const Text('Noise Disturbance',
                  style: TextStyle(
                      fontSize: 20,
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
                    // NEW: Using AnimatedContainer for smooth transitions
                    AnimatedContainer(
                      duration:
                          const Duration(milliseconds: 250), // Animation speed
                      width: double.infinity,
                      height:
                          (200 * (_disturbanceLevel / 100)).clamp(0.0, 200.0),
                      color: const Color(0xFF00796B), // UPDATED: Bar color
                    ),
                    Positioned(
                      bottom: 200 * 0.66,
                      child: Container(
                        width: 100,
                        height: 2,
                        color: _isMonitoring
                            ? Colors.red.shade700
                            : const Color(0xFF00796B),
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
              _buildControlSection(
                title: 'Settings',
                isOpen: true,
                children: [
                  _buildSlider(
                    label: 'Sensitivity', // RENAMED
                    value: _sensitivity,
                    min: 1, max: 100,
                    divisions: 99,
                    displayValue: '${_sensitivity.round()}%',
                    onChanged: (val) => setState(() => _sensitivity = val),
                  ),
                  _buildSlider(
                    label: 'Playing Time',
                    value: _playTime,
                    min: 0.5, max: 120, // UPDATED
                    divisions: 239, // UPDATED
                    displayValue: '${_playTime.toStringAsFixed(1)} min',
                    onChanged: (val) => setState(() => _playTime = val),
                  ),
                ],
              ),
              _buildControlSection(
                title: 'Oscillation Settings',
                children: [
                  _buildSwitch(
                      label: 'Enable Oscillation',
                      value: _oscillationEnabled,
                      onChanged: (val) =>
                          setState(() => _oscillationEnabled = val)),
                  _buildSlider(
                    label: 'Oscillation Volume',
                    value: _oscillationVolume,
                    min: 0, max: 100,
                    divisions: 20, // UPDATED
                    displayValue: '${_oscillationVolume.round()}%',
                    onChanged: (val) =>
                        setState(() => _oscillationVolume = val),
                  ),
                  _buildSlider(
                    label: 'Oscillation Period',
                    value: _oscillationPeriod,
                    min: 2,
                    max: 20,
                    divisions: 18,
                    displayValue: '${_oscillationPeriod.round()}s',
                    onChanged: (val) =>
                        setState(() => _oscillationPeriod = val),
                  ),
                ],
              ),
              _buildSwitch(
                  label: 'Enable Screensaver',
                  value: _screensaverEnabled,
                  onChanged: (val) =>
                      setState(() => _screensaverEnabled = val)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControlSection(
      {required String title,
      required List<Widget> children,
      bool isOpen = false}) {
    return Card(
        color: const Color(0xFF333333),
        margin: const EdgeInsets.only(bottom: 15),
        child: ExpansionTile(
            title: Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 18)),
            initiallyExpanded: isOpen,
            childrenPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            children: children));
  }

  Widget _buildSlider(
      {required String label,
      required double value,
      required double min,
      required double max,
      int? divisions,
      required String displayValue,
      required ValueChanged<double> onChanged}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('$label: $displayValue',
          style: const TextStyle(color: Colors.white, fontSize: 16)),
      Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          label: value.round().toString(),
          onChanged: onChanged)
    ]);
  }

  Widget _buildSwitch(
      {required String label,
      required bool value,
      required ValueChanged<bool> onChanged}) {
    return Card(
        color: const Color(0xFF333333),
        margin: const EdgeInsets.only(bottom: 15),
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(label,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 16)),
                  Switch(value: value, onChanged: onChanged)
                ])));
  }
}
