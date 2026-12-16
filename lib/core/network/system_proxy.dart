import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// HttpClient's proxy selector is synchronous. Keep a local snapshot from the
/// platform so existing Dio, package:http, and image-cache clients follow it.
class SystemProxy extends HttpOverrides with WidgetsBindingObserver {
  static const _channel = MethodChannel('yumehub/network');
  static SystemProxy? _instance;
  ProxyRules? _rules;
  int _revision = 0;

  static Future<void> install() async {
    if (!(Platform.isAndroid || Platform.isIOS) || _instance != null) return;
    final proxy = SystemProxy();
    _instance = proxy;
    WidgetsBinding.instance.addObserver(proxy);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') {
        proxy._revision++;
        proxy._rules = ProxyRules.parse(call.arguments);
      }
    });
    HttpOverrides.global = proxy;
    await proxy._refresh();
  }

  Future<void> _refresh() async {
    final revision = ++_revision;
    try {
      final value = await _channel
          .invokeMethod<Object?>('current')
          .timeout(const Duration(seconds: 2));
      if (revision == _revision) _rules = ProxyRules.parse(value);
    } on MissingPluginException {
      /* No supported proxy interface on this platform. */
    } on PlatformException {
      /* Keep the last valid snapshot. */
    } on TimeoutException {
      /* Do not block application startup. */
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) =>
      _rules?.route(url) ?? super.findProxyFromEnvironment(url, environment);
}

// Public because ProxyRules exposes no private endpoint type.
class ProxyRules {
  const ProxyRules._(this.http, this.https);
  final ProxyEndpoint? http, https;

  static ProxyRules? parse(Object? settings) {
    if (settings is! Map) return null;
    // Android publishes one shared proxy. iOS can publish a different
    // endpoint and bypass list for each protocol.
    final shared = ProxyEndpoint.parse(settings);
    final http = shared ?? ProxyEndpoint.parse(settings['http']);
    final https = shared ?? ProxyEndpoint.parse(settings['https']);
    if (http == null && https == null) return null;
    return ProxyRules._(http, https);
  }

  String route(Uri url) => switch (url.scheme) {
    'http' => http?.route(url) ?? 'DIRECT',
    'https' => https?.route(url) ?? 'DIRECT',
    _ => 'DIRECT',
  };
}

class ProxyEndpoint {
  const ProxyEndpoint(this.directive, this.excluded, this.excludeSimple);
  final bool excludeSimple;
  final String directive;
  final List<RegExp> excluded;
  static ProxyEndpoint? parse(Object? settings) {
    if (settings is! Map) return null;
    final host = settings['host'], port = settings['port'];
    if (host is! String ||
        host.isEmpty ||
        port is! int ||
        port < 1 ||
        port > 65535) {
      return null;
    }
    final literal = InternetAddress.tryParse(host);
    if (literal == null && !RegExp(r'^[a-zA-Z0-9.-]+$').hasMatch(host)) {
      return null;
    }
    final address = literal?.type == InternetAddressType.IPv6
        ? '[$host]'
        : host;
    final exclusions = settings['exclude'];
    final patterns = exclusions is List
        ? exclusions.whereType<String>()
        : const <String>[];
    final rules = [
      for (final pattern in patterns)
        if (pattern.trim().isNotEmpty)
          RegExp(
            '^${pattern.trim().split('*').map(RegExp.escape).join('.*')}\$',
            caseSensitive: false,
          ),
    ];
    return ProxyEndpoint(
      'PROXY $address:$port',
      rules,
      settings['excludeSimple'] == true,
    );
  }

  String route(Uri url) {
    final host = url.host;
    if (host.isEmpty ||
        (excludeSimple && !host.contains('.') && !host.contains(':')) ||
        host == 'localhost' ||
        host.endsWith('.localhost') ||
        InternetAddress.tryParse(host)?.isLoopback == true ||
        excluded.any((rule) => rule.hasMatch(host))) {
      return 'DIRECT';
    }
    return directive;
  }
}
