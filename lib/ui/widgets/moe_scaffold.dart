import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'moe_toolbar_group.dart';
import 'grouped_list.dart';
import 'moe_glass_filter.dart';
import 'dart:math' as math;
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/features/search/search_page.dart';

class MoeGlass extends ConsumerWidget {
  const MoeGlass({
    super.key,
    required this.child,
    this.radius = 32,
    this.surfaceColor,
    this.shadow,
    this.pressure = 0,
    this.contact,
  });
  final Widget child;
  final double radius;
  final Color? surfaceColor;
  final BoxShadow? shadow;
  final double pressure;
  final Offset? contact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(
      appPreferencesProvider.select(
        (p) => (
          reduceTransparency: p.reduceTransparency,
          liquidGlass: p.liquidGlass,
          hdr: p.hdr,
        ),
      ),
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = BorderRadius.circular(radius);
    final glass =
        surfaceColor ??
        (dark ? const Color(0xff262628) : const Color(0xfff8f8fa));
    final body = Material(type: MaterialType.transparency, child: child);
    final liquid = !prefs.reduceTransparency && prefs.liquidGlass;
    final surface = AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.fastOutSlowIn,
      decoration: BoxDecoration(
        borderRadius: shape,
        color: glass.withValues(
          alpha: prefs.reduceTransparency
              ? 1
              : prefs.liquidGlass
              ? .55
              : (dark ? .54 : .64),
        ),
        gradient: liquid
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: .14),
                  Colors.transparent,
                  Colors.white.withValues(alpha: .08),
                ],
              )
            : null,
      ),
      // Keep the border inside the glass; a fallback renderer still has the
      // same silhouette when runtime image-filter shaders aren't supported.
      foregroundDecoration: !liquid
          ? null
          : BoxDecoration(
              borderRadius: shape,
              border: Border.all(
                color: Colors.white.withValues(alpha: dark ? .14 : .40),
                width: .65,
              ),
            ),
      child: body,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          shadow ??
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? .12 : .035),
                blurRadius: 15,
                offset: const Offset(0, 7),
              ),
        ],
      ),
      child: ClipRSuperellipse(
        borderRadius: shape,
        child: prefs.reduceTransparency
            ? surface
            : prefs.liquidGlass
            ? MoeGlassFilter(
                radius: radius,
                hdr: prefs.hdr,
                pressure: pressure,
                contact: contact,
                child: surface,
              )
            : BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: surface,
              ),
      ),
    );
  }
}

class MoeAction extends StatelessWidget {
  const MoeAction(this.icon, this.label, this.onTap, {super.key});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 44,
    child: IconButton(
      tooltip: label,
      color: Theme.of(context).colorScheme.onSurface,
      onPressed: onTap,
      icon: Icon(icon, size: 22),
      padding: EdgeInsets.zero,
    ),
  );
}

class MoeRootPage extends ConsumerWidget {
  const MoeRootPage({
    super.key,
    required this.title,
    required this.slivers,
    this.action,
    this.subpage = false,
    this.onBack,
    this.gap = 20,
    this.onRefresh,
    this.controller,
    this.onSearch,
  });
  final String title;
  final VoidCallback? onSearch;
  final List<Widget> slivers;
  final Widget? action;
  final bool subpage;
  final VoidCallback? onBack;
  final double gap;
  final RefreshCallback? onRefresh;
  final ScrollController? controller;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appPreferencesProvider);
    final s = prefs.strings;
    final blur = prefs.topBlur && !prefs.reduceTransparency;
    final scroll = CustomScrollView(
      controller: controller,
      physics: onRefresh == null
          ? const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics())
          : const MoeRefreshPhysics(parent: BouncingScrollPhysics()),
      slivers: [
        SliverAppBar(
          pinned: true,
          automaticallyImplyLeading: false,
          backgroundColor: blur
              ? Colors.transparent
              : Theme.of(context).scaffoldBackgroundColor,
          toolbarHeight: 52,
          expandedHeight: 120,
          leadingWidth: subpage ? 60 : null,
          leading: subpage
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: MoeGlass(
                      child: MoeAction(
                        LucideIcons.chevronLeft,
                        MaterialLocalizations.of(context).backButtonTooltip,
                        onBack ?? () => Navigator.maybePop(context),
                      ),
                    ),
                  ),
                )
              : null,
          actions: [
            if (!subpage || action != null || onSearch != null)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: MoeGlass(
                  child: MoeToolbarGroup(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!subpage || onSearch != null)
                          MoeAction(
                            LucideIcons.search,
                            s.search,
                            onSearch ??
                                () => Navigator.push(
                                  context,
                                  MoePageRoute(
                                    builder: (_) => const SearchPage(),
                                  ),
                                ),
                          ),
                        if ((!subpage || onSearch != null) && action != null)
                          const SizedBox(width: 8),
                        ?action,
                      ],
                    ),
                  ),
                ),
              ),
          ],
          flexibleSpace: LayoutBuilder(
            builder: (context, box) {
              final progress =
                  ((box.maxHeight - MediaQuery.paddingOf(context).top - 52) /
                          64)
                      .clamp(0.0, 1.0);
              final label = Align(
                alignment: Alignment(-progress, 1),
                child: Padding(
                  padding: EdgeInsets.only(
                    left: 26 * progress,
                    bottom: 12 + progress * 2,
                  ),
                  child: Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 18 + progress * 16,
                      height: 1.18,
                    ),
                  ),
                ),
              );
              if (!blur || progress >= 1) return label;
              final radius = 16 * (1 - progress);
              return ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: radius, sigmaY: radius),
                  child: ColoredBox(
                    color: Theme.of(
                      context,
                    ).scaffoldBackgroundColor.withValues(alpha: .56),
                    child: label,
                  ),
                ),
              );
            },
          ),
        ),
        if (onRefresh != null)
          const SliverToBoxAdapter(child: MoeRefreshSpace()),
        SliverToBoxAdapter(child: SizedBox(height: gap)),
        ...slivers,
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 96),
        ),
      ],
    );
    return Scaffold(
      body: onRefresh == null
          ? scroll
          : MoeRefresh(onRefresh: onRefresh!, inline: true, child: scroll),
    );
  }
}

