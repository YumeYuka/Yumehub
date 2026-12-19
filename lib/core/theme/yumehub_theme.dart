import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PredictiveBackEvent;

/// Accent seeds offered in Settings -> Accent Color (matches Moe YumehubTheme.kt).
const List<Color> kAccentPalette = [
  Color(0xFF3FB950), // Moe default accent
  Color(0xFF0A84FF),
  Color(0xFF30D158), // GitHub / iOS Green
  Color(0xFF64D2FF),
  Color(0xFFBF5AF2),
  Color(0xFFFF375F),
  Color(0xFFFF9F0A),
  Color(0xFFFFD60A),
  Color(0xFF8E8E93),
];

enum AppThemeMode { system, light, dark }

class YumehubColors {
  YumehubColors._();

  /// Keep the original accent for controls. Only blend text toward the
  /// foreground when its contrast against the row would fall below 4.5.
  static Color readableForeground(
    Color accent,
    Color background,
    Color fallback,
  ) {
    final opaque = accent.withValues(alpha: 1);
    final base = background.computeLuminance() + .05;
    bool readable(Color candidate) {
      final value = candidate.computeLuminance() + .05;
      return (value > base ? value / base : base / value) >= 4.5;
    }

    if (readable(opaque)) return opaque;
    var low = 0.0, high = 1.0;
    Color blend(double t) => Color(Color.lerp(opaque, fallback, t)!.toARGB32());
    for (var i = 0; i < 8; i++) {
      final middle = (low + high) / 2;
      if (readable(blend(middle))) {
        high = middle;
      } else {
        low = middle;
      }
    }
    return blend(high);
  }

  static Color groupedBackground(bool isDark) =>
      isDark ? const Color(0xFF000000) : const Color(0xFFF2F2F6);

  static Color elevatedBackground(bool isDark) =>
      isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);

  static Color raisedBackground(bool isDark) =>
      isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE8E8ED);

  static Color skeleton(bool isDark) =>
      (isDark ? Colors.white : Colors.black).withValues(alpha: .08);

  static Color separator(bool isDark) =>
      isDark ? const Color(0x2BFFFFFF) : const Color(0xFFE6E6E6);

  static Color secondaryText(bool isDark) =>
      isDark ? const Color(0xB2EBEBF5) : const Color(0x993C3C43);

  static Color tertiaryText(bool isDark) =>
      isDark ? const Color(0x66EBEBF5) : const Color(0x4D3C3C43);

  static Color errorColor(bool isDark) =>
      isDark ? const Color(0xFFFF4245) : const Color(0xFFFF383C);

  // Semantic GitHub Work / PR / CI colors
  static Color openGreen(bool isDark) =>
      isDark ? const Color(0xFF238636) : const Color(0xFF1F883D);

  static Color mergedPurple(bool isDark) =>
      isDark ? const Color(0xFF8957E5) : const Color(0xFF8250DF);

  static Color closedRed(bool isDark) =>
      isDark ? const Color(0xFFDA3633) : const Color(0xFFCF222E);

  static Color draftGray(bool isDark) =>
      isDark ? const Color(0xFF656C76) : const Color(0xFF59636E);

  static Color warningOrange(bool isDark) =>
      isDark ? const Color(0xFFD29922) : const Color(0xFF9A6700);

  static Color mutedWork(bool isDark) =>
      isDark ? const Color(0xFF9198A1) : const Color(0xFF59636E);

  static Color activityAccent(bool isDark) =>
      isDark ? const Color(0xFF1F6FEB) : const Color(0xFF0969DA);

  static Color link(bool isDark) =>
      isDark ? const Color(0xFF4493F8) : const Color(0xFF0969DA);

  static Color success(bool isDark) =>
      isDark ? const Color(0xFF3FB950) : const Color(0xFF1A7F37);

  static Color attention(bool isDark) =>
      isDark ? const Color(0xFFD29922) : const Color(0xFF9A6700);

  static Color severe(bool isDark) =>
      isDark ? const Color(0xFFBD561D) : const Color(0xFFBC4C00);

  static const Color star = Color(0xFFFFD60A);
  static const Color repositoryIcon = Color(0xFF393F46);
  static const Color starredIcon = Color(0xFFE9C44F);
  static const Color organizationIcon = Color(0xFFDF6F24);
  static const Color homeStarred = Color(0xFFEAC54F);
  static const Color homeIssues = Color(0xFF2DA44E);
  static const Color homePullRequests = Color(0xFF218BFF);
  static const Color homeDiscussions = Color(0xFFA475F9);
  static const Color homeProjects = Color(0xFF93949F);
  static const Color homeContributors = Color(0xFFD86825);
  static const Color homeWatchers = Color(0xFFF9D462);
  static const Color homeLicense = Color(0xFFC7464E);
  static const Color featured = Color(0xFFFF2D55);
  static const Color trending = Color(0xFFBF5AF2);
}

