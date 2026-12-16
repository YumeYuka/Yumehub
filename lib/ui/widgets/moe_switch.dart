import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Glasmio's 63 × 28 track, with a 37 × 24 thumb and 22 dp travel.
class MoeSwitch extends StatefulWidget {
  const MoeSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.activeTrackColor,
  });
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color activeTrackColor;

  @override
  State<MoeSwitch> createState() => _MoeSwitchState();
}

class _MoeSwitchState extends State<MoeSwitch>
    with SingleTickerProviderStateMixin {
  late final _position = AnimationController.unbounded(
    vsync: this,
    value: widget.value ? 1 : 0,
  );
  bool _reduced = false;
  bool _dragging = false;
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 600,
    ratio: .85,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) _position.value = widget.value ? 1 : 0;
  }

  @override
  void didUpdateWidget(MoeSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value || widget.onChanged == null) _settle();
  }

  void _settle() {
    final target = widget.value ? 1.0 : 0.0;
    if (_reduced || _position.value == target) {
      _position.value = target;
    } else {
      _position.animateWith(
        SpringSimulation(
          _spring,
          _position.value,
          target,
          _position.velocity,
          snapToEnd: true,
        ),
      );
    }
  }

  void _cancelDrag() {
    if (!_dragging) return;
    _dragging = false;
    _settle();
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final direction = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    final track = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF59595E)
        : const Color(0xFFC5C5C7);
    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      child: Listener(
        onPointerCancel: (_) => _cancelDrag(),
        child: GestureDetector(
          dragStartBehavior: DragStartBehavior.down,
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => widget.onChanged!(!widget.value) : null,
          onHorizontalDragStart: enabled
              ? (_) {
                  _dragging = true;
                  _position.stop();
                }
              : null,
          onHorizontalDragUpdate: enabled
              ? (details) {
                  _position.value =
                      (_position.value + direction * details.delta.dx / 22)
                          .clamp(0.0, 1.0);
                }
              : null,
          onHorizontalDragCancel: _cancelDrag,
          onHorizontalDragEnd: enabled
              ? (_) {
                  if (!_dragging) return;
                  _dragging = false;
                  final next = _position.value >= .5;
                  if (next != widget.value) widget.onChanged!(next);
                  // Read the controlled value after the parent's rebuild. A
                  // rejected update must also return to the original position.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_dragging) _settle();
                  });
                  WidgetsBinding.instance.scheduleFrame();
                }
              : null,
          child: SizedBox(
            width: 63,
            height: 44,
            child: Center(
              child: AnimatedBuilder(
                animation: _position,
                child: const DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: StadiumBorder(),
                    color: Colors.white,
                  ),
                  child: SizedBox(width: 37, height: 24),
                ),
                builder: (context, child) {
                  final progress = _position.value.clamp(0.0, 1.0);
                  final velocity = _position.velocity / 50;
                  return Transform.translate(
                    offset: Offset(2.0 * direction, 0),
                    child: Container(
                      width: 63,
                      height: 28,
                      alignment: AlignmentDirectional.centerStart,
                      decoration: ShapeDecoration(
                        shape: const StadiumBorder(),
                        color: Color.lerp(
                          track,
                          widget.activeTrackColor,
                          progress,
                        ),
                      ),
                      child: Transform.translate(
                        offset: Offset(direction * (2 + 22 * progress), 0),
                        child: Transform.scale(
                          scaleX: 1 / (1 - (velocity * .75).clamp(-.2, .2)),
                          scaleY: 1 - (velocity * .25).clamp(-.2, .2),
                          child: child,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
