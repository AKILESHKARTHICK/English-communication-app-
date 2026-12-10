import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';

/// Animated 11-bar teal waveform matching the Stitch Speaking Practice design.
class LiveWaveform extends StatefulWidget {
  const LiveWaveform({
    super.key,
    required this.isRecording,
    required this.soundLevel,
  });

  final bool isRecording;

  /// Normalized mic amplitude `[0.0, 1.0]`.
  final double soundLevel;

  @override
  State<LiveWaveform> createState() => _LiveWaveformState();
}

class _LiveWaveformState extends State<LiveWaveform>
    with SingleTickerProviderStateMixin {
  static const List<double> _baseHeights = [
    22,
    36,
    46,
    30,
    54,
    34,
    48,
    26,
    42,
    30,
    22,
  ];
  static const List<double> _opacities = [
    0.40,
    0.70,
    1.00,
    0.80,
    1.00,
    0.70,
    1.00,
    0.60,
    1.00,
    0.70,
    0.40,
  ];

  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (widget.isRecording) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant LiveWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRecording && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.isRecording && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_baseHeights.length, (i) {
              final base = _baseHeights[i];
              double heightFactor = 0.45;
              if (widget.isRecording) {
                final phase = (_controller.value * 2 * math.pi) + (i * 0.55);
                final wave = 0.5 + 0.5 * math.sin(phase);
                final boost = 0.45 + (widget.soundLevel.clamp(0.0, 1.0) * 0.55);
                heightFactor = (0.35 + (wave * 0.65 * boost)).clamp(0.3, 1.0);
              }

              return Padding(
                padding: EdgeInsets.only(
                  right: i == _baseHeights.length - 1 ? 0 : 6,
                ),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 90),
                  width: 6,
                  height: base * heightFactor,
                  decoration: BoxDecoration(
                    color: AppColors.accentTeal.withValues(
                      alpha: _opacities[i],
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