ThemeData buildYumehubTheme({
  required bool isDark,
  required Color accent,
  bool predictiveBack = false,
  double backProgress = 1,
}) {
  final surface = isDark ? Colors.black : Colors.white;
  final luminance = Color.alphaBlend(accent, surface).computeLuminance();
  final blackContrast = (luminance + .05) / .05;
  final whiteContrast = 1.05 / (luminance + .05);
  final onAccent = blackContrast >= whiteContrast ? Colors.black : Colors.white;
  final muted = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);
  final raised = isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE8E8ED);

  final scheme = isDark
      ? ColorScheme.dark(
          primary: accent,
          onPrimary: onAccent,
          primaryContainer: accent.withValues(alpha: 0.26),
          onPrimaryContainer: accent,
          surface: surface,
          onSurface: Colors.white,
          surfaceContainerLowest: surface,
          surfaceContainerLow: muted,
          surfaceContainer: muted,
          surfaceContainerHigh: raised,
          surfaceContainerHighest: const Color(0xFF3A3A3C),
          onSurfaceVariant: const Color(0xB2EBEBF5),
          outline: const Color(0xFF8E8E93),
          outlineVariant: const Color(0x2BFFFFFF),
          error: const Color(0xFFFF4245),
        )
      : ColorScheme.light(
          primary: accent,
          onPrimary: onAccent,
          primaryContainer: accent.withValues(alpha: 0.16),
          onPrimaryContainer: accent,
          surface: surface,
          onSurface: Colors.black,
          surfaceContainerLowest: surface,
          surfaceContainerLow: muted,
          surfaceContainer: muted,
          surfaceContainerHigh: raised,
          surfaceContainerHighest: const Color(0xFFDDDDE3),
          onSurfaceVariant: const Color(0x993C3C43),
          outline: const Color(0xFF8E8E93),
          outlineVariant: const Color(0xFFE6E6E6),
          error: const Color(0xFFFF383C),
        );

  return ThemeData(
    useMaterial3: true,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        ...const PageTransitionsTheme().builders,
        TargetPlatform.android: predictiveBack
            ? _BackTransition(backProgress)
            : const MoePageTransitionsBuilder(),
      },
    ),
    brightness: isDark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: YumehubColors.groupedBackground(isDark),
    appBarTheme: AppBarTheme(
      backgroundColor: YumehubColors.groupedBackground(isDark),
      foregroundColor: isDark ? Colors.white : Colors.black,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        color: isDark ? Colors.white : Colors.black,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
    ),
    dividerColor: YumehubColors.separator(isDark),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Moe route motion: fade 300 ms, slide 400 ms and settle scale 500 ms.
class MoePageTransitionsBuilder extends PageTransitionsBuilder {
  const MoePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduced) return child;
    return _layers(context, animation, secondaryAnimation, child);
  }

  Widget _layers(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child, {
    bool tracking = false,
  }) {
    // Decompose moves both pages by their full measured width. Each tween
    // starts at the beginning of the push or pop, including the shorter fade.
    Widget layer(
      Animation<double> clock, {
      required bool front,
      required Widget content,
    }) {
      // A finger is already a clock: applying a second easing would cause
      // the page to stick at the edge during the first part of the drag.
      final slide = tracking ? clock : clock.drive(_MoeProgress(.8));
      final fade = tracking ? clock : clock.drive(_MoeProgress(.6));
      final scale = tracking ? clock : clock.drive(_MoeProgress(1));
      return SlideTransition(
        textDirection: Directionality.of(context),
        position: Tween<Offset>(
          begin: front ? const Offset(1, 0) : Offset.zero,
          end: front ? Offset.zero : const Offset(-1, 0),
        ).animate(slide),
        child: FadeTransition(
          opacity: front ? fade : fade.drive(Tween<double>(begin: 1, end: 0)),
          child: ScaleTransition(
            scale: Tween<double>(
              begin: front ? 1.15 : 1,
              end: front ? 1 : .95,
            ).animate(scale),
            child: content,
          ),
        ),
      );
    }

    return layer(
      animation,
      front: true,
      content: layer(secondaryAnimation, front: false, content: child),
    );
  }
}

