import 'package:yumehub/features/workdetail/work_detail_page.dart';
// Standalone, unauthenticated read-only checks. Never read user account storage.
import 'dart:io';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:yumehub/features/repository/repository_page.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:yumehub/features/worklist/work_list_page.dart';
import 'package:yumehub/features/workspaces/workspaces_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/features/search/search_page.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/features/markdown/documents.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:yumehub/core/network/system_proxy.dart';
import 'package:yumehub/data/api/github_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = 'https://api.github.com/users/octocat';
  final results = <String>[];
  Future<void> check(String label, Future<String> Function() action) async {
    final watch = Stopwatch()..start();
    String result;
    try {
      result = await action().timeout(const Duration(seconds: 15));
    } catch (e) {
      result = e is DioException
          ? '${e.type.name} ${e.response?.statusCode ?? e.error?.runtimeType}'
          : '${e.runtimeType}';
    }
    final line = '$label: $result (${watch.elapsedMilliseconds}ms)';
    debugPrint('NetworkProbe $line');
    results.add(line);
  }

  Future<String> get(String uri) async {
    final response = await Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 8),
      ),
    ).get<List<int>>(uri, options: Options(responseType: ResponseType.bytes));
    return '${response.statusCode} ${response.data!.length} bytes';
  }

  final baseline = Dio(BaseOptions(connectTimeout: const Duration(seconds: 5)));
  final before = check(
    'Default Dio',
    () async => '${(await baseline.get(url)).statusCode}',
  );
  await Future<void>.delayed(const Duration(milliseconds: 200));
  await SystemProxy.install();
  results.add(
    HttpClient.findProxyFromEnvironment(Uri.parse(url)).startsWith('PROXY')
        ? 'System proxy active'
        : 'Direct',
  );
  await Future.wait([
    before,
    check(
      'GitHubClient',
      () async => (await GitHubClient().getUser('octocat')).login,
    ),
    check('GitHub web', () => get('https://github.com/robots.txt')),
    check(
      'Avatar',
      () => get('https://avatars.githubusercontent.com/u/583231?v=4'),
    ),
    check('Image cache download', () async {
      final file = await DefaultCacheManager().downloadFile(
        'https://avatars.githubusercontent.com/u/583231?v=4&s=120',
        force: true,
      );
      return '${await file.file.length()} bytes';
    }),
    check(
      'README',
      () => get(
        'https://raw.githubusercontent.com/flutter/flutter/master/README.md',
      ),
    ),
    check(
      'REST search',
      () async => (await GitHubClient().searchRepositories(
        'repo:flutter/flutter',
      )).first.fullName,
    ),
  ]);
  final api = GitHubClient();
  runApp(
    ProviderScope(
      overrides: [
        githubClientProvider.overrideWithValue(api),
        authProvider.overrideWith(
          (ref) =>
              AuthNotifier.withState(api, const AuthState(initialized: true)),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildYumehubTheme(isDark: false, accent: kAccentPalette.first),
        home: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(title: const Text('GitHub connectivity')),
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                for (final entry in const {
                  'flutter/flutter': RepositoryPage(
                    owner: 'flutter',
                    repo: 'flutter',
                  ),
                  'Public repository search': SearchPage(
                    initialQuery: 'repo:flutter/flutter',
                  ),
                  'Public profile': ProfilePage(login: 'FengYing1314'),
                  'Profile: anuraghazra': ProfilePage(login: 'anuraghazra'),
                  'Profile: DenverCoder1': ProfilePage(login: 'DenverCoder1'),
                  'Saved documents': OfflineLibrary(),
                  'Empty search': SearchPage(),
                  'Workspace': WorkspacesPage(
                    owner: 'flutter',
                    repo: 'flutter',
                    defaultBranch: 'master',
                  ),
                  'Readme': FileViewerPage(
                    owner: 'flutter',
                    repo: 'flutter',
                    branch: 'master',
                    path: 'README.md',
                  ),
                  'Issues': WorkListPage(
                    owner: 'flutter',
                    repo: 'flutter',
                    isPullRequest: false,
                  ),
                  'Pull requests': WorkListPage(
                    owner: 'flutter',
                    repo: 'flutter',
                    isPullRequest: true,
                  ),
                  'Issue #198775': WorkDetailPage(
                    owner: 'flutter',
                    repo: 'flutter',
                    number: 198775,
                    isPullRequest: false,
                  ),
                  'PR #198777': WorkDetailPage(
                    owner: 'flutter',
                    repo: 'flutter',
                    number: 198777,
                    isPullRequest: true,
                  ),
                }.entries)
                  ListTile(
                    title: Text(entry.key),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MoePageRoute(builder: (_) => entry.value),
                    ),
                  ),
                for (final line in results) ListTile(title: Text(line)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
