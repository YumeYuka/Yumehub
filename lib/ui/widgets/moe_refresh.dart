import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'moe_motion.dart';

/// Consume top-edge travel as overscroll notifications on both platforms.
/// Keep the platform's ballistic behavior and bottom-edge physics.
class MoeRefreshPhysics extends AlwaysScrollableScrollPhysics {
  const MoeRefreshPhysics({super.parent});
  @override
  MoeRefreshPhysics applyTo(ScrollPhysics? ancestor) =>
      MoeRefreshPhysics(parent: buildParent(ancestor));
  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (value < position.minScrollExtent && value < position.pixels) {
      return value - math.min(position.minScrollExtent, position.pixels);
    }
    return super.applyBoundaryConditions(position, value);
  }
}

/// Glasmio's pull gesture: reveal 56 logical pixels, trigger on release,
/// and keep the current list mounted while its data is revalidated.
class MoeRefresh extends StatefulWidget {
  const MoeRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.inline = false,
  });
  final RefreshCallback onRefresh;
  final Widget child;

  /// When true, place a [MoeRefreshSpace] after the pinned sliver header.
  final bool inline;
  @override
  State<MoeRefresh> createState() => _MoeRefreshState();
}

class _MoeRefreshState extends State<MoeRefresh> with TickerProviderStateMixin {
  static const _extent = 56.0;
  late final AnimationController _height, _exit;
  double _pull = 0, _speed = 0;
  bool _refreshing = false, _reduced = false;

