import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/core/locale/app_strings.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/api/github_client.dart';
import 'package:yumehub/data/models/github_models.dart';

const defaultWorkOrder = [
  'issues',
  'pulls',
  'repos',
  'orgs',
  'stars',
  '|',
  'discussions',
  'projects',
];
List<String> decodeWorkOrder(List<String>? stored) {
  if (stored == null || !stored.contains('|')) return defaultWorkOrder;
  return {
    ...stored.where(defaultWorkOrder.contains),
    ...defaultWorkOrder,
  }.toList();
}

class AppPreferencesState {
  const AppPreferencesState({
    this.workOrder = defaultWorkOrder,
    // Moe SettingsStore defaults to solid surfaces on a fresh install.
    this.reduceTransparency = true,
    this.liquidGlass = false,
    this.hdr = false,
    this.predictiveBack = false,
    this.backProgress = 1,
    this.customAccent = -1,
    this.keepBar = false,
    this.fpsCounter = false,
    this.topBlur = false,
    this.feedFilters = const [
      'Announcements',
      'Releases',
      'Stars',
      'Repositories',
      'Follows',
    ],
    this.oldestFirst = false,
    this.themeMode = AppThemeMode.system,
    this.accentIndex = 0,
    this.language = AppLanguage.zhHans,
    this.favorites = const [],
  });

  final List<String> workOrder;
  final bool reduceTransparency;
  final bool liquidGlass;
  final bool hdr;
  final bool predictiveBack;
  final double backProgress;
  final int customAccent;
  final bool keepBar;
  final bool fpsCounter;
  final bool topBlur;
  final List<String> feedFilters;
  final bool oldestFirst;
  final AppThemeMode themeMode;
  final int accentIndex;
  final AppLanguage language;
  final List<String> favorites; // e.g. ["flutter/flutter", "torvalds/linux"]

  Color get accentColor => customAccent >= 0
      ? Color(customAccent)
      : kAccentPalette[accentIndex.clamp(0, kAccentPalette.length - 1)];

  AppStrings get strings => AppStrings(language);

  AppPreferencesState copyWith({
    List<String>? workOrder,
    bool? reduceTransparency,
    bool? liquidGlass,
    bool? hdr,
    bool? predictiveBack,
    double? backProgress,
    int? customAccent,
    bool? keepBar,
    bool? fpsCounter,
    bool? topBlur,
    List<String>? feedFilters,
    bool? oldestFirst,
    AppThemeMode? themeMode,
    int? accentIndex,
    AppLanguage? language,
    List<String>? favorites,
  }) => AppPreferencesState(
    workOrder: workOrder ?? this.workOrder,
    reduceTransparency: reduceTransparency ?? this.reduceTransparency,
    liquidGlass: liquidGlass ?? this.liquidGlass,
    hdr: hdr ?? this.hdr,
    predictiveBack: predictiveBack ?? this.predictiveBack,
    backProgress: backProgress ?? this.backProgress,
    customAccent: customAccent ?? this.customAccent,
    keepBar: keepBar ?? this.keepBar,
    fpsCounter: fpsCounter ?? this.fpsCounter,
    topBlur: topBlur ?? this.topBlur,
    feedFilters: feedFilters ?? this.feedFilters,
    oldestFirst: oldestFirst ?? this.oldestFirst,
    themeMode: themeMode ?? this.themeMode,
    accentIndex: accentIndex ?? this.accentIndex,
    language: language ?? this.language,
    favorites: favorites ?? this.favorites,
  );
}

class AppPreferencesNotifier extends StateNotifier<AppPreferencesState> {
  AppPreferencesNotifier() : super(const AppPreferencesState()) {
    _load();
  }

