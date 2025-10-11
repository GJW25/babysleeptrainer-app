import 'dart:async';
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
      title: 'Mic Test',
      theme: ThemeData.dark(useMaterial3: true),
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

  @override
  void dispose() {
    _stopMonitoring();
    super.dispose();
  }

  Future<void> _startMonitoring() async {
    final status = await Permission.microphone.request();
    if (status != PermissionStatus.granted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Microphone permission is required.')),
        );
      }
      return;
    }

    try {
      await _wakelockChannel.invokeMethod('enable');
    } on PlatformException catch (e) {
      print("Failed to enable wakelock: '${e.message}'.");
    }

    _micSubscription = _audioChannel.receiveBroadcastStream().listen((rms) {
      if (mounted) {
        final level = ((rms as double) * 2).clamp(0, 100).toInt();
        setState(() {
          _detectedSoundLevel = level;
        });
      }
    });

    if (mounted) {
      setState(() {
        _isMonitoring = true;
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
    if (mounted) {
      setState(() {
        _isMonitoring = false;
        _detectedSoundLevel = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF212121),
      appBar: AppBar(
        title: const Text('Microphone Test'),
        backgroundColor: const Color(0xFF333333),
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              '$_detectedSoundLevel',
              style: const TextStyle(
                  fontSize: 80,
                  fontWeight: FontWeight.bold,
                  color: Colors.white),
            ),
            const Text(
              'Detected Sound Level',
              style: TextStyle(fontSize: 16, color: Colors.grey),
            ),
            const SizedBox(height: 40),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    _isMonitoring ? Colors.red.shade700 : Colors.teal.shade700,
                padding:
                    const EdgeInsets.symmetric(horizontal: 40, vertical: 15),
              ),
              onPressed: _isMonitoring ? _stopMonitoring : _startMonitoring,
              child: Text(
                _isMonitoring ? 'Stop Monitoring' : 'Start Monitoring',
                style: const TextStyle(fontSize: 18, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