typedef NavigationHint = ({double progress, bool tracking});

class MoeNavigationScrollObserver extends StatefulWidget {
  const MoeNavigationScrollObserver({
    super.key,
    required this.child,
    required this.controller,
    this.hint,
  });
  final ValueNotifier<NavigationHint>? hint;
  final ValueNotifier<bool>? controller;
  final Widget child;

  @override
  State<MoeNavigationScrollObserver> createState() =>
      _MoeNavigationScrollObserverState();
}

class _MoeNavigationScrollObserverState
    extends State<MoeNavigationScrollObserver> {
  bool _trackingUserScroll = false;
  @override
  void didUpdateWidget(MoeNavigationScrollObserver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) _trackingUserScroll = false;
  }

  double _previousPixels = 0;
  double _downwardDistance = 0;

  bool _onScroll(ScrollNotification notification) {
    final controller = widget.controller;
    if (controller == null ||
        notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }

    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _trackingUserScroll = true;
      _previousPixels = notification.metrics.pixels;
      _downwardDistance = 0;
      return false;
    }

    if (!_trackingUserScroll) return false;

    void finish(bool compact) {
      controller.value = compact;
      _trackingUserScroll = false;
      widget.hint?.value = (progress: 0, tracking: false);
    }

    final m = notification.metrics;
    if (notification is ScrollUpdateNotification) {
      final pixels = m.pixels;
      final delta = pixels - _previousPixels;
      final consumed =
          pixels.clamp(m.minScrollExtent, m.maxScrollExtent) -
          _previousPixels.clamp(m.minScrollExtent, m.maxScrollExtent);
      _previousPixels = pixels;
      final range = m.maxScrollExtent - m.minScrollExtent;
      if (delta < 0 && pixels <= m.minScrollExtent) {
        finish(false);
      } else if (delta > 0 && pixels > m.maxScrollExtent) {
        finish(
          !controller.value &&
              consumed == 0 &&
              _downwardDistance == 0 &&
              range >= 96,
        );
      } else if (!controller.value &&
          range.isFinite &&
          range >= 96 &&
          (consumed > 0 || _downwardDistance > 0)) {
        _downwardDistance = (_downwardDistance + consumed).clamp(.64, 64.0);
        if (_downwardDistance >= 64) {
          finish(true);
        } else {
          widget.hint?.value = (
            progress: _downwardDistance / 64,
            tracking: notification.dragDetails != null,
          );
        }
      }
    } else if (notification is OverscrollNotification) {
      if (notification.overscroll < 0 && m.extentBefore == 0) {
        finish(false);
      } else if (notification.overscroll > 0 && m.extentAfter == 0) {
        finish(
          !controller.value &&
              _downwardDistance == 0 &&
              m.maxScrollExtent - m.minScrollExtent >= 96,
        );
      }
    } else if (notification is ScrollEndNotification) {
      finish(controller.value);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: widget.child,
      );
}

class MoeBar extends StatelessWidget implements PreferredSizeWidget {
  const MoeBar({
    super.key,
    this.title = '',
    this.actions = const [],
    this.onBack,
  });
  final String title;
  final List<Widget> actions;
  final VoidCallback? onBack;
  @override
  Size get preferredSize => const Size.fromHeight(52);
  @override
  Widget build(BuildContext context) => AppBar(
    automaticallyImplyLeading: false,
    leadingWidth: 60,
    toolbarHeight: 52,
    leading: Center(
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: MoeGlass(
          child: MoeAction(
            LucideIcons.chevronLeft,
            MaterialLocalizations.of(context).backButtonTooltip,
            onBack ?? () => Navigator.maybePop(context),
          ),
        ),
      ),
    ),
    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    actions: actions.isEmpty
        ? null
        : [
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: MoeGlass(
                child: MoeToolbarGroup(
                  child: Row(mainAxisSize: MainAxisSize.min, children: actions),
                ),
              ),
            ),
          ],
  );
}