  static const _kThemeKey = 'yumehub_theme_mode';
  static const _kAccentKey = 'yumehub_accent_idx';
  static const _kLangKey = 'yumehub_lang';
  static const _kFavKey = 'yumehub_favorites';

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final themeIdx = prefs.getInt(_kThemeKey) ?? 0;
    final accentIdx = prefs.getInt(_kAccentKey) ?? 0;
    final langCode = prefs.getString(_kLangKey) ?? 'system';
    final favs = prefs.getStringList(_kFavKey) ?? const [];
    state = AppPreferencesState(
      workOrder: decodeWorkOrder(prefs.getStringList('yumehub_workOrder')),
      reduceTransparency:
          prefs.getBool('yumehub_reduceTransparency') ??
          state.reduceTransparency,
      liquidGlass: prefs.getBool('yumehub_liquidGlass') ?? state.liquidGlass,
      hdr: prefs.getBool('yumehub_hdr') ?? state.hdr,
      predictiveBack:
          prefs.getBool('yumehub_predictiveBack') ?? state.predictiveBack,
      backProgress:
          prefs.getDouble('yumehub_backProgress') ?? state.backProgress,
      customAccent: prefs.getInt('yumehub_customAccent') ?? state.customAccent,
      keepBar: prefs.getBool('yumehub_keepBar') ?? state.keepBar,
      fpsCounter: prefs.getBool('yumehub_fpsCounter') ?? state.fpsCounter,
      topBlur: prefs.getBool('yumehub_topBlur') ?? state.topBlur,
      feedFilters:
          prefs.getStringList('yumehub_feedFilters') ?? state.feedFilters,
      oldestFirst: prefs.getBool('yumehub_oldestFirst') ?? state.oldestFirst,
      themeMode: AppThemeMode.values[themeIdx.clamp(0, 2)],
      accentIndex: accentIdx.clamp(0, kAccentPalette.length - 1),
      language: switch (langCode) {
        'en' => AppLanguage.en,
        'zh' => AppLanguage.zhHans,
        _ => AppLanguage.system,
      },
      favorites: favs,
    );
  }

  Future<void> setWorkOrder(List<String> value) async {
    state = state.copyWith(workOrder: value);
    await (await SharedPreferences.getInstance()).setStringList(
      'yumehub_workOrder',
      value,
    );
  }

  Future<void> setReduceTransparency(bool value) async {
    state = state.copyWith(reduceTransparency: value);
    await (await SharedPreferences.getInstance()).setBool(
      'yumehub_reduceTransparency',
      value,
    );
  }

  Future<void> setLiquidGlass(bool value) async {
    state = state.copyWith(liquidGlass: value);
    await (await SharedPreferences.getInstance()).setBool(
      'yumehub_liquidGlass',
      value,
    );
  }

  Future<void> setHdr(bool value) async {
    state = state.copyWith(hdr: value);
    await (await SharedPreferences.getInstance()).setBool('yumehub_hdr', value);
  }

  Future<void> setPredictiveBack(bool value) async {
    state = state.copyWith(predictiveBack: value);
    await (await SharedPreferences.getInstance()).setBool(
      'yumehub_predictiveBack',
      value,
    );
  }

  Future<void> setBackProgress(double value) async {
    state = state.copyWith(backProgress: value);
    await (await SharedPreferences.getInstance()).setDouble(
      'yumehub_backProgress',
      value,
    );
  }

  Future<void> setCustomAccent(int value) async {
    state = state.copyWith(customAccent: value);
    await (await SharedPreferences.getInstance()).setInt(
      'yumehub_customAccent',
      value,
    );
  }

  Future<void> setKeepBar(bool value) async {
    state = state.copyWith(keepBar: value);
    await (await SharedPreferences.getInstance()).setBool(
      'yumehub_keepBar',
      value,
    );
  }

  Future<void> setFpsCounter(bool value) async {
    state = state.copyWith(fpsCounter: value);
    await (await SharedPreferences.getInstance()).setBool(
      'yumehub_fpsCounter',
      value,
    );
  }

  Future<void> setTopBlur(bool value) async {
    state = state.copyWith(topBlur: value);
    await (await SharedPreferences.getInstance()).setBool(
      'yumehub_topBlur',
      value,
    );
  }

  Future<void> setFeedFilters(List<String> value) async {
    state = state.copyWith(feedFilters: value);
    await (await SharedPreferences.getInstance()).setStringList(
      'yumehub_feedFilters',
      value,
    );
  }

  Future<void> setOldestFirst(bool value) async {
    state = state.copyWith(oldestFirst: value);
    await (await SharedPreferences.getInstance()).setBool(
      'yumehub_oldestFirst',
      value,
    );
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kThemeKey, mode.index);
  }

  Future<void> setAccentIndex(int idx) async {
    state = state.copyWith(accentIndex: idx, customAccent: -1);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('yumehub_customAccent');
    await prefs.setInt(_kAccentKey, idx);
  }

  Future<void> setLanguage(AppLanguage lang) async {
    state = state.copyWith(language: lang);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kLangKey,
      lang == AppLanguage.zhHans ? 'zh' : lang.name,
    );
  }

  Future<void> setFavorites(List<String> items) async {
    final next = items.toSet().take(25).toList();
    state = state.copyWith(favorites: next);
    await (await SharedPreferences.getInstance()).setStringList(_kFavKey, next);
  }

  Future<void> toggleFavorite(String fullName) async {
    final list = [...state.favorites];
    if (list.contains(fullName)) {
      list.remove(fullName);
    } else {
      list.add(fullName);
    }
    await setFavorites(list);
  }
}

final appPreferencesProvider =
    StateNotifierProvider<AppPreferencesNotifier, AppPreferencesState>(
      (ref) => AppPreferencesNotifier(),
    );

class AuthState {
  const AuthState({
    this.initialized = false,
    this.accounts = const [],
    this.activeLogin,
    this.session = 0,
  });

  final bool initialized;
  final List<GitHubAccount> accounts;
  final String? activeLogin;
  final int session;

  GitHubAccount? get activeAccount {
    if (activeLogin == null) return null;
    for (final a in accounts) {
      if (a.login == activeLogin) return a;
    }
    return accounts.isNotEmpty ? accounts.first : null;
  }

  bool get isLoggedIn => activeAccount != null;

