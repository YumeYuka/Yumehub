import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'moe_scaffold.dart';

class MoeMenuEntry<T> {
  const MoeMenuEntry({
    required this.value,
    required this.title,
    this.icon,
    this.trailing,
    this.checked,
    this.enabled = true,
    this.destructive = false,
  });
  final T value;
  final String title;
  final Widget? icon, trailing;
  final bool? checked;
  final bool enabled, destructive;
}

class MoeMenuButton<T> extends StatefulWidget {
  const MoeMenuButton({
    super.key,
    required this.entries,
    required this.onSelected,
    required this.tooltip,
    this.icon = LucideIcons.ellipsis,
    this.child,
    this.belowAnchor = false,
  });
  final List<MoeMenuEntry<T>> entries;
  final ValueChanged<T> onSelected;
  final String tooltip;
  final IconData icon;
  final Widget? child;
  final bool belowAnchor;
  @override
  State<MoeMenuButton<T>> createState() => _MoeMenuButtonState<T>();
}

class _MoeMenuButtonState<T> extends State<MoeMenuButton<T>>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  final _rows = GlobalKey<_MenuRowsState<T>>();
  late final AnimationController _clock;
  @override
  void initState() {
    super.initState();
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
  }

  Offset? _start;
  bool _moved = false;
  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  Future<void> _open({bool immediate = false}) async {
    final result = await showMoeMenu<T>(
      context: context,
      entries: widget.entries,
      belowAnchor: widget.belowAnchor,
      immediate: immediate,
    );
    if (mounted && result != null) widget.onSelected(result);
  }

  // A Navigator push cancels the anchor's pointer. Keep the preview in this
  // route until release, then hand off a stationary hold to a modal menu.
  void _hold(LongPressStartDetails details) {
    if (widget.entries.isEmpty) return;
    _start = details.globalPosition;
    _moved = false;
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.value = 1;
    } else {
      _clock.forward(from: 0);
    }
    _portal.show();
  }

  void _cancel() {
    if (_start == null) return;
    _start = null;
    _clock.stop();
    _portal.hide();
  }

  void _end(LongPressEndDetails details) {
    if (_start == null) return;
    final entry = _moved
        ? _rows.currentState?.at(details.globalPosition)
        : null;
    _cancel();
    if (ModalRoute.isCurrentOf(context) == false) return;
    if (!_moved) {
      _open(immediate: true);
    } else if (entry != null) {
      widget.onSelected(entry.value);
    }
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: (context) {
      final source = this.context.findRenderObject() as RenderBox;
      return IgnorePointer(
        child: _menuPanel<T>(
          context,
          animation: _clock,
          source: source,
          initialAnchor: Rect.zero,
          entries: widget.entries,
          belowAnchor: widget.belowAnchor,
          reducedMotion: MediaQuery.disableAnimationsOf(context),
          rowsKey: _rows,
          onPick: (_) {},
        ),
      );
    },
    child: Listener(
      onPointerCancel: (_) => _cancel(),
      child: GestureDetector(
        onLongPressStart: _hold,
        onLongPressCancel: _cancel,
        onLongPressEnd: _end,
        onLongPressMoveUpdate: (d) {
          final origin = _start;
          if (origin == null) return;
          _moved = _moved || (d.globalPosition - origin).distance > 8;
          if (_moved) _rows.currentState?.highlight(d.globalPosition);
        },
        child: Tooltip(
          message: widget.tooltip,
          triggerMode: TooltipTriggerMode.manual,
          child: InkWell(
            onTap: () => _open(),
            customBorder: widget.child == null ? const CircleBorder() : null,
            child:
                widget.child ??
                SizedBox.square(
                  dimension: 44,
                  child: Icon(
                    widget.icon,
                    size: 22,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
          ),
        ),
      ),
    ),
  );
}

Future<T?> showMoeMenu<T>({
  required BuildContext context,
  required List<MoeMenuEntry<T>> entries,
  bool belowAnchor = false,
  bool immediate = false,
}) {
  if (entries.isEmpty) return Future.value();
  final navigator = Navigator.of(context);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final anchor = context.findRenderObject()! as RenderBox;
  final rect =
      anchor.localToGlobal(Offset.zero, ancestor: overlay) & anchor.size;
  return navigator.push<T>(
    _MoeMenuRoute<T>(
      anchor: rect,
      source: anchor,
      entries: entries,
      belowAnchor: belowAnchor,
      reducedMotion: immediate || MediaQuery.disableAnimationsOf(context),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      dismissLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    ),
  );
}

class _MoeMenuRoute<T> extends PopupRoute<T> {
  _MoeMenuRoute({
    required this.anchor,
    required this.source,
    required this.entries,
    required this.belowAnchor,
    required this.reducedMotion,
    required this.themes,
    required this.dismissLabel,
  });
  final Rect anchor;
  final RenderBox source;
  final List<MoeMenuEntry<T>> entries;
  final bool belowAnchor, reducedMotion;
  final CapturedThemes themes;
  final String dismissLabel;

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => dismissLabel;
  @override
  Duration get transitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 500);
  @override
  Duration get reverseTransitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 300);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return themes.wrap(
      _menuPanel<T>(
        context,
        animation: animation,
        source: source,
        initialAnchor: anchor,
        entries: entries,
        belowAnchor: belowAnchor,
        reducedMotion: reducedMotion,
        onPick: (entry) {
          if (isCurrent) navigator!.pop(entry.value);
        },
      ),
    );
  }
}

