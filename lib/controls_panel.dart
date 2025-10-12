import 'package:flutter/material.dart';

class ControlsPanel extends StatelessWidget {
  final double sensitivity;
  final ValueChanged<double> onSensitivityChanged;
  final double playingVolume;
  final ValueChanged<double> onPlayingVolumeChanged;
  final double playTime;
  final ValueChanged<double> onPlayTimeChanged;
  final bool oscillationEnabled;
  final ValueChanged<bool> onOscillationEnabledChanged;
  final double oscillationVolume;
  final ValueChanged<double> onOscillationVolumeChanged;
  final double oscillationPeriod;
  final ValueChanged<double> onOscillationPeriodChanged;
  final bool screensaverEnabled;
  final ValueChanged<bool> onScreensaverEnabledChanged;

  const ControlsPanel({
    super.key,
    required this.sensitivity,
    required this.onSensitivityChanged,
    required this.playingVolume,
    required this.onPlayingVolumeChanged,
    required this.playTime,
    required this.onPlayTimeChanged,
    required this.oscillationEnabled,
    required this.onOscillationEnabledChanged,
    required this.oscillationVolume,
    required this.onOscillationVolumeChanged,
    required this.oscillationPeriod,
    required this.onOscillationPeriodChanged,
    required this.screensaverEnabled,
    required this.onScreensaverEnabledChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildControlSection(
          title: 'Settings',
          isOpen: true,
          children: [
            _buildSlider(
              label: 'Sensitivity',
              value: sensitivity,
              min: 1,
              max: 100,
              divisions: 99,
              displayValue: '${sensitivity.round()}%',
              onChanged: onSensitivityChanged,
            ),
            _buildSlider(
              label: 'Playing Volume',
              value: playingVolume,
              min: 0,
              max: 100,
              divisions: 20,
              displayValue: '${playingVolume.round()}%',
              onChanged: onPlayingVolumeChanged,
            ),
            _buildSlider(
              label: 'Playing Time',
              value: playTime,
              min: 0.5,
              max: 120,
              divisions: 239,
              displayValue: '${playTime.toStringAsFixed(1)} min',
              onChanged: onPlayTimeChanged,
            ),
          ],
        ),
        _buildControlSection(
          title: 'Oscillation Settings',
          children: [
            _buildSwitch(
                label: 'Enable Oscillation',
                value: oscillationEnabled,
                onChanged: onOscillationEnabledChanged),
            _buildSlider(
              label: 'Oscillation Volume',
              value: oscillationVolume,
              min: 0,
              max: 100,
              divisions: 20,
              displayValue: '${oscillationVolume.round()}%',
              onChanged: onOscillationVolumeChanged,
            ),
            _buildSlider(
              label: 'Oscillation Period',
              value: oscillationPeriod,
              min: 2,
              max: 20,
              divisions: 18,
              displayValue: '${oscillationPeriod.round()}s',
              onChanged: onOscillationPeriodChanged,
            ),
          ],
        ),
        _buildSwitch(
            label: 'Enable Screensaver',
            value: screensaverEnabled,
            onChanged: onScreensaverEnabledChanged),
      ],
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
