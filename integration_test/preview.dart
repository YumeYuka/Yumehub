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
  runApp(
    previewApp(
      const Duration(milliseconds: int.fromEnvironment('PREVIEW_DELAY_MS')),
    ),
  );
}

Widget previewApp(Duration delay) {
  SharedPreferences.setMockInitialValues({
    'yumehub_lang': 'zh',
    if (const bool.fromEnvironment('PREVIEW_GLASS')) ...{
      'yumehub_reduceTransparency': false,
      'yumehub_liquidGlass': true,
    },
  });
  final client = _PreviewClient(delay);
  return ProviderScope(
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
  );
}

// Opt into visible waits when comparing loading and loaded states on-device.
class _PreviewClient extends FixtureClient {
  _PreviewClient(this.delay);
  final Duration delay;
  final _stars = {'demo', 'widgets', 'handbook', 'sunrise', 'toolkit'};
  final _groups = <String, Set<String>>{
    'widgets': {'example-one'},
  };
  @override
  Future<void> setStarred(String owner, String repo, bool star) async {
    if (star) {
      _stars.add(repo);
    } else {
      _stars.remove(repo);
      _groups.remove(repo);
    }
  }

  final _lists = <Map<String, dynamic>>[
    {
      'id': 'example-one',
      'name': 'Flutter',
      'slug': 'flutter',
      'description': 'Mobile widgets',
      'items': {'totalCount': 1},
    },
  ];

  @override
  Future<List<RepoItem>> getMyRepos({int page = 1}) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return [
      for (final name in ['demo', 'widgets', 'handbook', 'sunrise', 'toolkit'])
        _repo('example', name),
    ];
  }

  @override
  Future<List<RepoItem>> getMyReposByType(String type, {int page = 1}) async {
    final items = await getMyRepos(page: page);
    return type == 'member' || type == 'private' ? [] : items;
  }

  @override
  Future<List<RepoItem>> getStarredRepos(String? login, {int page = 1}) =>
      getMyRepos(page: page);

  @override
  Future<List<RepoItem>> getUserRepos(String login, {int page = 1}) =>
      getMyRepos(page: page);

  @override
  Future<List<WorkItem>> searchIssues(String query, {int page = 1}) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    final pull = query.contains('is:pr');
    return [
      WorkItem(
        number: 42,
        title: pull
            ? 'Improve loading transitions'
            : 'Retain rows while refreshing',
        state: 'open',
        isPullRequest: pull,
        authorLogin: 'example',
        repoFullName: 'example/demo',
        commentsCount: 3,
      ),
    ];
  }

  @override
  Future<RepoItem> getRepository(String owner, String repo) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return _repo(owner, repo).copyWith(viewerHasStarred: _stars.contains(repo));
  }

  RepoItem _repo(String owner, String name) => RepoItem.fromJson({
    'full_name': '$owner/$name',
    'language': 'Dart',
    'description': 'Sample repository · Flutter preview',
    'stargazers_count': 125,
    'forks_count': 19,
    'open_issues_count': 21,
  });
  @override
  Future<Map<String, int>> repositoryCounts(String owner, String repo) async =>
      {'pullRequests': 3, 'releases': 2};
  @override
  Future<String?> getReadme(String owner, String repo) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay + delay ~/ 2);
    return super.getReadme(owner, repo);
  }

  @override
  Future<Map<String, dynamic>> queryGraph(
    String query, [
    Map<String, dynamic> variables = const {},
  ]) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (query.contains('RepositoryUserLists') ||
        query.contains('UpdateUserListsForItem')) {
      final write = query.contains('UpdateUserListsForItem');
      final name =
          (write ? variables['input']['itemId'] : variables['name']) as String;
      if (write) {
        _groups[name] = Set<String>.from(variables['input']['listIds']);
      }
      final item = {
        'id': name,
        'lists': {
          'nodes': [
            for (final id in _groups[name] ?? const <String>{}) {'id': id},
          ],
          'pageInfo': {'hasNextPage': false},
        },
      };
      return write
          ? {
              'updateUserListsForItem': {'item': item},
            }
          : {'repository': item};
    }
    if (query.contains('query UserLists(')) {
      return {
        'user': {
          'lists': {
            'nodes': [
              for (final group in _lists)
                {
                  ...group,
                  'items': {
                    'totalCount': _groups.values
                        .where((ids) => ids.contains(group['id']))
                        .length,
                  },
                },
            ],
            'pageInfo': {'hasNextPage': false},
          },
        },
      };
    }
    if (query.contains('mutation CreateNewList(')) {
      final id = _lists.length;
      final item = {
        'name': variables['input']['name'],
        'slug': 'sample-$id',
        'id': 'new-$id',
        'items': {'totalCount': 0},
      };
      _lists.add(item);
      return {
        'createUserList': {'list': item},
      };
    }
    if (query.contains('query FetchList(')) {
      return {
        'list': {
          'items': {
            'pageInfo': {'hasNextPage': false},
            'nodes': [
              for (final entry in _groups.entries)
                if (entry.value.contains(
                  _lists.firstWhere(
                    (g) => g['slug'] == variables['slug'],
                  )['id'],
                ))
                  {
                    'owner': {'login': 'example'},
                    'name': entry.key,
                    'primaryLanguage': {'name': 'Dart'},
                  },
            ],
          },
        },
      };
    }
    if (query.contains('ExploreFilterLanguages')) {
      return {
        'programmingLanguages': [
          for (final name in [
            'Dart',
            'Go',
            'Kotlin',
            'Python',
            'Rust',
            'Swift',
            'TypeScript',
          ])
            {'name': name},
        ],
        'spokenLanguages': [
          {'code': 'zh', 'name': 'Chinese'},
          {'code': 'en', 'name': 'English'},
        ],
      };
    }
    if (query.contains('ExploreTrending') || query.contains('AwesomeTopics')) {
      final nodes = [
        for (final name in [
          'demo',
          'widgets',
          'handbook',
          'sunrise',
          'toolkit',
        ])
          {
            'owner': {'login': 'example'},
            'name': name,
            'description': 'Sample repository · Flutter preview',
            'primaryLanguage': {'name': variables['language'] ?? 'Dart'},
            'stargazerCount': 125,
            'forkCount': 19,
          },
      ];
      final connection = {
        'nodes': nodes,
        'pageInfo': {'hasNextPage': false},
      };
      return {
        'trendingRepositories': nodes,
        'search': connection,
        'topic': {'repositories': connection},
      };
    }
    final result = await super.queryGraph(query, variables);
    if (query.contains('query NotificationsQuery')) {
      for (final row
          in result['viewer']['notificationThreads']['nodes'] as List) {
        row['summaryItemAuthor'] = {'login': 'tester'};
        row['lastUpdatedAt'] = DateTime.now()
            .toUtc()
            .subtract(const Duration(minutes: 12))
            .toIso8601String();
      }
    }
    return result;
  }

  @override
  Future<UserProfile> getCurrentUser() async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return super.getCurrentUser();
  }

  @override
  Future<List<RepoItem>> searchRepositories(
    String query, {
    String sort = 'best-match',
    int page = 1,
  }) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return super.searchRepositories(query, sort: sort, page: page);
  }
}
