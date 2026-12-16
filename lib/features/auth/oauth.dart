import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

/// One browser authorization attempt. Never store the verifier or code on disk.
class OAuthAttempt {
  OAuthAttempt(this.redirect) : state = _random(), verifier = _random();
  final Uri redirect;
  final String state, verifier;
  static String _random() {
    final random = Random.secure();
    return base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  String get challenge => base64Url
      .encode(sha256.convert(ascii.encode(verifier)).bytes)
      .replaceAll('=', '');
  Uri authorize(String clientId, String scope) =>
      Uri.https('github.com', '/login/oauth/authorize', {
        'client_id': clientId,
        'redirect_uri': redirect.toString(),
        'scope': scope,
        'allow_signup': 'false',
        'state': state,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
      });
  String accept(String callback) {
    final uri = Uri.tryParse(callback);
    if (uri == null ||
        uri.scheme != redirect.scheme ||
        uri.authority != redirect.authority ||
        uri.path != redirect.path ||
        uri.hasFragment ||
        uri.queryParametersAll['state']?.length != 1 ||
        uri.queryParameters['state'] != state) {
      throw const FormatException('Unexpected sign-in callback');
    }
    if (uri.queryParameters['error'] == 'access_denied') {
      throw PlatformException(code: 'CANCELED');
    }
    final codes = uri.queryParametersAll['code'];
    if (uri.queryParameters.containsKey('error') ||
        codes == null ||
        codes.length != 1 ||
        codes.single.trim().isEmpty) {
      throw const FormatException('Authorization failed');
    }
    return codes.single;
  }
}

String? signInError(Object error, bool zh) {
  if (error is PlatformException && error.code == 'CANCELED') return null;
  if (error is DioException) {
    final status = error.response?.statusCode;
    if (status == 401) {
      return zh
          ? 'GitHub 未接受凭据，请重新授权或检查令牌。'
          : 'GitHub rejected the credentials. Sign in again or check the token.';
    }
    if (status == 403 || status == 429) {
      return zh
          ? 'GitHub 暂时限制访问，请检查权限或稍后重试。'
          : 'Access restricted. Check permissions or try again later.';
    }
    if (error.type == DioExceptionType.badCertificate) {
      return zh
          ? '无法验证 GitHub 证书，请检查系统时间和网络。'
          : 'Cannot verify the GitHub certificate. Check the clock and network.';
    }
    if (status == null) {
      return zh
          ? '无法连接 GitHub，请检查网络和系统代理后重试。'
          : 'Cannot reach GitHub. Check your connection and system proxy.';
    }
  }
  if (error is FormatException) {
    return zh
        ? '授权回调无效，请重新登录并选择 Yumehub Flutter 打开。'
        : 'Invalid callback. Sign in again and open with Yumehub Flutter.';
  }
  return zh ? '登录未完成，请稍后重试。' : 'Sign-in failed. Please try again.';
}
