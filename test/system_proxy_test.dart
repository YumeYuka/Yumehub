import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/core/network/system_proxy.dart';

void main() {
  test('No system proxy or malformed settings leave default routing alone', () {
    for (final config in [
      null,
      {},
      {'host': '', 'port': 80},
      {'host': 'local', 'port': 0},
      {'host': 'local', 'port': 65536},
      {'host': 'local; DIRECT', 'port': 80},
    ]) {
      expect(ProxyRules.parse(config), isNull);
    }
  });
  test(
    'Android VPN proxy applies to GitHub API, images, downloads and web',
    () {
      final rules = ProxyRules.parse({'host': '127.0.0.1', 'port': 8081})!;
      for (final host in [
        'api.github.com',
        'github.com',
        'raw.githubusercontent.com',
        'avatars.githubusercontent.com',
        'release-assets.githubusercontent.com',
      ]) {
        expect(rules.route(Uri.https(host, '/')), 'PROXY 127.0.0.1:8081');
      }
    },
  );
  test(
    'Exclusions respect wildcard and literal boundaries; localhost stays local',
    () {
      final rules = ProxyRules.parse({
        'host': '::1',
        'port': 3128,
        'exclude': ['*.example.org', 'Exact.com', 'test*'],
      })!;
      for (final host in [
        'localhost',
        '127.0.0.1',
        '[::1]',
        'a.example.org',
        'exact.com',
        'test3.org',
      ]) {
        expect(rules.route(Uri.parse('https://$host/')), 'DIRECT');
      }
      for (final host in [
        'example.org',
        'badexample.org',
        'exactxcom',
        'exact.com.other',
      ]) {
        expect(rules.route(Uri.https(host, '/')), 'PROXY [::1]:3128');
      }
    },
  );
  test('iOS protocol endpoints and exclusions stay isolated', () {
    final rules = ProxyRules.parse({
      'http': {'host': 'lan', 'port': 8080, 'excludeSimple': true},
      'https': {
        'host': 'secure',
        'port': 3128,
        'exclude': ['*.example.org'],
      },
    })!;
    expect(
      rules.route(Uri.parse('https://api.github.com')),
      'PROXY secure:3128',
    );
    expect(rules.route(Uri.parse('http://api.github.com')), 'PROXY lan:8080');
    expect(rules.route(Uri.parse('http://printer')), 'DIRECT');
    expect(rules.route(Uri.parse('https://foo.example.org')), 'DIRECT');
    expect(rules.route(Uri.parse('http://foo.example.org')), 'PROXY lan:8080');
    expect(rules.route(Uri.parse('file:///README.md')), 'DIRECT');
    final single = ProxyRules.parse({
      'https': {'host': 'secure', 'port': 3128},
      'http': {'host': 'missing-port'},
    })!;
    expect(single.route(Uri.parse('http://github.com')), 'DIRECT');
    expect(single.route(Uri.parse('https://github.com')), 'PROXY secure:3128');
  });
}
