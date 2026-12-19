import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'moe_motion.dart';

/// Stationary hit targets. Only the selected segment can start a preview drag.
class MoeSegmented<T extends Object> extends ConsumerStatefulWidget {
  const MoeSegmented({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.height = 32,
  }) : assert(height > 4);

  final Map<T, String> items;
  final T selected;
  final ValueChanged<T>? onSelected;
  final double height;

  @override
  ConsumerState<MoeSegmented<T>> createState() => _MoeSegmentedState<T>();
}

class _MoeSegmentedState<T extends Object>
    extends ConsumerState<MoeSegmented<T>>
    with SingleTickerProviderStateMixin {
  int get _index => widget.items.keys.toList().indexOf(widget.selected);
  late final AnimationController _position;

  @override
  void initState() {
    super.initState();
    // A prebuilt PageView page can be disposed before LayoutBuilder runs.
    _position = AnimationController.unbounded(
      vsync: this,
      value: _index.toDouble(),
    );
  }

  bool _reduced = false;
  int? _pressed;
  double? _anchor;
  int? _preview;

  void _settle() => moeSpring(_position, _index.toDouble(), reduced: _reduced);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) _settle();
  }

  @override
  void didUpdateWidget(MoeSegmented<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onSelected == null ||
        oldWidget.items.length != widget.items.length ||
        oldWidget.selected != widget.selected ||
        oldWidget.items.keys.toList().indexOf(oldWidget.selected) != _index) {
      _pressed = _preview = null;
      _anchor = null;
      _settle();
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _end({required bool commit}) {
    if (_anchor == null) return;
    final target = _preview;
    _anchor = null;
    _preview = null;
    if (commit && target != null && target != _index) {
      widget.onSelected?.call(widget.items.keys.elementAt(target));
    }
    // A rejected change must settle back to the caller's confirmed selection.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _anchor == null) _settle();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    assert(widget.items.containsKey(widget.selected));
    final dark = Theme.of(context).brightness == Brightness.dark;
    final solid = ref.watch(
      appPreferencesProvider.select((p) => p.reduceTransparency),
    );
    final tint = dark ? const Color(0x1fffffff) : const Color(0x1f767680);
    final track = solid
        ? Color.alphaBlend(tint, YumehubColors.elevatedBackground(dark))
        : tint;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final enabled = widget.onSelected != null;
    final count = widget.items.length;
    final selected = _index;
    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final step = box.maxWidth / count;
          double logical(Offset p) => (rtl ? box.maxWidth - p.dx : p.dx) / step;
          int indexAt(Offset p) => logical(p).floor().clamp(0, count - 1);
          return Opacity(
            opacity: enabled ? 1 : .45,
            // Flutter can deliver DragEnd after an accepted drag is cancelled.
            child: Listener(
              onPointerCancel: (_) => _end(commit: false),
              child: GestureDetector(
                excludeFromSemantics: true,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragStart: !enabled
                    ? null
                    : (d) {
                        if (indexAt(d.localPosition) != selected) return;
                        _anchor = (logical(d.localPosition) - _position.value)
                            .clamp(0.0, 1.0);
                      },
                onHorizontalDragUpdate: !enabled
                    ? null
                    : (d) {
                        if (_anchor == null) return;
                        _preview = indexAt(d.localPosition);
                        moeSpring(
                          _position,
                          (logical(d.localPosition) - _anchor!).clamp(
                            0.0,
                            count - 1.0,
                          ),
                          response: .20,
                          reduced: _reduced,
                        );
                      },
                onHorizontalDragCancel: () => _end(commit: false),
                onHorizontalDragEnd: (_) => _end(commit: true),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: track,
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      PositionedDirectional(
                        start: 2,
                        top: 2,
                        bottom: 2,
                        width: (step - 4).clamp(0, step),
                        child: AnimatedBuilder(
                          animation: _position,
                          child: DecoratedBox(
                            key: const ValueKey('moe-segment-indicator'),
                            decoration: ShapeDecoration(
                              shape: const StadiumBorder(),
                              color: dark
                                  ? const Color(0xff636366)
                                  : Colors.white,
                            ),
                          ),
                          builder: (context, child) => Transform.translate(
                            offset: Offset(
                              (rtl ? -step : step) * _position.value,
                              0,
                            ),
                            child: child,
                          ),
                        ),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, entry) in widget.items.entries.indexed)
                            Expanded(
                              child: Semantics(
                                selected: selected == i,
                                enabled: enabled,
                                inMutuallyExclusiveGroup: true,
                                button: true,
                                child: InkWell(
                                  splashFactory: NoSplash.splashFactory,
                                  highlightColor: Colors.transparent,
                                  onHighlightChanged: (down) => setState(
                                    () => _pressed = down ? i : null,
                                  ),
                                  onTap: !enabled
                                      ? null
                                      : () =>
                                            widget.onSelected?.call(entry.key),
                                  child: Center(
                                    child: AnimatedDefaultTextStyle(
                                      duration: _reduced
                                          ? Duration.zero
                                          : Duration(
                                              milliseconds: _pressed == i
                                                  ? 60
                                                  : 140,
                                            ),
                                      curve: Curves.fastOutSlowIn,
                                      style: TextStyle(
                                        fontSize: 13,
                                        height: 15.513672 / 13,
                                        fontWeight: selected == i
                                            ? FontWeight.w500
                                            : FontWeight.w400,
                                        color: _pressed == i && selected != i
                                            ? YumehubColors.secondaryText(dark)
                                            : Theme.of(
                                                context,
                                              ).colorScheme.onSurface,
                                      ),
                                      child: Text(
                                        entry.value,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
