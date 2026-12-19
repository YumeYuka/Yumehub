import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Geometry spring from ToolbarMorph. AnimatedSize measures custom controls
/// and spacers during layout, without a second frame of post-layout reads.
class MoeToolbarGroup extends StatelessWidget {
  const MoeToolbarGroup({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedSize(
    alignment: AlignmentDirectional.centerEnd,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _Geometry.duration,
    curve: const _Geometry(),
    child: child,
  );
}

class _Geometry extends Curve {
  const _Geometry();
  static const duration = Duration(milliseconds: 720);
  static final _spring = SpringSimulation(
    SpringDescription.withDampingRatio(
      mass: 1,
      stiffness: math.pow(2 * math.pi / .416, 2).toDouble(),
      ratio: .75,
    ),
    0,
    1,
    0,
    snapToEnd: true,
  );
  @override
  double transformInternal(double t) =>
      _spring.x(duration.inMilliseconds * t / 1000);
}
