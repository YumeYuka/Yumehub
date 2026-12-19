import 'package:yumehub/ui/widgets/moe_navigation.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'dart:io';
import 'package:yumehub/ui/widgets/frame_meter.dart';
import 'package:yumehub/core/files/device.dart';
import 'package:yumehub/core/network/system_proxy.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemProxy.install();
  runApp(const ProviderScope(child: YumehubApp()));
}

class YumehubApp extends ConsumerWidget {
  const YumehubApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appPreferencesProvider);
    final auth = ref.watch(authProvider);

    if (Platform.isAndroid) {
      ref.listen(
        appPreferencesProvider.select(
          (p) => p.hdr && p.liquidGlass && !p.reduceTransparency,
        ),
        (_, enabled) {
          DeviceFiles.channel
              .invokeMethod<void>('hdr', enabled)
              .catchError((Object _) {});
        },
      );
    }
    final themeMode = switch (prefs.themeMode) {
      AppThemeMode.system => ThemeMode.system,
      AppThemeMode.light => ThemeMode.light,
      AppThemeMode.dark => ThemeMode.dark,
    };

    return MaterialApp(
      title: 'Yumehub',
      key: ValueKey(auth.session),
      locale: Locale(prefs.strings.isZh ? 'zh' : 'en'),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      builder: (context, child) => ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Stack(
          fit: StackFit.expand,
          children: [?child, if (prefs.fpsCounter) const FrameMeter()],
        ),
      ),
      debugShowCheckedModeBanner: false,
      themeAnimationDuration: const Duration(milliseconds: 420),
      themeAnimationCurve: Curves.fastOutSlowIn,
      themeMode: themeMode,
      theme: buildYumehubTheme(
        isDark: false,
        accent: prefs.accentColor,
        predictiveBack: prefs.predictiveBack,
        backProgress: prefs.backProgress,
      ),
      darkTheme: buildYumehubTheme(
        isDark: true,
        accent: prefs.accentColor,
        predictiveBack: prefs.predictiveBack,
        backProgress: prefs.backProgress,
      ),
      home: !auth.initialized
          ? const Scaffold(body: LoadingView())
          : !auth.isLoggedIn
          ? const LoginPage()
          : KeyedSubtree(key: ValueKey(auth.session), child: const MainShell()),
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
  final _compact = ValueNotifier(false);
  final _notifications = GlobalKey<NotificationsPageState>();
  final _hint = ValueNotifier<NavigationHint>((progress: 0, tracking: false));
  Object? _navigation;

  void _expand() {
    _compact.value = false;
    _hint.value = (progress: 0, tracking: false);
  }

  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _tabIndex);
  }

  @override
  void dispose() {
    _compact.dispose();
    _hint.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _selectTab(int idx) {
    if (_tabIndex == idx) return;
    if (_tabIndex == 1 && idx != 1) _notifications.currentState?.closeSearch();
    _expand();
    final distance = (idx - _tabIndex).abs().clamp(2, 3);
    setState(() => _tabIndex = idx);
    if (MediaQuery.disableAnimationsOf(context)) {
      _navigation = null;
      _pageController.jumpToPage(idx);
      return;
    }
    final task = _navigation = Object();
    _pageController
        .animateToPage(
          idx,
          duration: Duration(milliseconds: 100 * distance + 100),
          curve: Curves.easeInOut,
        )
        .whenComplete(() {
          if (!mounted || _navigation != task || !_pageController.hasClients) {
            return;
          }
          _navigation = null;
          final page = _pageController.page?.round();
          if (page != null && page != _tabIndex) {
            setState(() => _tabIndex = page);
          }
        });
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(appPreferencesProvider);
    ref.listen(appPreferencesProvider.select((p) => p.keepBar), (_, _) {
      _expand();
    });
    final s = prefs.strings;
    final auth = ref.watch(authProvider);
    final pages = [
      const HomePage(),
      NotificationsPage(key: _notifications),
      const ExplorePage(),
    ];
    final tabs = [
      (LucideIcons.house, s.tabHome),
      (LucideIcons.inbox, s.tabNotifications),
      (LucideIcons.telescope, s.tabExplore),
    ];
    return PopScope(
      canPop: _tabIndex == 0,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (_tabIndex == 1 &&
            _notifications.currentState?.closeSearch() == true) {
          return;
        }
        _selectTab(0);
      },
      child: Scaffold(
        body: Stack(
          children: [
            PageView(
              controller: _pageController,
              onPageChanged: (i) {
                if (_navigation != null) return;
                if (_tabIndex == 1 && i != 1) {
                  _notifications.currentState?.closeSearch();
                }
                _expand();
                setState(() => _tabIndex = i);
              },
              children: [
                for (var i = 0; i < pages.length; i++)
                  MoeNavigationScrollObserver(
                    hint: _hint,
                    controller: i == _tabIndex && !prefs.keepBar
                        ? _compact
                        : null,
                    child: pages[i],
                  ),
              ],
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: MediaQuery.paddingOf(context).bottom + 8,
              child: ValueListenableBuilder<bool>(
                valueListenable: _compact,
                builder: (context, compact, avatar) => MoeNavigation(
                  tabs: tabs,
                  selected: _tabIndex,
                  onSelected: _selectTab,
                  compact: compact && !prefs.keepBar,
                  hint: _hint,
                  onExpand: _expand,
                  avatar: avatar!,
                  profileLabel: s.profile,
                  onProfile: () => Navigator.push(
                    context,
                    MoePageRoute(builder: (_) => const ProfilePage()),
                  ),
                ),
                child: UserAvatar(
                  url: auth.activeAccount?.avatarUrl,
                  name: auth.activeLogin,
                  size: 30,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
