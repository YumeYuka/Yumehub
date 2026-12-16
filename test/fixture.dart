import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/api/github_client.dart';
import 'package:yumehub/data/models/github_models.dart';

class FixtureClient extends GitHubClient {
  String displayName = 'Example';
  final links = <String>[];
  @override
  Future<UserProfile> getCurrentUser() async => UserProfile.fromJson({
    'login': 'example',
    'name': displayName,
    'followers': 4,
    'following': 1,
    'public_repos': 21,
  });
  @override
  Future<UserProfile> updateProfile({
    String? name,
    String? bio,
    String? company,
    String? location,
    String? blog,
    String? email,
    String? twitter,
    bool? hireable,
  }) async {
    if (failWrite) throw StateError('offline');
    displayName = name ?? displayName;
    return getCurrentUser();
  }

  @override
  Future<List<String>> socialLinks() async => links.toList();
  @override
  Future<void> changeSocialLink(String url, {required bool add}) async {
    if (add) {
      links.add(url);
    } else {
      links.remove(url);
    }
  }

  @override
  Future<String?> getReadme(String owner, String repo) async =>
      '# Example 👋\n\nFlutter **preview**';
  Map<String, dynamic> get dashboardData {
    const repo = {
      'owner': {'login': 'example'},
      'name': 'demo',
      'description': 'Sample repository',
    };
    const star = {
      'identifier': 'star',
      '__typename': 'StarredRepositoryFeedItem',
      'createdAt': '2026-12-01T13:00:00Z',
      'actor': {'login': 'tester'},
      'repository': repo,
    };
    return {
      'viewer': {
        'dashboard': {
          'feed': {
            'items': {
              'pageInfo': {'hasNextPage': false},
              'nodes': [
                {
                  'identifier': 'release',
                  '__typename': 'PublishedReleaseFeedItem',
                  'actor': {'login': 'tester'},
                  'createdAt': '2026-12-02T12:00:00Z',
                  'release': {
                    'repository': repo,
                    'tagName': 'v1.3.13',
                    'shortDescriptionHTML':
                        '<b>Release notes</b> &amp; changes',
                  },
                  'relatedItems': [star],
                },
                star,
              ],
            },
          },
        },
      },
    };
  }

  Map<String, dynamic> get contributions => {
    'user': {
      'contributionsCollection': {
        'contributionYears': [2026, 2025],
        'totalCommitContributions': 95,
        'totalIssueContributions': 2,
        'contributionCalendar': {
          'totalContributions': 112,
          'weeks': [
            for (var w = 0; w < 53; w++)
              {
                'contributionDays': [
                  for (var d = 0; d < 7; d++)
                    {
                      'date': DateTime.utc(
                        2025,
                        12,
                        14 + w * 7 + d,
                      ).toIso8601String().substring(0, 10),
                      'contributionCount': (w * 7 + d) % 13 == 0 ? 4 : 0,
                      'contributionLevel': (w * 7 + d) % 13 == 0
                          ? 'SECOND_QUARTILE'
                          : 'NONE',
                    },
                ],
              },
          ],
        },
      },
    },
  };
  bool failRead = false, failWrite = false;
  final calls = <Map<String, dynamic>>[];
  @override
  Future<List<RepoItem>> searchRepositories(
    String query, {
    String sort = 'best-match',
    int page = 1,
  }) async => [
    RepoItem.fromJson({'full_name': 'example/$query'}),
  ];
  @override
  Future<Map<String, dynamic>> queryGraph(
    String query, [
    Map<String, dynamic> variables = const {},
  ]) async {
    calls.add(variables);
    if (query.contains('query Feed(')) return dashboardData;
    if (query.contains('query Profile(')) {
      return {
        'user': {
          'repositories': {'totalCount': 21},
          'starredRepositories': {'totalCount': 43},
          'organizations': {'totalCount': 2},
        },
      };
    }
    if (query.contains('StatusOrganizations')) {
      return {
        'viewer': {
          'organizations': {'nodes': []},
        },
      };
    }
    if (query.contains('mutation Status(')) {
      return {
        'changeUserStatus': {'status': variables['input']},
      };
    }
    if (query.contains('contributionsCollection')) return contributions;
    if (query.contains('mutation')) {
      final action = RegExp(
        r'markNotificationAs\w+',
      ).firstMatch(query)!.group(0)!;
      return {
        action: {'success': !failWrite},
      };
    }
    if (failRead) throw StateError('offline');
    final statuses = variables['filterBy']['statuses'] as List;
    return {
      'viewer': {
        'notificationThreads': {
          'pageInfo': {'hasNextPage': false},
          'nodes': [
            for (final status in statuses)
              {
                'id': status,
                'title': 'Message-$status',
                'reason': status == 'READ' ? 'COMMENT' : 'MENTION',
                'isUnread': status == 'UNREAD',
                'list': {
                  'owner': {'login': 'example'},
                  'name': 'demo',
                },
                'subject': {
                  '__typename': 'Issue',
                  'url': 'https://github.com/example/demo/issues/12',
                },
              },
          ],
        },
      },
    };
  }
}

Future<FixtureClient> mount(
  WidgetTester t,
  Widget child, {
  FixtureClient? client,
  bool reset = true,
}) async {
  if (reset) SharedPreferences.setMockInitialValues({'yumehub_lang':'zh'});
  final api = client ?? FixtureClient();
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        githubClientProvider.overrideWithValue(api),
        authProvider.overrideWith(
          (ref) => AuthNotifier.withState(
            api,
            const AuthState(
              initialized: true,
              activeLogin: "example",
              accounts: [
                GitHubAccount(login: "example", avatarUrl: "", name: "Example"),
              ],
            ),
          ),
        ),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

Future<void> tap(WidgetTester t, Finder target) async {
  await t.tap(target);
  await t.pumpAndSettle();
}
