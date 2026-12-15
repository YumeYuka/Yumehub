import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/features/auth/login_page.dart';
import 'package:yumehub/features/explore/explore_page.dart';
import 'package:yumehub/features/home/home_page.dart';
import 'package:yumehub/features/notifications/notifications_page.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

void main() {
  runApp(const ProviderScope(child: YumehubApp()));
}

class YumehubApp extends ConsumerWidget {
  const YumehubApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appPreferencesProvider);
    final auth = ref.watch(authProvider);

    final themeMode = switch (prefs.themeMode) {
      AppThemeMode.system => ThemeMode.system,
      AppThemeMode.light => ThemeMode.light,
      AppThemeMode.dark => ThemeMode.dark,
    };

    return MaterialApp(
      title: 'Yumehub',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: buildYumehubTheme(isDark: false, accent: prefs.accentColor),
      darkTheme: buildYumehubTheme(isDark: true, accent: prefs.accentColor),
      home: !auth.initialized
          ? const Scaffold(body: LoadingView())
          : !auth.isLoggedIn
              ? const LoginPage()
              : KeyedSubtree(
                  key: ValueKey(auth.session),
                  child: const MainShell(),
                ),
    );
  }
}

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  int _tabIndex = 0;
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _tabIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _selectTab(int idx) {
    setState(() => _tabIndex = idx);
    _pageController.animateToPage(
      idx,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final auth = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.primary;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return PopScope(
      canPop: _tabIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tabIndex != 0) {
          _selectTab(0);
        }
      },
      child: Scaffold(
        body: Stack(
          children: [
            PageView(
              controller: _pageController,
              onPageChanged: (i) => setState(() => _tabIndex = i),
              children: const [
                HomePage(),
                NotificationsPage(),
                ExplorePage(),
              ],
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: bottomInset + 12,
              child: Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                        child: Container(
                          height: 58,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            color: (isDark
                                    ? const Color(0xFF1C1C1E)
                                    : Colors.white)
                                .withValues(alpha: 0.84),
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: YumehubColors.separator(isDark),
                              width: 0.6,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.35 : 0.08,
                                ),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              _BottomTabItem(
                                icon: CupertinoIcons.house_fill,
                                label: s.tabHome,
                                selected: _tabIndex == 0,
                                accent: accent,
                                onTap: () => _selectTab(0),
                              ),
                              _BottomTabItem(
                                icon: CupertinoIcons.bell_fill,
                                label: s.tabNotifications,
                                selected: _tabIndex == 1,
                                accent: accent,
                                onTap: () => _selectTab(1),
                              ),
                              _BottomTabItem(
                                icon: CupertinoIcons.compass_fill,
                                label: s.tabExplore,
                                selected: _tabIndex == 2,
                                accent: accent,
                                onTap: () => _selectTab(2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ProfilePage(),
                      ),
                    ),
                    child: Container(
                      width: 58,
                      height: 58,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: (isDark
                                ? const Color(0xFF1C1C1E)
                                : Colors.white)
                            .withValues(alpha: 0.88),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: YumehubColors.separator(isDark),
                          width: 0.6,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.35 : 0.08,
                            ),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: UserAvatar(
                        url: auth.activeAccount?.avatarUrl,
                        name: auth.activeAccount?.login,
                        size: 48,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomTabItem extends StatelessWidget {
  const _BottomTabItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = selected ? accent : YumehubColors.secondaryText(isDark);

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 46,
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.14) : Colors.transparent,
            borderRadius: BorderRadius.circular(23),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
