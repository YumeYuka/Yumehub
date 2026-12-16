import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/data/api/github_client.dart';
import 'package:yumehub/features/auth/login_page.dart';
import 'package:yumehub/features/auth/oauth.dart';

void main() {
  testWidgets('Sign-in remains available without OAuth configuration', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({'yumehub_lang': 'zh'});
    await t.pumpWidget(
      const ProviderScope(child: MaterialApp(home: LoginPage())),
    );
    await t.pump();
    final button = find.byType(FilledButton);
    expect(button, findsOneWidget);
    if (GitHubAuthConstants.oauthConfigured) {
      expect(find.text('继续'), findsOneWidget);
      return;
    }
    expect(find.text('使用 Personal Access Token 登录'), findsOneWidget);
    await t.tap(button);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(t.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
  });

  final redirect = Uri.parse('example://auth/callback');
  test(
    'Each sign-in has its own state and S256 challenge, not the verifier',
    () {
      final a = OAuthAttempt(redirect), b = OAuthAttempt(redirect);
      final params = a.authorize('client', 'repo').queryParameters;
      expect(a.state, isNot(b.state));
      expect(a.verifier, isNot(b.verifier));
      expect(a.verifier.length, 43);
      expect(params.values, isNot(contains(a.verifier)));
      expect(params['code_challenge_method'], 'S256');
      expect(
        params['code_challenge'],
        base64Url
            .encode(sha256.convert(ascii.encode(a.verifier)).bytes)
            .replaceAll('=', ''),
      );
      expect(a.accept('$redirect?state=${a.state}&code=example'), 'example');
    },
  );
  test('Foreign, stale or ambiguous callbacks never reach token exchange', () {
    final a = OAuthAttempt(redirect);
    for (final url in [
      'example://other/callback?state=${a.state}&code=c',
      '$redirect?state=old&code=c',
      '$redirect?code=c',
      '$redirect?state=${a.state}&code=c&code=d',
      '$redirect?state=${a.state}&state=b&code=c',
      '$redirect?state=${a.state}&error=unknown&code=c',
    ]) {
      expect(() => a.accept(url), throwsFormatException);
    }
  });
  test(
    'Sign-in errors distinguish networking from auth without leaking messages',
    () {
      final request = RequestOptions(
        path: 'https://example.test/?code=private',
      );
      expect(
        signInError(DioException(requestOptions: request), true),
        contains('系统代理'),
      );
      expect(
        signInError(
          DioException(
            requestOptions: request,
            response: Response(requestOptions: request, statusCode: 401),
          ),
          true,
        ),
        contains('凭据'),
      );
      expect(signInError(PlatformException(code: 'CANCELED'), true), isNull);
      expect(
        signInError(Exception('private'), false),
        isNot(contains('private')),
      );
    },
  );
}
