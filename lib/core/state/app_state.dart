import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/core/locale/app_strings.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/api/github_client.dart';
import 'package:yumehub/data/models/github_models.dart';

class AppPreferencesState {
  const AppPreferencesState({
    this.themeMode = AppThemeMode.system,
    this.accentIndex = 0,
    this.language = AppLanguage.zhHans,
    this.favorites = const [],
  });

  final AppThemeMode themeMode;
  final int accentIndex;
  final AppLanguage language;
  final List<String> favorites; // e.g. ["flutter/flutter", "torvalds/linux"]

  Color get accentColor =>
      kAccentPalette[accentIndex.clamp(0, kAccentPalette.length - 1)];

  AppStrings get strings => AppStrings(language);

  AppPreferencesState copyWith({
    AppThemeMode? themeMode,
    int? accentIndex,
    AppLanguage? language,
    List<String>? favorites,
  }) =>
      AppPreferencesState(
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
    final langCode = prefs.getString(_kLangKey) ?? 'zh';
    final favs = prefs.getStringList(_kFavKey) ?? const [];
    state = AppPreferencesState(
      themeMode: AppThemeMode.values[themeIdx.clamp(0, 2)],
      accentIndex: accentIdx.clamp(0, kAccentPalette.length - 1),
      language: langCode == 'en' ? AppLanguage.en : AppLanguage.zhHans,
      favorites: favs,
    );
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kThemeKey, mode.index);
  }

  Future<void> setAccentIndex(int idx) async {
    state = state.copyWith(accentIndex: idx);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kAccentKey, idx);
  }

  Future<void> setLanguage(AppLanguage lang) async {
    state = state.copyWith(language: lang);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLangKey, lang == AppLanguage.en ? 'en' : 'zh');
  }

  Future<void> toggleFavorite(String fullName) async {
    final list = [...state.favorites];
    if (list.contains(fullName)) {
      list.remove(fullName);
    } else {
      list.add(fullName);
    }
    state = state.copyWith(favorites: list);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kFavKey, list);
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
  }) =>
      AuthState(
        initialized: initialized ?? this.initialized,
        accounts: accounts ?? this.accounts,
        activeLogin: clearActive ? null : (activeLogin ?? this.activeLogin),
        session: session ?? this.session,
      );
}

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier(this._client) : super(const AuthState()) {
    _restore();
  }

  final GitHubClient _client;
  final _secure = const FlutterSecureStorage();
  static const _kAccountsKey = 'yumehub_accounts';
  static const _kActiveLoginKey = 'yumehub_active_login';

  String _tokenKey(String login) => 'yumehub_token_$login';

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
      final token = await _secure.read(key: _tokenKey(activeLogin));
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
    _client.setToken(trimmed);
    final user = await _client.getCurrentUser();
    final account = GitHubAccount(
      login: user.login,
      avatarUrl: user.avatarUrl,
      name: user.name,
      bio: user.bio,
    );
    await _secure.write(key: _tokenKey(user.login), value: trimmed);
    final updated = [
      account,
      ...state.accounts.where((a) => a.login != user.login),
    ];
    await _persist(updated, user.login);
    state = state.copyWith(
      initialized: true,
      accounts: updated,
      activeLogin: user.login,
      session: state.session + 1,
    );
  }

  Future<void> switchAccount(String login) async {
    final token = await _secure.read(key: _tokenKey(login));
    if (token == null || token.isEmpty) return;
    _client.setToken(token);
    await _persist(state.accounts, login);
    state = state.copyWith(
      activeLogin: login,
      session: state.session + 1,
    );
  }

  Future<void> signOutActive() async {
    final login = state.activeLogin;
    if (login == null) return;
    await _secure.delete(key: _tokenKey(login));
    final remaining = state.accounts.where((a) => a.login != login).toList();
    final next = remaining.isNotEmpty ? remaining.first.login : null;
    if (next != null) {
      final nextToken = await _secure.read(key: _tokenKey(next));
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