  @override
  void initState() {
    super.initState();
    _height = AnimationController.unbounded(vsync: this);
    _exit = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced && _height.isAnimating) {
      _height.value = _refreshing && !_exit.isAnimating ? _extent : 0;
    }
  }

  @override
  void dispose() {
    _height.dispose();
    _exit.dispose();
    super.dispose();
  }

  void _follow(double distance) {
    _pull = distance.clamp(0.0, _extent * 6);
    final amount = _pull * .5;
    final over = math.max(0.0, amount / _extent - 1);
    _height.value = amount <= _extent
        ? amount
        : _extent * (1 + over - over * over * .25);
  }

  void _release({bool cancel = false}) {
    if (_pull == 0 || _refreshing) return;
    final armed = !cancel && _pull >= 2 * _extent;
    _pull = 0;
    moeSpring(_height, armed ? _extent : 0, reduced: _reduced, ratio: 1);
    if (armed) _refresh();
  }

  Future<void> _refresh() async {
    _exit.reset();
    setState(() => _refreshing = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        if (_reduced) {
          _height.value = 0;
        } else {
          _height.animateTo(
            0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
          );
          await _exit.forward();
        }
        if (mounted) setState(() => _refreshing = false);
      }
    }
  }

  bool _scroll(ScrollNotification n) {
    if (n.depth != 0 ||
        n.metrics.axisDirection != AxisDirection.down ||
        _refreshing) {
      return false;
    }
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _speed = 0;
    } else if (n is OverscrollNotification &&
        n.dragDetails != null &&
        n.overscroll < 0 &&
        n.metrics.extentBefore == 0) {
      _follow(_pull - n.overscroll);
    } else if (n is OverscrollNotification &&
        n.dragDetails != null &&
        n.overscroll > 0 &&
        _pull > 0) {
      // A short clamped list has no positive scroll offset on reversal.
      // It reports bottom overscroll instead of a ScrollUpdateNotification.
      _follow(_pull - n.overscroll);
    } else if (n is ScrollUpdateNotification && _pull > 0) {
      if (n.dragDetails == null) {
        _release();
      } else if (n.metrics.extentBefore > 0) {
        _release(cancel: true);
      }
    } else if (n is ScrollEndNotification) {
      _speed = (n.dragDetails?.primaryVelocity ?? 0).abs() / 1000;
      _release();
    }
    return false;
  }

  Widget _space() => AnimatedBuilder(
    animation: Listenable.merge([_height, _exit]),
    builder: (context, _) {
      final h = math.max(0.0, _height.value);
      if (h == 0) return const SizedBox.shrink();
      final leaving = _refreshing
          ? Curves.easeInOut.transform(_exit.value)
          : 0.0;
      return SizedBox(
        height: h,
        child: ClipRect(
          child: OverflowBox(
            minHeight: 26,
            maxHeight: 26,
            alignment: Alignment.center,
            child: Center(
              child: Opacity(
                opacity: _refreshing
                    ? (1 - leaving) * (h / 26).clamp(0.0, 1.0)
                    : Curves.easeInOut.transform((h / _extent).clamp(0.0, 1.0)),
                child: Transform.scale(
                  scale: 1 - .999 * leaving,
                  child: MoeProgressRing(
                    progress: _refreshing
                        ? null
                        : (h / _extent).clamp(0.0, 1.0),
                    stiffness: (_speed * 48.333333).clamp(5.0, 150.0),
                    exit: leaving,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => Listener(
    onPointerCancel: (_) => _release(cancel: true),
    child: NotificationListener<OverscrollIndicatorNotification>(
      onNotification: (n) {
        if (n.depth == 0 && n.leading) n.disallowIndicator();
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: _scroll,
        child: widget.inline
            ? _InlineRefresh(space: _space(), child: widget.child)
            : ClipRect(
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    AnimatedBuilder(
                      animation: _height,
                      child: widget.child,
                      builder: (_, child) => Transform.translate(
                        offset: Offset(0, math.max(0.0, _height.value)),
                        child: child,
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: IgnorePointer(child: _space()),
                    ),
                  ],
                ),
              ),
      ),
    ),
  );
}

class _InlineRefresh extends InheritedWidget {
  const _InlineRefresh({required this.space, required super.child});
  final Widget space;
  @override
  bool updateShouldNotify(_InlineRefresh oldWidget) => space != oldWidget.space;
}

class MoeRefreshSpace extends StatelessWidget {
  const MoeRefreshSpace({super.key});
  @override
  Widget build(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InlineRefresh>()?.space ??
      const SizedBox.shrink();
}

/// Eight native-painted spokes, without a Material disc or shadow. Only the
/// ring repaints while the request is pending. One full turn per second.
class MoeProgressRing extends StatefulWidget {
  const MoeProgressRing({
    super.key,
    this.size = 26,
    this.color,
    this.semanticsLabel,
    this.progress,
    this.stiffness = 0,
    this.exit = 0,
  });
  final double size, stiffness, exit;
  final Color? color;
  final String? semanticsLabel;
  final double? progress;
  @override
  State<MoeProgressRing> createState() => _MoeProgressRingState();
}

class _MoeProgressRingState extends State<MoeProgressRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;
  bool _reduced = false;
  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(MoeProgressRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.progress == null && !_reduced && widget.exit == 0) {
      if (!_spin.isAnimating) _spin.repeat();
    } else if (_spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.progress == null
        ? widget.semanticsLabel ??
              MaterialLocalizations.of(context).refreshIndicatorSemanticLabel
        : null,
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _Spokes(
          _spin,
          widget.color ?? Theme.of(context).colorScheme.onSurface,
          widget.progress,
          _reduced ? 0 : widget.stiffness,
          widget.exit,
        ),
      ),
    ),
  );
}

class _Spokes extends CustomPainter {
  _Spokes(this.clock, this.color, this.progress, this.stiffness, this.exit)
    : super(repaint: clock);
  final AnimationController clock;
  final Color color;
  final double? progress;
  final double stiffness, exit;
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final time = (clock.lastElapsedDuration?.inMicroseconds ?? 0) / 1e6;
    final x = math.sqrt(stiffness) * time;
    final pop = stiffness == 0 || time >= 4 ? 1.0 : 1 - (1 + x) * math.exp(-x);
    final shade = Curves.easeInOut.transform(progress ?? 1);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = r * .23;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    if (progress == null) {
      canvas.rotate(
        (math.pi - .01) * (pop + exit) +
            (8 * clock.value).floor() * math.pi / 4,
      );
    }
    for (var i = 0; i < 8; i++) {
      final alpha = progress == null
          ? 1 - pop * (1 - i * .08)
          : math.max(0.0, 1 - i * (1 - shade));
      paint.color = color.withValues(alpha: alpha);
      canvas.drawLine(Offset(0, -r * .48), Offset(0, -r * .87), paint);
      canvas.rotate(math.pi / 4);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Spokes old) =>
      old.color != color ||
      old.progress != progress ||
      old.stiffness != stiffness ||
      old.exit != exit ||
      old.clock != clock;
}