  AuthState copyWith({
    bool? initialized,
    List<GitHubAccount>? accounts,
    String? activeLogin,
    bool clearActive = false,
    int? session,
  }) => AuthState(
    initialized: initialized ?? this.initialized,
    accounts: accounts ?? this.accounts,
    activeLogin: clearActive ? null : (activeLogin ?? this.activeLogin),
    session: session ?? this.session,
  );
}

class AuthNotifier extends StateNotifier<AuthState> {
  @visibleForTesting
  AuthNotifier.withState(this._client, AuthState initial) : super(initial);
  AuthNotifier(this._client) : super(const AuthState()) {
    _restore();
  }

  final GitHubClient _client;
  final _secure = const FlutterSecureStorage();
  static const _kAccountsKey = 'yumehub_accounts';
  static const _kActiveLoginKey = 'yumehub_active_login';
  String _tokenKey(String login) => 'yumehub_token_$login';

  Future<void> _writeToken(String login, String token) async {
    await _secure.write(key: _tokenKey(login), value: token);
    await (await SharedPreferences.getInstance()).remove(
      '${_tokenKey(login)}_fb',
    );
  }

  Future<String?> _readToken(String login) async {
    final key = _tokenKey(login);
    final prefs = await SharedPreferences.getInstance();
    try {
      final stored = await _secure.read(key: key);
      final legacy = prefs.getString('${key}_fb');
      if (legacy != null) {
        if (stored == null) await _secure.write(key: key, value: legacy);
        await prefs.remove('${key}_fb');
      }
      return stored ?? legacy;
    } catch (_) {
      return null;
    }
  }

  Future<void> _deleteToken(String login) async {
    await _secure.delete(key: _tokenKey(login));
    await (await SharedPreferences.getInstance()).remove(
      '${_tokenKey(login)}_fb',
    );
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kAccountsKey);
    final active = prefs.getString(_kActiveLoginKey);
    var accounts = <GitHubAccount>[];
    if (raw != null && raw.isNotEmpty) {
      final list = jsonDecode(raw) as List<dynamic>;
      accounts = list
          .whereType<Map<String, dynamic>>()
          .map(GitHubAccount.fromJson)
          .toList();
    }
    String? activeLogin = active;
    if (activeLogin == null && accounts.isNotEmpty) {
      activeLogin = accounts.first.login;
    }
    if (activeLogin != null) {
      final token = await _readToken(activeLogin);
      if (token != null && token.isNotEmpty) {
        _client.setToken(token);
      } else {
        activeLogin = null;
      }
    }
    state = state.copyWith(
      initialized: true,
      accounts: accounts,
      activeLogin: activeLogin,
      clearActive: activeLogin == null,
    );
  }

  Future<void> signInWithToken(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) throw Exception('Token cannot be empty');
    final user = await GitHubClient(token: trimmed).getCurrentUser();
    final account = GitHubAccount(
      login: user.login,
      avatarUrl: user.avatarUrl,
      name: user.name,
      bio: user.bio,
    );
    await _writeToken(user.login, trimmed);
    final updated = [
      account,
      ...state.accounts.where((a) => a.login != user.login),
    ];
    await _persist(updated, user.login);
    _client.setToken(trimmed);
    state = state.copyWith(
      initialized: true,
      accounts: updated,
      activeLogin: user.login,
      session: state.session + 1,
    );
  }

  Future<void> updateAccount(UserProfile profile) async {
    if (state.activeLogin != profile.login) return;
    final accounts = [
      for (final entry in state.accounts)
        if (entry.login != profile.login)
          entry
        else
          GitHubAccount(
            login: profile.login,
            avatarUrl: profile.avatarUrl,
            name: profile.name,
            bio: profile.bio,
          ),
    ];
    state = state.copyWith(accounts: accounts);
    await _persist(accounts, state.activeLogin);
  }

  Future<void> switchAccount(String login) async {
    final token = await _readToken(login);
    if (token == null || token.isEmpty) return;
    _client.setToken(token);
    await _persist(state.accounts, login);
    state = state.copyWith(activeLogin: login, session: state.session + 1);
  }

  Future<void> signOutActive() async {
    final login = state.activeLogin;
    if (login == null) return;
    await _deleteToken(login);
    final remaining = state.accounts.where((a) => a.login != login).toList();
    final next = remaining.isNotEmpty ? remaining.first.login : null;
    if (next != null) {
      final nextToken = await _readToken(next);
      _client.setToken(nextToken);
    } else {
      _client.setToken(null);
    }
    await _persist(remaining, next);
    state = state.copyWith(
      accounts: remaining,
      activeLogin: next,
      clearActive: next == null,
      session: state.session + 1,
    );
  }

  Future<void> _persist(List<GitHubAccount> accounts, String? active) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kAccountsKey,
      jsonEncode(accounts.map((e) => e.toJson()).toList()),
    );
    if (active != null) {
      await prefs.setString(_kActiveLoginKey, active);
    } else {
      await prefs.remove(_kActiveLoginKey);
    }
  }
}

final githubClientProvider = Provider<GitHubClient>((ref) => GitHubClient());

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>(
  (ref) => AuthNotifier(ref.watch(githubClientProvider)),
);