class _MoeProgress extends Animatable<double> {
  _MoeProgress(this.fraction);
  final double fraction;

  @override
  double evaluate(Animation<double> animation) {
    final reverse = animation.status == AnimationStatus.reverse;
    final elapsed = reverse ? 1 - animation.value : animation.value;
    final value = transform(elapsed);
    return reverse ? 1 - value : value;
  }

  @override
  double transform(double t) =>
      Curves.fastOutSlowIn.transform((t / fraction).clamp(0.0, 1.0));
}

const Map<String, Color> kGithubLanguageColors = {
  'Kotlin': Color(0xFFA97BFF),
  'Java': Color(0xFFB07219),
  'Swift': Color(0xFFF05138),
  'Dart': Color(0xFF00B4AB),
  'TypeScript': Color(0xFF3178C6),
  'JavaScript': Color(0xFFF1E05A),
  'Python': Color(0xFF3572A5),
  'Rust': Color(0xFFDEA584),
  'Go': Color(0xFF00ADD8),
  'C': Color(0xFF555555),
  'C++': Color(0xFFF34B7D),
  'C#': Color(0xFF178600),
  'Ruby': Color(0xFF701516),
  'PHP': Color(0xFF4F5D95),
  'HTML': Color(0xFFE34C26),
  'CSS': Color(0xFF563D7C),
  'Shell': Color(0xFF89E051),
  'Vue': Color(0xFF41B883),
  'Objective-C': Color(0xFF438EFF),
  'YAML': Color(0xFFCB171E),
  'Markdown': Color(0xFF083FA1),
};

Color languageColorFor(String? lang) {
  if (lang == null || lang.isEmpty) return const Color(0xFF8E8E93);
  return kGithubLanguageColors[lang] ?? const Color(0xFF8E8E93);
}

/// Opting in to predictive back must not replace ordinary navigation with
/// Material's FadeForwards transition. Keep both pages on the same timeline.
class _BackTransition extends MoePageTransitionsBuilder {
  const _BackTransition(this.progress);
  final double progress;
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final navigator = route.navigator;
    if (navigator == null || MediaQuery.disableAnimationsOf(context)) {
      return super.buildTransitions(
        route,
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    return _BackGesture(
      route: route,
      amplitude: progress,
      child: ValueListenableBuilder<bool>(
        valueListenable: navigator.userGestureInProgressNotifier,
        child: child,
        builder: (context, tracking, body) => _layers(
          context,
          animation,
          secondaryAnimation,
          body!,
          tracking: tracking,
        ),
      ),
    );
  }
}

class _BackGesture extends StatefulWidget {
  const _BackGesture({
    required this.route,
    required this.amplitude,
    required this.child,
  });
  final PageRoute<dynamic> route;
  final double amplitude;
  final Widget child;
  @override
  State<_BackGesture> createState() => _BackGestureState();
}

class _BackGestureState extends State<_BackGesture>
    with WidgetsBindingObserver {
  double? _amplitude;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    final route = widget.route;
    if (event.isButtonEvent ||
        !route.isCurrent ||
        !route.popGestureEnabled ||
        route.popGestureInProgress) {
      return false;
    }
    _amplitude = widget.amplitude.clamp(.01, 1.0);
    route.handleStartBackGesture(progress: 1 - event.progress * _amplitude!);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (!mounted || _amplitude == null) return;
    widget.route.handleUpdateBackGestureProgress(
      progress: 1 - event.progress * _amplitude!,
    );
  }

  @override
  void handleCancelBackGesture() {
    if (!mounted || _amplitude == null) return;
    _amplitude = null;
    widget.route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    if (!mounted || _amplitude == null) return;
    _amplitude = null;
    final route = widget.route;
    final navigator = route.navigator;
    if (navigator == null) return;
    if (!route.isCurrent ||
        route.popDisposition == RoutePopDisposition.doNotPop) {
      route.handleCancelBackGesture();
      return;
    }
    // The stock commit restarts the animation from 1. Continue from the last
    // dragged frame instead and release the navigator only after dismissal.
    navigator.pop();
    final animation = route.animation;
    if (animation == null || !animation.isAnimating) {
      navigator.didStopUserGesture();
      return;
    }
    void settled(AnimationStatus status) {
      if (status.isAnimating) return;
      animation.removeStatusListener(settled);
      if (navigator.mounted) navigator.didStopUserGesture();
    }

    animation.addStatusListener(settled);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