Widget _menuPanel<T>(
  BuildContext context, {
  required Animation<double> animation,
  required RenderBox source,
  required Rect initialAnchor,
  required List<MoeMenuEntry<T>> entries,
  required bool belowAnchor,
  required bool reducedMotion,
  required ValueChanged<MoeMenuEntry<T>> onPick,
  GlobalKey<_MenuRowsState<T>>? rowsKey,
}) => LayoutBuilder(
  builder: (context, constraints) {
    final media = MediaQuery.of(context);
    final safe = media.padding;
    final overlay = Overlay.of(context).context.findRenderObject();
    final anchor =
        source.attached &&
            source.hasSize &&
            overlay is RenderBox &&
            overlay.attached
        ? source.localToGlobal(Offset.zero, ancestor: overlay) & source.size
        : initialAnchor;
    final bottom =
        constraints.maxHeight - math.max(media.viewInsets.bottom, safe.bottom);
    final width = math
        .min(238.0, constraints.maxWidth - safe.left - safe.right - 24)
        .clamp(1.0, 238.0);
    final available = math.max(1.0, bottom - safe.top);
    final rowHeight = math.max(44.0, media.textScaler.scale(22) + 16);
    final height = math.min(available, entries.length * rowHeight + 20);
    final left = (anchor.right - (belowAnchor ? 0 : 16) - width).clamp(
      safe.left + 12,
      math.max(safe.left + 12, constraints.maxWidth - safe.right - width - 12),
    );
    final opensAbove =
        bottom - anchor.bottom < height &&
        anchor.top - safe.top > bottom - anchor.bottom;
    final requestedTop = opensAbove
        ? (belowAnchor ? anchor.top : anchor.bottom) - height
        : belowAnchor
        ? anchor.bottom
        : anchor.center.dy - 22;
    final top = requestedTop.clamp(
      safe.top,
      math.max(safe.top, bottom - height),
    );
    final pivot = Alignment(
      ((anchor.center.dx - left) / width * 2 - 1).clamp(-1, 1),
      opensAbove ? 1 : -1,
    );
    return Stack(
      children: [
        Positioned(
          left: left.toDouble(),
          top: top.toDouble(),
          width: width,
          height: height,
          child: AnimatedBuilder(
            animation: animation,
            child: Shortcuts(
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.arrowDown):
                    NextFocusIntent(),
                SingleActivator(LogicalKeyboardKey.arrowUp):
                    PreviousFocusIntent(),
              },
              child: FocusTraversalGroup(
                child: MoeGlass(
                  radius: 34,
                  surfaceColor: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF1C1C1E)
                      : const Color(0xFFF8F8FA),
                  shadow: BoxShadow(
                    color: Colors.black.withValues(alpha: .15),
                    blurRadius: 32,
                    offset: const Offset(0, 12),
                  ),
                  child: _MenuRows<T>(
                    key: rowsKey,
                    entries: entries,
                    height: rowHeight,
                    scrollable: height < entries.length * rowHeight + 20,
                    onPick: onPick,
                  ),
                ),
              ),
            ),
            builder: (context, child) {
              // One continuous spring for geometry, opacity and blur. Reversing
              // an unfinished open must not jump to the fully expanded frame.
              final value = animation.value;
              final progress = reducedMotion || value == 1
                  ? 1.0
                  : _spring.x(value * .5);
              final opacity = progress.clamp(0.0, 1.0);
              final blur = 8 * (1 - opacity);
              return IgnorePointer(
                ignoring:
                    opacity < .5 || animation.status == AnimationStatus.reverse,
                child: Opacity(
                  opacity: opacity,
                  child: Transform.scale(
                    scale: .2 + .8 * progress,
                    alignment: pivot,
                    child: ImageFiltered(
                      enabled: blur > .5,
                      imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                      child: child,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  },
);

final _spring = SpringSimulation(
  SpringDescription.withDampingRatio(mass: 1, stiffness: 438.64908, ratio: .8),
  0,
  1,
  0,
);

class _MenuRows<T> extends StatefulWidget {
  const _MenuRows({
    super.key,
    required this.entries,
    required this.height,
    required this.scrollable,
    required this.onPick,
  });
  final List<MoeMenuEntry<T>> entries;
  final double height;
  final bool scrollable;
  final ValueChanged<MoeMenuEntry<T>> onPick;
  @override
  State<_MenuRows<T>> createState() => _MenuRowsState<T>();
}

class _MenuRowsState<T> extends State<_MenuRows<T>> {
  final scroll = ScrollController();
  MoeMenuEntry<T>? active;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  MoeMenuEntry<T>? at(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize || !scroll.hasClients) {
      return null;
    }
    final p = box.globalToLocal(global);
    if (p.dx < 10 ||
        p.dx > box.size.width - 10 ||
        p.dy < 0 ||
        p.dy >= box.size.height) {
      return null;
    }
    final i = ((p.dy + scroll.offset - 10) / widget.height).floor();
    if (i < 0 || i >= widget.entries.length || !widget.entries[i].enabled) {
      return null;
    }
    return widget.entries[i];
  }

  void highlight(Offset global) {
    final entry = at(global);
    if (active != entry) setState(() => active = entry);
  }

  void clear() {
    if (active != null) setState(() => active = null);
  }

  void finish(Offset global) {
    final entry = at(global);
    clear();
    if (entry != null) widget.onPick(entry);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    excludeFromSemantics: true,
    onPanUpdate: widget.scrollable ? null : (d) => highlight(d.globalPosition),
    onPanEnd: widget.scrollable ? null : (d) => finish(d.globalPosition),
    onPanCancel: widget.scrollable ? null : clear,
    onLongPressStart: (d) => highlight(d.globalPosition),
    onLongPressMoveUpdate: (d) => highlight(d.globalPosition),
    onLongPressEnd: (d) => finish(d.globalPosition),
    onLongPressCancel: clear,
    child: ListView(
      controller: scroll,
      shrinkWrap: true,
      padding: const EdgeInsets.all(10),
      physics: widget.scrollable ? null : const NeverScrollableScrollPhysics(),
      children: [
        for (final entry in widget.entries)
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              color: entry == active
                  ? Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: .10)
                  : null,
            ),
            child: _MenuRow<T>(
              entry: entry,
              height: widget.height,
              onTap: () => widget.onPick(entry),
            ),
          ),
      ],
    ),
  );
}

class _MenuRow<T> extends StatelessWidget {
  const _MenuRow({
    required this.entry,
    required this.height,
    required this.onTap,
  });
  final MoeMenuEntry<T> entry;
  final double height;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = entry.destructive ? scheme.error : scheme.onSurface;
    return Semantics(
      selected: entry.checked,
      enabled: entry.enabled,
      child: Opacity(
        opacity: entry.enabled ? 1 : .45,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: entry.enabled ? onTap : null,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  if (entry.checked != null) ...[
                    SizedBox(
                      width: 20,
                      child: entry.checked!
                          ? Icon(LucideIcons.check, size: 12, color: color)
                          : null,
                    ),
                    const SizedBox(width: 2),
                  ],
                  if (entry.icon != null) ...[
                    IconTheme(
                      data: IconThemeData(size: 20, color: color),
                      child: SizedBox(width: 20, child: entry.icon),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        height: 22 / 17,
                        letterSpacing: -.43,
                        color: color,
                      ),
                    ),
                  ),
                  if (entry.trailing != null) entry.trailing!,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
