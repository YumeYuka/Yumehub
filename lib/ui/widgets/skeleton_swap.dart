import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// A null child means there is no usable content. During a same-source
/// refresh pass the current child; it stays mounted and interactive.
class SkeletonSwap extends StatefulWidget {
  const SkeletonSwap({
    super.key,
    required this.placeholder,
    required this.child,
    this.onPresented,
  });
  final Widget placeholder;
  final Widget? child;
  final VoidCallback? onPresented;

  @override
  State<SkeletonSwap> createState() => _SkeletonSwapState();
}

class _SkeletonSwapState extends State<SkeletonSwap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  final _fraction = ValueNotifier<double>(0);
  Duration? _shown, _ready;
  Animation<double>? _route;
  Timer? _delay;
  bool _reduced = false;
  Duration get _now => SchedulerBinding.instance.currentFrameTimeStamp;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this)
      // Suppress duplicate ticks while the two minimums overlap.
      ..addListener(() => _fraction.value = _progress.value)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          setState(() => _shown = null);
          widget.onPresented?.call();
        }
      });
    if (widget.child == null) {
      _shown = _now;
    } else {
      widget.onPresented?.call();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final modal = ModalRoute.of(context);
    final route = modal?.animation;
    if (route != _route) {
      _route?.removeStatusListener(_routeChanged);
      _route = route;
      _route?.addStatusListener(_routeChanged);
    }
    // The hero measurement frame exposes a completed proxy animation even
    // though the new route is still offstage. Wait for its real completion.
    if (modal?.offstage != true && _route?.status != AnimationStatus.forward) {
      _ready ??= _now;
    }
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) {
      _delay?.cancel();
      _progress.stop();
      if (_shown != null && widget.child != null) widget.onPresented?.call();
      _shown = widget.child == null ? _shown ?? _now : null;
    }
    _reveal();
  }

  void _routeChanged(AnimationStatus status) {
    if (status != AnimationStatus.completed || _ready != null) return;
    _ready = _now;
    _reveal();
  }

  @override
  void didUpdateWidget(SkeletonSwap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.child == null) == (oldWidget.child == null)) return;
    _delay?.cancel();
    if (widget.child != null) {
      _reveal();
      if (_shown == null) widget.onPresented?.call();
    } else {
      _progress.reset();
      if (_shown != null || _reduced) {
        _shown = _now;
      } else {
        _delay = Timer(const Duration(milliseconds: 120), () {
          // Timestamp on the frame that actually presents the placeholder.
          setState(() => _present = true);
        });
      }
    }
  }

  bool _present = false;
  void _reveal() {
    if (widget.child == null) return;
    _present = false;
    if (_reduced) _shown = null;
    if (_shown == null || _ready == null || _progress.isAnimating) return;
    final visible = _shown! + const Duration(milliseconds: 420);
    final entered = _ready! + const Duration(milliseconds: 220);
    final delay = (visible > entered ? visible : entered) - _now;
    _progress.animateWith(_RevealSpring(delay));
  }

  @override
  void dispose() {
    _delay?.cancel();
    _route?.removeStatusListener(_routeChanged);
    _progress.dispose();
    _fraction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_present) {
      _shown = _now;
      _present = false;
    }
    final body = widget.child;
    final placeholder = IgnorePointer(
      child: ExcludeSemantics(child: widget.placeholder),
    );
    if (body == null) {
      return Opacity(opacity: _shown == null ? 0 : 1, child: placeholder);
    }
    // Keep the same ancestry after the handoff. Disable filters and clipping
    // rather than moving the body (which would reset its scroll/state).
    return AnimatedBuilder(
      animation: _fraction,
      child: body,
      builder: (context, child) {
        final t = _shown == null ? 1.0 : _fraction.value;
        return ClipRect(
          clipBehavior: t == 1 ? Clip.none : Clip.hardEdge,
          child: _SwapStack(
            t,
            children: [
              IgnorePointer(
                ignoring: t == 0,
                child: Opacity(
                  opacity: t,
                  child: Transform.scale(
                    scale: .99 + .01 * t,
                    child: _blur(4 * (1 - t), child!),
                  ),
                ),
              ),
              if (t < 1)
                Opacity(opacity: 1 - t, child: _blur(3 * t, placeholder)),
            ],
          ),
        );
      },
    );
  }

  Widget _blur(double radius, Widget child) => ImageFiltered(
    enabled: radius > .5,
    imageFilter: ui.ImageFilter.blur(
      sigmaX: radius,
      sigmaY: radius,
      tileMode: ui.TileMode.decal,
    ),
    child: child,
  );
}

/// One ticker for the two overlapping minimums and the reveal. While the
/// simulation is at zero AnimationController does not need a separate timer.
class _RevealSpring extends Simulation {
  _RevealSpring(Duration delay)
    : _delay = delay.isNegative ? 0 : delay.inMicroseconds / 1e6,
      _spring = SpringSimulation(
        SpringDescription.withDampingRatio(
          mass: 1,
          stiffness: 220,
          ratio: 1.08,
        ),
        0,
        1,
        0,
        snapToEnd: true,
      );
  final SpringSimulation _spring;
  final double _delay;
  @override
  double x(double time) => time < _delay ? 0 : _spring.x(time - _delay);
  @override
  double dx(double time) => time < _delay ? 0 : _spring.dx(time - _delay);
  @override
  bool isDone(double time) => time >= _delay && _spring.isDone(time - _delay);
}

class _SwapStack extends Stack {
  const _SwapStack(this.progress, {required super.children})
    : super(
        alignment: Alignment.topLeft,
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
      );
  final double progress;
  @override
  RenderStack createRenderObject(BuildContext context) => _RenderSwap(progress);
  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderSwap renderObject,
  ) {
    renderObject.progress = progress;
  }
}

class _RenderSwap extends RenderStack {
  _RenderSwap(this._progress)
    : super(
        alignment: Alignment.topLeft,
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
      );
  double _progress;
  set progress(double value) {
    if (_progress == value) return;
    _progress = value;
    markNeedsLayout();
  }

  // Both children get their natural height, even in an unbounded sliver.
  // Only the enclosing clip changes; text is never reflowed to fit the gap.
  @override
  void performLayout() {
    super.performLayout();
    if (childCount != 2) return;
    final from = lastChild!.size.height, to = firstChild!.size.height;
    size = Size(
      size.width,
      _progress == 0
          ? from
          : (to - from).abs() > 320
          ? to
          : from + (to - from) * _progress,
    );
  }
}
