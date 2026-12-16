import 'dart:math' as math;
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

class MoeMenuButton<T> extends StatelessWidget {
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
  Widget build(BuildContext context) {
    Future<void> open() async {
      final result = await showMoeMenu<T>(
        context: context,
        entries: entries,
        belowAnchor: belowAnchor,
      );
      if (context.mounted && result != null) onSelected(result);
    }

    if (child == null) return MoeAction(icon, tooltip, open);
    return Tooltip(
      message: tooltip,
      child: InkWell(onTap: open, child: child),
    );
  }
}

Future<T?> showMoeMenu<T>({
  required BuildContext context,
  required List<MoeMenuEntry<T>> entries,
  bool belowAnchor = false,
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
      entries: entries,
      belowAnchor: belowAnchor,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      dismissLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    ),
  );
}

class _MoeMenuRoute<T> extends PopupRoute<T> {
  _MoeMenuRoute({
    required this.anchor,
    required this.entries,
    required this.belowAnchor,
    required this.reducedMotion,
    required this.themes,
    required this.dismissLabel,
  });
  final Rect anchor;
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
      LayoutBuilder(
        builder: (context, constraints) {
          final media = MediaQuery.of(context);
          final safe = media.padding;
          final width = math
              .min(238.0, constraints.maxWidth - safe.left - safe.right - 24)
              .clamp(1.0, 238.0);
          final available = math.max(
            1.0,
            constraints.maxHeight -
                safe.top -
                safe.bottom -
                media.viewInsets.bottom,
          );
          final rowHeight = math.max(44.0, media.textScaler.scale(22) + 16);
          final height = math.min(available, entries.length * rowHeight + 20);
          final left = (anchor.right - (belowAnchor ? 0 : 16) - width).clamp(
            safe.left + 12,
            math.max(
              safe.left + 12,
              constraints.maxWidth - safe.right - width - 12,
            ),
          );
          final opensAbove =
              !belowAnchor &&
              constraints.maxHeight - safe.bottom - anchor.bottom < height &&
              anchor.top - safe.top >
                  constraints.maxHeight - safe.bottom - anchor.bottom;
          final requestedTop = belowAnchor
              ? anchor.bottom
              : opensAbove
              ? anchor.bottom - height
              : anchor.center.dy - 22;
          final top = requestedTop.clamp(
            safe.top,
            math.max(
              safe.top,
              constraints.maxHeight -
                  safe.bottom -
                  media.viewInsets.bottom -
                  height,
            ),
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
                        surfaceColor:
                            Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF1C1C1E)
                            : const Color(0xFFF8F8FA),
                        shadow: BoxShadow(
                          color: Colors.black.withValues(alpha: .15),
                          blurRadius: 32,
                          offset: const Offset(0, 12),
                        ),
                        child: ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(10),
                          children: [
                            for (final entry in entries)
                              _MenuRow<T>(
                                entry: entry,
                                height: rowHeight,
                                onTap: () => navigator!.pop(entry.value),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  builder: (context, child) {
                    final reverse = animation.status == AnimationStatus.reverse;
                    final time = reverse
                        ? 1 - animation.value
                        : animation.value;
                    final opacity = (time / (reverse ? 1 : .24)).clamp(
                      0.0,
                      1.0,
                    );
                    final progress = reverse
                        ? 1 - Curves.easeIn.transform(time)
                        : _spring.x(time * .5);
                    return Opacity(
                      opacity: reverse ? 1 - opacity : opacity,
                      child: Transform.scale(
                        scale: .85 + .15 * progress,
                        alignment: pivot,
                        child: child,
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static final _spring = SpringSimulation(
    SpringDescription.withDampingRatio(
      mass: 1,
      stiffness: 438.64908,
      ratio: .8,
    ),
    0,
    1,
    0,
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
