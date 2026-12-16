// Run only as a separate, offline UI fixture APK. No production accounts.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/main.dart' show YumehubApp;
import '../test/fixture.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({'yumehub_lang':'zh'});
  final client = FixtureClient();
  runApp(
    ProviderScope(
      overrides: [
        githubClientProvider.overrideWithValue(client),
        authProvider.overrideWith(
          (ref) => AuthNotifier.withState(
            client,
            const AuthState(
              initialized: true,
              activeLogin: 'example',
              accounts: [
                GitHubAccount(login: 'example', name: 'Example', avatarUrl: ''),
              ],
            ),
          ),
        ),
      ],
      child: const YumehubApp(),
    ),
  );
}
