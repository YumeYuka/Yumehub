import 'dart:collection';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Measures the cadence of rendered frames, without scheduling extra frames
/// while the app is idle or leaving a performance overlay over the controls.
class FrameMeter extends StatefulWidget {
  const FrameMeter({super.key});
  @override
  State<FrameMeter> createState() => _FrameMeterState();
}

class _FrameMeterState extends State<FrameMeter> {
  final _samples = Queue<int>();
  int _last = 0, _reported = 0;
  String _label = 'FPS —';
  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_record);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_record);
    super.dispose();
  }

  void _record(List<FrameTiming> batch) {
    if (!mounted) return;
    for (final frame in batch) {
      final t = frame.timestampInMicroseconds(FramePhase.vsyncStart);
      final delta = t - _last;
      _last = t;
      if (delta > 300000) {
        _samples.clear();
        _reported = t;
        continue;
      }
      if (delta <= 0) continue;
      _samples.add(delta);
      if (_samples.length > 240) _samples.removeFirst();
      if (t - _reported < 500000 || _samples.length < 3) continue;
      _reported = t;
      final samples = _samples.toList()..sort();
      final fps = 1000000 * samples.length / samples.reduce((a, b) => a + b);
      final low = 1000000 / samples[(samples.length * .99).ceil() - 1];
      final label = '${fps.round()} FPS · ${low.round()} 1% low';
      if (label != _label) setState(() => _label = label);
    }
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SafeArea(
      child: Align(
        alignment: Alignment.topRight,
        child: Container(
          margin: const EdgeInsets.only(right: 12),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.black87,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            _label,
            style: const TextStyle(
              inherit: false,
              fontSize: 11,
              color: Colors.white,
            ),
          ),
        ),
      ),
    ),
  );
}
