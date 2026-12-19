import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Moe AnimatedIcon: an independent spring on the incoming glyph, a short
/// expanding fade on the outgoing one. Color-only updates do not replay it.
class MoeAnimatedIcon extends StatelessWidget {
  const MoeAnimatedIcon(this.icon, {super.key, required this.size, this.color});
  final IconData icon;
  final double size;
  final Color? color;

  static final _spring = SpringSimulation(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 520, ratio: .62),
    .55,
    1,
    0,
    snapToEnd: true,
  );
  static const _duration = Duration(milliseconds: 600);

  static Widget _transition(Widget child, Animation<double> progress) =>
      AnimatedBuilder(
        animation: progress,
        child: child,
        builder: (context, glyph) {
          final t = progress.value;
          final outgoing = progress.status == AnimationStatus.reverse;
          final fade = Curves.fastOutSlowIn.transform(
            outgoing ? 1 - t : (3 * t).clamp(0.0, 1.0),
          );
          return Opacity(
            opacity: outgoing ? 1 - fade : fade,
            child: Transform.scale(
              scale: outgoing
                  ? 1 + .35 * fade
                  : t == 1
                  ? 1
                  : _spring.x(.6 * t),
              child: glyph,
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(icon, key: ValueKey(icon), size: size, color: color);
    if (MediaQuery.disableAnimationsOf(context)) return glyph;
    return AnimatedSwitcher(
      duration: _duration,
      reverseDuration: const Duration(milliseconds: 120),
      transitionBuilder: _transition,
      child: glyph,
    );
  }
}
