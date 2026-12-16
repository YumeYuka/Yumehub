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
  });
  final Widget child;
  final double radius;
  final Color? surfaceColor;
  final BoxShadow? shadow;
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
        gradient: prefs.liquidGlass && !prefs.reduceTransparency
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
            ? MoeGlassFilter(radius: radius, hdr: prefs.hdr, child: surface)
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
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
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
          : RefreshIndicator(
              onRefresh: onRefresh!,
              edgeOffset: MediaQuery.paddingOf(context).top + 48,
              child: scroll,
            ),
    );
  }
}

class MoeNavigationScrollObserver extends StatefulWidget {
  const MoeNavigationScrollObserver({
    super.key,
    required this.child,
    required this.controller,
  });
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

    if (notification is ScrollUpdateNotification) {
      final pixels = notification.metrics.pixels;
      final delta = pixels - _previousPixels;
      _previousPixels = pixels;

      final metrics = notification.metrics;
      if ((delta < 0 && pixels <= metrics.minScrollExtent) ||
          (delta > 0 && pixels > metrics.maxScrollExtent)) {
        controller.value = false;
        _downwardDistance = 0;
      } else if (!controller.value &&
          metrics.maxScrollExtent - metrics.minScrollExtent >= 96) {
        _downwardDistance = (_downwardDistance + delta).clamp(0.0, 64.0);
        if (_downwardDistance >= 64) controller.value = true;
      }
    } else if (notification is OverscrollNotification) {
      if ((notification.overscroll < 0 &&
              notification.metrics.extentBefore == 0) ||
          (notification.overscroll > 0 &&
              notification.metrics.extentAfter == 0)) {
        controller.value = false;
        _downwardDistance = 0;
      }
    } else if (notification is ScrollEndNotification) {
      _trackingUserScroll = false;
      _downwardDistance = 0;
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
              child: MoeGlass(child: Row(children: actions)),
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
              child: Material(
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xff1c1c1e)
                    : const Color(0xfff5f5f5),
                shape: const RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(38),
                    bottom: Radius.circular(20),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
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
    this.trailing,
  });
  final String title;
  final bool showSave;
  final String? closeLabel;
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
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  MoeGlass(
                    child: MoeAction(
                      LucideIcons.x,
                      closeLabel ?? s.cancel,
                      () => Navigator.pop(context),
                    ),
                  ),
                  MoeGlass(
                    child:
                        trailing ??
                        Row(
                          children: [
                            if (onSearch != null) ...[
                              MoeAction(LucideIcons.search, s.search, onSearch),
                              if (showSave) const SizedBox(width: 6),
                            ],
                            if (showSave)
                              MoeAction(LucideIcons.check, s.save, onSave),
                          ],
                        ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
