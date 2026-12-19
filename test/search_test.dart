import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/search/search_page.dart';
import 'package:yumehub/features/workspaces/source_view.dart';
import 'package:yumehub/features/worklist/work_card.dart';
import 'fixture.dart';

class _SearchApi extends FixtureClient {
  final searches = <String>[];
  final first = Completer<List<RepoItem>>();
  @override
  Future<List<RepoItem>> searchRepositories(
    String query, {
    String sort = 'best-match',
    int page = 1,
  }) async {
    searches.add('$query:$page');
    if (query == 'old') return first.future;
    if (query == 'lots') {
      return [
        for (var i = 0; i < (page == 1 ? 25 : 2); i++)
          RepoItem.fromJson({'full_name': 'org/item${(page - 1) * 24 + i}'}),
      ];
    }
    return [
      RepoItem.fromJson({'full_name': 'org/$query'}),
    ];
  }

  @override
  Future<List<WorkItem>> searchIssues(String query, {int page = 1}) async => [
    WorkItem(
      number: 42,
      title: 'Example work',
      state: 'open',
      authorLogin: 'tester',
      repoFullName: 'example/demo',
      isPullRequest: query.endsWith('is:pr'),
      commentsCount: 3,
    ),
  ];

  @override
  Future<List<UserProfile>> searchUsers(String query, {int page = 1}) async {
    searches.add(query);
    return [
      UserProfile.fromJson({'login': 'someone', 'type': 'Organization'}),
    ];
  }

  @override
  Future<List<CodeHit>> searchCode(String query, {int page = 1}) async {
    searches.add('code $query');
    return [
      CodeHit.fromJson({
        'repository': {'full_name': 'org/repo'},
        'path': 'lib/demo.dart',
        'html_url':
            'https://github.com/org/repo/blob/123abc123abc123abc123abc123abc123abc1234/lib/demo.dart',
        'text_matches': [
          {
            'property': 'content',
            'fragment': 'final value = demo;',
            'matches': [
              {'text': 'demo'},
            ],
          },
        ],
      }),
    ];
  }

  @override
  Future<String> getFileContent(
    String owner,
    String repo,
    String path, {
    String? ref,
  }) async {
    searches.add('$owner/$repo:$ref:$path');
    return [
      for (int i = 1; i <= 5000; i++)
        i == 1500 || i == 3400 ? 'demo hit $i' : 'content $i',
    ].join('\n');
  }
}

void main() {
  testWidgets('Issue and PR search share the full work card and status icon', (
    t,
  ) async {
    await mount(
      t,
      const SearchPage(initialQuery: 'demo'),
      client: _SearchApi(),
    );
    for (final kind in [SearchKind.issues, SearchKind.pulls]) {
      await tap(t, find.byTooltip('筛选'));
      await tap(t, find.text(kind == SearchKind.issues ? '议题' : '拉取请求'));
      expect(
        t.widget<WorkCard>(find.byType(WorkCard)).item.isPullRequest,
        kind == SearchKind.pulls,
      );
      expect(find.text('3 条评论'), findsOneWidget);
      expect(find.byType(WorkStatusIcon), findsOneWidget);
    }
  });
  test('Category-specific qualifiers avoid contradictory search scopes', () {
    expect(
      SearchKind.issues.qualify('repo:o/r is:pr is:open'),
      'repo:o/r is:open is:issue',
    );
    expect(SearchKind.pulls.qualify('is:issue label:bug'), 'label:bug is:pr');
    expect(
      SearchKind.organizations.qualify('flutter type:user'),
      'flutter type:org',
    );
    expect(SearchKind.people.qualify('bob'), 'bob type:user');
  });
  testWidgets('Debounced search ignores stale results and clears on erase', (
    t,
  ) async {
    final api = _SearchApi();
    await mount(t, const SearchPage(), client: api);
    final field = find.byType(EditableText);
    await t.enterText(field, 'old');
    await t.pump(const Duration(milliseconds: 400));
    await t.enterText(field, 'n');
    await t.pump(const Duration(milliseconds: 100));
    await t.enterText(field, 'new');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    api.first.complete([
      RepoItem.fromJson({'full_name': 'org/old'}),
    ]);
    await t.pumpAndSettle();
    expect(api.searches, ['old:1', 'new:1']);
    expect(find.text('org / new'), findsOneWidget);
    expect(find.text('org / old'), findsNothing);
    await t.enterText(field, '');
    await t.pumpAndSettle();
    expect(find.byType(RepositoryResultCard), findsNothing);
  });
  testWidgets(
    'Search filter opens organizations then source at the indexed hit',
    (t) async {
      final api = _SearchApi();
      await mount(t, const SearchPage(initialQuery: 'demo'), client: api);
      await tap(t, find.byTooltip('筛选'));
      await tap(t, find.text('组织'));
      expect(api.searches.last, 'demo type:org');
      expect(find.text('someone'), findsOneWidget);
      await tap(t, find.byTooltip('筛选'));
      await tap(t, find.text('代码'));
      await tap(t, find.text('lib/demo.dart'));
      expect(
        api.searches.last,
        'org/repo:123abc123abc123abc123abc123abc123abc1234:lib/demo.dart',
      );
      expect(find.byType(SourceView), findsOneWidget);
      expect(find.text('demo hit 1500'), findsOneWidget);
      expect(find.text('content 2'), findsNothing);
      await tap(t, find.byTooltip('关闭'));
      await tap(t, find.byTooltip('跳转到行'));
      await t.enterText(find.byType(EditableText), '4500');
      await t.pumpAndSettle();
      await tap(t, find.text('跳转'));
      expect(find.text('content 4500'), findsOneWidget);
    },
  );
  testWidgets(
    'Paged results deduplicate overlaps without requesting the last page twice',
    (t) async {
      final api = _SearchApi();
      await mount(t, const SearchPage(initialQuery: 'lots'), client: api);
      final scroll = t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await t.pumpAndSettle();
      scroll.jumpTo(scroll.maxScrollExtent);
      await t.pumpAndSettle();
      expect(api.searches, ['lots:1', 'lots:2']);
      expect(find.text('org / item24'), findsOneWidget);
      expect(find.text('org / item25'), findsOneWidget);
    },
  );
}