/// Controller-driven presentation in Glasmio's IosSheetPresentationMotion.
class MoeSheetCurve extends Curve {
  const MoeSheetCurve({this.closing = false});
  final bool closing;
  @override
  double transformInternal(double t) {
    final x = (closing ? 1 - t : t) * .5 * math.sqrt(1000 / 3);
    final remaining = (1 + x) * math.exp(-x);
    return closing ? remaining : 1 - remaining;
  }
}

Future<T?> showMoeSheet<T>(
  BuildContext context,
  Widget child, {
  double height = .56,
  bool enableDrag = true,
  double? preferredHeight,
}) => showMoePanel<T>(
  context: context,
  enableDrag: enableDrag,
  builder: (context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: preferredHeight != null
          ? SizedBox(height: preferredHeight, child: child)
          : FractionallySizedBox(
              heightFactor: keyboard > 0 ? 1 : height,
              child: child,
            ),
    );
  },
);

/// Also used for content-sized sheets which handle their own keyboard insets.
Future<T?> showMoePanel<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool enableDrag = true,
  bool showDragHandle = false,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  enableDrag: enableDrag,
  useSafeArea: true,
  showDragHandle: false,
  sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: 500),
          reverseDuration: Duration(milliseconds: 500),
          curve: MoeSheetCurve(),
          reverseCurve: MoeSheetCurve(closing: true),
        ),
  backgroundColor: Colors.transparent,
  elevation: 0,
  barrierColor: Colors.black.withValues(
    alpha: Theme.of(context).brightness == Brightness.dark ? .48 : .2,
  ),
  builder: (context) => LayoutBuilder(
    builder: (context, box) {
      // Glasmio measures at natural width, then scales both axes around the
      // bottom edge. Padding the child alone makes all controls too large.
      final width = box.maxWidth;
      const inset = 8.0;
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      final scale = width > 2 * inset && keyboard == 0 && box.maxHeight >= 480
          ? (width - 2 * inset) / width
          : 1.0;
      return Padding(
        padding: scale == 1
            ? EdgeInsets.zero
            : const EdgeInsets.only(left: inset, right: inset, bottom: inset),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (box.maxHeight - (scale == 1 ? 0 : inset)) / scale,
              ),
              child: _SheetSurface(
                child: showDragHandle
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const _SheetHandle(),
                          Flexible(child: builder(context)),
                        ],
                      )
                    : builder(context),
              ),
            ),
          ),
        ),
      );
    },
  ),
);

/// The backdrop belongs to the clipped panel, not to each list cell. When
/// transparency is reduced no backdrop filter is created, including in menus.
class _SheetSurface extends ConsumerWidget {
  const _SheetSurface({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final solid = ref.watch(
      appPreferencesProvider.select((p) => p.reduceTransparency),
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark
        ? const Color(0xff1c1c1e)
        : solid
        ? const Color(0xfff5f5f4)
        : const Color(0xffe2e2e7);
    final surface = Material(
      color: solid ? base : base.withValues(alpha: dark ? .78 : .55),
      child: MoeSheetScope(translucent: !solid, child: child),
    );
    return ClipRSuperellipse(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(38),
        bottom: Radius.circular(20),
      ),
      child: solid
          ? surface
          : BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: surface,
            ),
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();
  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 60,
      height: 4,
      margin: const EdgeInsets.only(top: 6, bottom: 10),
      decoration: BoxDecoration(
        color: YumehubColors.tertiaryText(
          Theme.of(context).brightness == Brightness.dark,
        ).withValues(alpha: .55),
        borderRadius: BorderRadius.circular(4),
      ),
    ),
  );
}

class MoeSheetHeader extends ConsumerWidget {
  const MoeSheetHeader(
    this.title, {
    super.key,
    required this.onSave,
    this.onSearch,
    this.showSave = true,
    this.closeLabel,
    this.saveLabel,
    this.trailing,
  });
  final String title;
  final bool showSave;
  final String? closeLabel, saveLabel;
  final Widget? trailing;
  final VoidCallback? onSave, onSearch;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appPreferencesProvider).strings;
    return Column(
      children: [
        const _SheetHandle(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: SizedBox(
            height: math.max(44.0, MediaQuery.textScalerOf(context).scale(22)),
            child: NavigationToolbar(
              middleSpacing: 6,
              leading: MoeGlass(
                child: MoeAction(
                  LucideIcons.x,
                  closeLabel ?? s.cancel,
                  () => Navigator.pop(context),
                ),
              ),
              middle: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  height: 22 / 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              trailing: trailing == null && onSearch == null && !showSave
                  ? null
                  : MoeGlass(
                      child: MoeToolbarGroup(
                        child:
                            trailing ??
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (onSearch != null) ...[
                                  MoeAction(
                                    LucideIcons.search,
                                    s.search,
                                    onSearch,
                                  ),
                                  if (showSave) const SizedBox(width: 6),
                                ],
                                if (showSave)
                                  MoeAction(
                                    LucideIcons.check,
                                    saveLabel ?? s.save,
                                    onSave,
                                  ),
                              ],
                            ),
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
