import 'package:flutter/material.dart';

/// Accent seeds offered in Settings -> Accent Color (matches Moe YumehubTheme.kt).
const List<Color> kAccentPalette = [
  Color(0xFF007AFF), // Default iOS Blue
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

  static Color groupedBackground(bool isDark) =>
      isDark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);

  static Color elevatedBackground(bool isDark) =>
      isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);

  static Color raisedBackground(bool isDark) =>
      isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE8E8ED);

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
      isDark ? const Color(0xFF30D158) : const Color(0xFF28A745);

  static Color mergedPurple(bool isDark) =>
      isDark ? const Color(0xFFBF5AF2) : const Color(0xFF8957E5);

  static Color closedRed(bool isDark) =>
      isDark ? const Color(0xFFFF453A) : const Color(0xFFCF222E);

  static Color draftGray(bool isDark) =>
      isDark ? const Color(0xFF8E8E93) : const Color(0xFF6E7781);

  static Color warningOrange(bool isDark) =>
      isDark ? const Color(0xFFFF9F0A) : const Color(0xFFD97706);
}

ThemeData buildYumehubTheme({
  required bool isDark,
  required Color accent,
}) {
  final surface = isDark ? Colors.black : Colors.white;
  final onAccent =
      accent.computeLuminance() > 0.45 ? Colors.black : Colors.white;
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
