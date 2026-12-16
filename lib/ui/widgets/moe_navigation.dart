import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'moe_motion.dart';
import 'moe_scaffold.dart';

/// Both controls stay in their expanded slots as their glass surfaces shrink.
class MoeNavigation extends StatefulWidget {
  const MoeNavigation({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    required this.compact,
    required this.onExpand,
    required this.avatar,
    required this.profileLabel,
    required this.onProfile,
  }) : assert(tabs.length > 1 && selected >= 0 && selected < tabs.length);

  final List<(IconData, String)> tabs;
  final int selected;
  final ValueChanged<int> onSelected;
  final bool compact;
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
  late final _fold = AnimationController.unbounded(vsync: this, value: _target);
  late final _selection = AnimationController.unbounded(
    vsync: this,
    value: widget.selected.toDouble(),
  );
  late final _motion = Listenable.merge([_fold, _selection]);
  bool _reduced = false;
  double? _dragStart;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) {
      _fold.value = _target;
      _selection.value = widget.selected.toDouble();
    }
  }

  @override
  void didUpdateWidget(MoeNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.compact != widget.compact) {
      _dragStart = null;
      moeSpring(_fold, _target, reduced: _reduced, response: .30, ratio: .80);
      _settle();
    } else if (oldWidget.selected != widget.selected) {
      _settle();
    }
  }

  void _settle() =>
      moeSpring(_selection, widget.selected.toDouble(), reduced: _reduced);

  void _cancelDrag() {
    if (_dragStart == null) return;
    _dragStart = null;
    _settle();
  }

  @override
  void dispose() {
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
            final position = _selection.value;
            int indexAt(double x) {
              final logicalX = rtl ? width - x : x;
              return ((logicalX - _inset) / step).floor().clamp(
                0,
                widget.tabs.length - 1,
              );
            }

            Widget item(int i) {
              final selected = i == widget.selected;
              final center = lerpDouble(
                _inset + step * (i + .5),
                width / 2,
                p,
              )!;
              final tint = selected ? accent : ink;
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
                        child: Icon(widget.tabs[i].$1, size: 28, color: tint),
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

            return Stack(
              clipBehavior: Clip.none,
              children: [
                PositionedDirectional(
                  start: _offset * raw,
                  top: (_slot - side) / 2,
                  width: width,
                  height: side,
                  child: MoeGlass(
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
                                child: DecoratedBox(
                                  key: const ValueKey('moe-tab-indicator'),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(25),
                                    color: ink.withValues(alpha: .10 * opacity),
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
                            onPointerCancel: (_) => _cancelDrag(),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              excludeFromSemantics: true,
                              onTapUp: (event) => widget.onSelected(
                                indexAt(event.localPosition.dx),
                              ),
                              onHorizontalDragStart: (event) =>
                                  _dragStart = event.localPosition.dx,
                              onHorizontalDragUpdate: (event) {
                                if (_dragStart == null) return;
                                final dx =
                                    (event.localPosition.dx - _dragStart!) *
                                    (rtl ? -1 : 1);
                                _selection.value = (widget.selected + dx / step)
                                    .clamp(0.0, widget.tabs.length - 1.0);
                              },
                              onHorizontalDragCancel: _cancelDrag,
                              onHorizontalDragEnd: (_) {
                                if (_dragStart == null) return;
                                _dragStart = null;
                                final index = positionForRelease();
                                if (index == widget.selected) {
                                  _settle();
                                } else {
                                  widget.onSelected(index);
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
                                    for (int i = 0; i < widget.tabs.length; i++)
                                      Expanded(
                                        child: Semantics(
                                          container: true,
                                          button: true,
                                          selected: i == widget.selected,
                                          label: widget.tabs[i].$2,
                                          onTap: () => widget.onSelected(i),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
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
            );
          },
        );
      },
    ),
  );

  int positionForRelease() =>
      _selection.value.round().clamp(0, widget.tabs.length - 1);
}
