import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'moe_motion.dart';
import 'moe_tab_motion.dart';
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'moe_scaffold.dart';

/// Both controls stay in their expanded slots as their glass surfaces shrink.
class MoeNavigation extends StatefulWidget {
  const MoeNavigation({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    required this.compact,
    this.hint,
    required this.onExpand,
    required this.avatar,
    required this.profileLabel,
    required this.onProfile,
  }) : assert(tabs.length > 1 && selected >= 0 && selected < tabs.length);

  final List<(IconData, String)> tabs;
  final int selected;
  final ValueChanged<int> onSelected;
  final bool compact;
  final ValueNotifier<NavigationHint>? hint;
  final VoidCallback onExpand, onProfile;
  final Widget avatar;
  final String profileLabel;

  @override
  State<MoeNavigation> createState() => _MoeNavigationState();
}

class _MoeNavigationState extends State<MoeNavigation>
    with TickerProviderStateMixin {
  static const _slot = 58.0, _small = 44.0, _gap = 8.0, _inset = 4.0;
  static const _offset = (_slot - _small) / 2;
  double get _target => widget.compact ? 1 : 0;
  late final AnimationController _fold, _hint;
  late final MoeTabMotion _selection;
  late final Listenable _motion;
  bool _reduced = false;
  int? _pointer;
  Offset _down = Offset.zero;
  double _anchor = 0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _fold = AnimationController.unbounded(vsync: this, value: _target);
    _hint = AnimationController.unbounded(
      vsync: this,
      value: widget.hint?.value.progress ?? 0,
    );
    _selection = MoeTabMotion(this, widget.selected);
    _motion = Listenable.merge([_fold, _selection, _hint]);
    widget.hint?.addListener(_onHint);
  }

  void _onHint() {
    final hint = widget.hint?.value;
    final progress = hint?.progress ?? 0.0;
    moeSpring(
      _hint,
      progress,
      reduced: _reduced,
      ratio: .80,
      response: progress == 0
          ? .30
          : hint!.tracking
          ? .10
          : .50,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) {
      _fold.value = _target;
      _onHint();
      _settle();
    }
  }

  @override
  void didUpdateWidget(MoeNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hint != oldWidget.hint) {
      oldWidget.hint?.removeListener(_onHint);
      widget.hint?.addListener(_onHint);
      _onHint();
    }
    if (oldWidget.compact != widget.compact) {
      _cancelDrag();
      moeSpring(_fold, _target, reduced: _reduced, response: .30, ratio: .80);
      _settle();
    } else if (oldWidget.selected != widget.selected ||
        oldWidget.tabs.length != widget.tabs.length) {
      _cancelDrag();
      _settle();
    }
  }

  void _settle() =>
      _selection.move(widget.selected.toDouble(), reduced: _reduced);

  void _cancelDrag() {
    if (_pointer == null) return;
    _pointer = null;
    _selection.release();
    _settle();
  }

  void _commit(int i) {
    _pointer = null;
    _selection.move(i.toDouble(), reduced: _reduced);
    _selection.release();
    if (i == widget.selected) return;
    widget.onSelected(i);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pointer == null && i != widget.selected) _settle();
    });
  }

  @override
  void dispose() {
    widget.hint?.removeListener(_onHint);
    _hint.dispose();
    _fold.dispose();
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _slot,
    child: LayoutBuilder(
      builder: (context, box) {
        final span = math.max(_small, box.maxWidth - _slot - _gap);
        final step = (span - 2 * _inset) / widget.tabs.length;
        _selection.step = step;
        final rtl = Directionality.of(context) == TextDirection.rtl;
        final colors = Theme.of(context).colorScheme;
        final accent = colors.primary;
        final ink = colors.onSurface;
        return AnimatedBuilder(
          animation: _motion,
          child: Semantics(
            button: true,
            label: widget.profileLabel,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: widget.onProfile,
              child: Center(
                child: SizedBox.square(dimension: 30, child: widget.avatar),
              ),
            ),
          ),
          builder: (context, avatar) {
            final raw = _fold.value;
            final p = raw.clamp(0.0, 1.0);
            final opacity = 1 - p;
            final folding = widget.compact || p > 0;
            final width = math.max(1.0, lerpDouble(span, _small, raw)!);
            final side = lerpDouble(_slot, _small, raw)!;
            final profileSide = lerpDouble(_slot, _small, p)!;
            final position = _selection.position;
            final lift = _selection.lift * opacity;
            double logical(double x) => ((rtl ? width - x : x) - _inset) / step;
            int indexAt(double x) {
              return logical(x).floor().clamp(0, widget.tabs.length - 1);
            }

            Widget item(int i) {
              final selected = i == widget.selected;
              final center = lerpDouble(
                _inset + step * (i + .5),
                width / 2,
                p,
              )!;
              final coverage = (1 - (position - i).abs()).clamp(0.0, 1.0);
              final tint = Color.lerp(
                ink,
                accent,
                lerpDouble(selected ? 1 : 0, coverage, lift)!,
              )!;
              final label = widget.tabs[i].$2;
              return PositionedDirectional(
                start: center - step / 2,
                width: step,
                top: 0,
                bottom: 0,
                child: Opacity(
                  opacity: selected ? 1 : opacity,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.translate(
                        offset: Offset(0, -4.5 * opacity),
                        child: Transform.scale(
                          scale: 1 + .16 * lift * coverage,
                          child: Icon(widget.tabs[i].$1, size: 28, color: tint),
                        ),
                      ),
                      Transform.translate(
                        offset: Offset(0, 15.5 * opacity),
                        child: Opacity(
                          opacity: selected ? opacity : 1,
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tint,
                              fontSize: 10,
                              height: 1.2,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return Transform.scale(
              key: const ValueKey('moe-scroll-hint'),
              scale: 1 - .05 * _hint.value,
              transformHitTests: false,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  PositionedDirectional(
                    start: _offset * raw,
                    top: (_slot - side) / 2,
                    width: width,
                    height: side,
                    child: Transform.scale(
                      key: const ValueKey('moe-platter-lift'),
                      scale:
                          1 +
                          (span < 120 ? 16 : 16 - 12 * 14 / 116) * lift / span,
                      transformHitTests: false,
                      child: MoeGlass(
                        contact: lift == 0
                            ? null
                            : Offset(
                                _down.dx +
                                    (rtl ? -1 : 1) *
                                        (position - indexAt(_down.dx)) *
                                        step,
                                _down.dy,
                              ),
                        pressure: lift,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ExcludeSemantics(
                              child: Stack(
                                children: [
                                  PositionedDirectional(
                                    start: _inset + step * position * opacity,
                                    width: math.min(
                                      step,
                                      math.max(0, width - 2 * _inset),
                                    ),
                                    top: _inset,
                                    bottom: _inset,
                                    child: Transform.translate(
                                      offset: Offset(
                                        (rtl ? -1 : 1) * _selection.drift,
                                        0,
                                      ),
                                      child: Transform.scale(
                                        scaleX:
                                            _selection.scaleX *
                                            (1 + 8 * lift / step),
                                        scaleY:
                                            _selection.scaleY *
                                            (1 + .12 * lift),
                                        child: DecoratedBox(
                                          key: const ValueKey(
                                            'moe-tab-indicator',
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              25,
                                            ),
                                            color:
                                                (colors.brightness ==
                                                            Brightness.dark
                                                        ? Colors.white
                                                        : Colors.black)
                                                    .withValues(
                                                      alpha:
                                                          (.10 - .045 * lift) *
                                                          opacity,
                                                    ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  for (var i = 0; i < widget.tabs.length; i++)
                                    if (i != widget.selected && opacity > 0)
                                      item(i),
                                  item(widget.selected),
                                ],
                              ),
                            ),
                            if (folding)
                              Semantics(
                                button: true,
                                label: widget.tabs[widget.selected].$2,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: widget.onExpand,
                                ),
                              )
                            else
                              Listener(
                                behavior: HitTestBehavior.opaque,
                                onPointerDown: (e) {
                                  if (_pointer != null || e.buttons != 1) {
                                    return;
                                  }
                                  _pointer = e.pointer;
                                  _dragging = false;
                                  _down = e.localPosition;
                                  final i = indexAt(_down.dx);
                                  _anchor = (logical(_down.dx) - i).clamp(
                                    0.0,
                                    1.0,
                                  );
                                  if (!_reduced) _selection.press();
                                  _selection.move(
                                    i.toDouble(),
                                    reduced: _reduced,
                                  );
                                },
                                onPointerMove: (e) {
                                  if (_pointer != e.pointer) return;
                                  final delta = e.localPosition - _down;
                                  if (!_dragging) {
                                    if (delta.distance <= kTouchSlop) return;
                                    if (delta.dy.abs() > delta.dx.abs()) {
                                      return _cancelDrag();
                                    }
                                    _dragging = true;
                                  }
                                  _selection.move(
                                    (logical(e.localPosition.dx) - _anchor)
                                        .clamp(0.0, widget.tabs.length - 1.0),
                                    reduced: _reduced,
                                    tracking: true,
                                  );
                                },
                                onPointerCancel: (e) {
                                  if (e.pointer == _pointer) _cancelDrag();
                                },
                                onPointerUp: (e) {
                                  if (_pointer == e.pointer) {
                                    _commit(indexAt(e.localPosition.dx));
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: _inset,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (
                                        int i = 0;
                                        i < widget.tabs.length;
                                        i++
                                      )
                                        Expanded(
                                          child: Semantics(
                                            container: true,
                                            button: true,
                                            selected: i == widget.selected,
                                            label: widget.tabs[i].$2,
                                            onTap: () => _commit(i),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    end: _offset * p,
                    top: _offset * p,
                    width: profileSide,
                    height: profileSide,
                    child: MoeGlass(child: avatar!),
                  ),
                ],
              ),
            );
          },
        );
      },
    ),
  );
}
