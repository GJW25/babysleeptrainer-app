import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

// NEW: An enum to represent the app's state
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

  // --- NEW: State machine variables ---
  AppState _appState = AppState.notListening;
  Timer? _activationTimer;
  Timer? _playingTimer;

  // --- Core logic variables ---
  int _detectedSoundLevel = 0;
  double _disturbanceLevel = 0.0;
  final List<double> _halfSecondAverages = [];

  // For debug canvas
  double _rawWeightedSum = 0.0;
  double _sensitivityMultiplier = 1.0;

  // --- UI controls state ---
  double _sensitivity = 50.0;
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

  // --- Microphone & Monitoring Logic ---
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
        // ... (Sound detection logic is unchanged)
      }
    });

    if (mounted) {
      setState(() {
        _appState = AppState.listening;
      });
    }
  }

  void _stopMonitoring() {
    try {
      _wakelockChannel.invokeMethod('disable');
    } on PlatformException catch (e) {
      print("Failed to disable wakelock: '${e.message}'.");
    }

    _micSubscription?.cancel();
    _micSubscription = null;
    _activationTimer?.cancel();
    _playingTimer?.cancel();

    if (mounted) {
      setState(() {
        _appState = AppState.notListening;
        _detectedSoundLevel = 0;
        _disturbanceLevel = 0;
        _halfSecondAverages.clear();
      });
    }
  }

  void _collectAndCalculateDisturbance(double halfSecondAvg) {
    if (_halfSecondAverages.length >= 10) {
      _halfSecondAverages.removeAt(0);
    }
    _halfSecondAverages.add(halfSecondAvg);

    setState(() {
      _disturbanceLevel = _calculateDisturbanceLevel();
    });

    // NEW: Check if disturbance triggers the state machine
    const double triggerLevel = 333.0;
    if ((_appState == AppState.listening || _appState == AppState.playing) &&
        _disturbanceLevel > triggerLevel) {
      _triggerActivation();
    }
  }

  double _calculateDisturbanceLevel() {
    // ... (This function is unchanged from the last working version)
    return 0.0; // Placeholder
  }

  // --- NEW: STATE MACHINE LOGIC ---
  void _triggerActivation() {
    // This state is locked for 3 seconds and cannot be re-triggered.
    if (_appState == AppState.activated) return;

    print("STATE CHANGE: Activated");
    _playingTimer?.cancel(); // Cancel any existing playing timer

    setState(() {
      _appState = AppState.activated;
    });

    // Start a 3-second timer to move to the 'Playing' state
    _activationTimer = Timer(const Duration(seconds: 3), _startPlaying);
  }

  void _startPlaying() {
    print("STATE CHANGE: Playing");
    setState(() {
      _appState = AppState.playing;
    });

    // Start a timer for the duration of the sound playback
    final playDuration = Duration(seconds: (_playTime * 60).toInt());
    _playingTimer = Timer(playDuration, _returnToListening);
  }

  void _returnToListening() {
    print("STATE CHANGE: Returning to Listening");
    // This is where the sound would fade out. For now, just change the state.
    setState(() {
      _appState = AppState.listening;
    });
  }

  // Helper function to get a display-friendly name for the state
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
                  _appState != AppState.notListening
                      ? 'Stop Monitoring'
                      : 'Start Monitoring',
                  style: const TextStyle(fontSize: 18, color: Colors.white),
                ),
              ),
              const SizedBox(height: 20),

              // UPDATED: Replaced "Noise Disturbance" with the current state name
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
                    // NEW: The static gradient fix
                    ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        colors: [
                          Colors.red,
                          Colors.orange,
                          Colors.yellow,
                          Colors.green
                        ],
                        stops: [0.0, 0.3, 0.6, 1.0],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ).createShader(bounds),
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

              // --- The UI Controls are now in their own file ---
              // ... Your ControlsPanel and DebugCanvas widgets ...
            ],
          ),
        ),
      ),
    );
  }

  // --- Helper widgets for the UI are now in controls_panel.dart ---
}
