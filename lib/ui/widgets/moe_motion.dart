import 'dart:math' as math;
import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// NavigationTabMotion retargets the same spring, including on reversals.
void moeSpring(
  AnimationController controller,
  double target, {
  required bool reduced,
  double response = .40,
  double ratio = .85,
}) {
  if (reduced) {
    controller.value = target;
    return;
  }
  if (controller.value == target && !controller.isAnimating) return;
  final omega = 2 * math.pi / response;
  controller.animateWith(
    SpringSimulation(
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: omega * omega,
        ratio: ratio,
      ),
      controller.value,
      target,
      controller.velocity,
      snapToEnd: true,
    ),
  );
}
