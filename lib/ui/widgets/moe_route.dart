import 'package:flutter/material.dart';

/// Moe's combined route entrance settles over 500 ms; input is enabled while
/// the slide is finishing, matching the native page-stack animation.
class MoePageRoute<T> extends MaterialPageRoute<T> {
  MoePageRoute({
    required super.builder,
    super.settings,
    super.requestFocus,
    super.maintainState,
    super.fullscreenDialog,
    super.allowSnapshotting,
    super.traversalEdgeBehavior,
  });

  @override
  Duration get transitionDuration => const Duration(milliseconds: 500);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 500);
}
