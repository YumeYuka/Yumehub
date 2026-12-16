import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/data/api/work_list.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/worklist/work_list_page.dart';
import 'package:yumehub/features/worklist/my_work_page.dart';
import 'package:yumehub/features/worklist/issue_composer.dart';
import 'fixture.dart';

WorkItem work(
  int n, {
  String repo = 'example/demo',
  bool pull = false,
  String? title,
}) => WorkItem.fromJson({
  'number': n,
  'title': title ?? 'Item $n',
  'comments': 4,
  'user': {'login': 'example'},
  if (pull) 'pull_request': <String, dynamic>{},
}, fallbackRepo: repo);

class WorkApi extends FixtureClient {
  final queries = <String>[];
  bool graph = false, timeout = false;
  final first = Completer<List<WorkItem>>();
  final writes = <Map>[];
  @override
  bool get authenticated => graph;
  @override
  Future<List<WorkItem>> searchIssues(String query, {int page = 1}) async {
    queries.add('$page:$query');
    if (query.contains('"old"')) return first.future;
    if (query.contains('"new"')) return [work(9, title: 'New result')];
    if (!query.contains('repo:')) {
      return [
        work(1, repo: 'a/one', title: 'Personal A'),
        work(1, repo: 'b/two', title: 'Personal B'),
      ];
    }
    if (page == 2) {
      if (failRead) throw StateError('offline');
      return [work(25), work(26)];
    }
    return [
      for (int i = 1; i <= 25; i++) work(i, pull: query.contains('is:pr')),
    ];
  }

  @override
  Future<List<String>> workOptions(
    String owner,
    String repo, {
    required bool labels,
  }) async => labels ? ['platform: android', 'easy'] : ['v1.0'];
  @override
  Future<List<String>> getBranches(
    String owner,
    String repo, {
    int page = 1,
  }) async => ['main', 'feature/one'];
  @override
  Future<WorkItem> createIssue(
    String owner,
    String repo,
    String title,
    String body,
  ) async {
    writes.add({'title': title, 'body': body});
    return work(3);
  }

  @override
  Future<WorkItem> createPull(
    String owner,
    String repo, {
    required String title,
    required String body,
    required String head,
    required String base,
    required bool draft,
  }) async {
    writes.add({
      'title': title,
      'body': body,
      'head': head,
      'base': base,
      'draft': draft,
    });
    if (timeout) {
      throw DioException(
        requestOptions: RequestOptions(),
        type: DioExceptionType.receiveTimeout,
      );
    }
    return work(4, pull: true);
  }

  @override
  Future<Map<String, dynamic>> queryGraph(
    String query, [
    Map<String, dynamic> variables = const {},
  ]) async {
    calls.add(variables);
    queries.add(query);
    if (query.contains('IssueCreationOptions')) {
      return {
        'repository': {
          'id': 'R1',
          'issueTemplates': [
            {
              'name': 'Bug report',
              'title': 'Bug title',
              'body': 'Describe',
              'labels': {
                'nodes': [
                  {'id': 'L1', 'name': 'bug'},
                ],
              },
              'assignees': {
                'nodes': [
                  {'id': 'U1', 'login': 'alice'},
                ],
              },
            },
          ],
        },
      };
    }
    if (query.contains('mutation CreateIssue')) {
      writes.add(variables['input']);
      return {
        'createIssue': {
          'issue': {'number': 10, 'title': 'Bug title'},
        },
      };
    }
    if (query.contains('WorkRows') || query.contains('WorkSearch')) {
      final connection = {
        'nodes': [
          {
            '__typename': 'PullRequest',
            'number': 1,
            'title': 'Graph pull',
            'state': 'MERGED',
            'merged': true,
            'totalCommentsCount': 7,
            'repository': {'nameWithOwner': 'example/demo'},
            'participants': {'totalCount': 3, 'nodes': []},
          },
        ],
        'pageInfo': {
          'hasNextPage': variables['after'] == null,
          'endCursor': 'after-1',
        },
      };
      return query.contains('WorkRows')
          ? {
              'repository': {'pullRequests': connection},
            }
          : {'search': connection};
    }
    throw StateError('Unexpected operation');
  }
}

const issues = WorkListPage(
  owner: 'example',
  repo: 'demo',
  isPullRequest: false,
);
Widget composer(bool pull) => Builder(
  builder: (context) => TextButton(
    onPressed: () {
      if (pull) {
        composePull(context, 'example', 'demo', 'main');
      } else {
        composeIssue(context, 'example', 'demo');
      }
    },
    child: const Text('Open'),
  ),
);
void main() {
  test(
    'Moe qualifiers separate personal scopes, drafts, reviews and escaped issue titles',
    () {
      final filter = WorkFilter(
        state: WorkState.closed,
        scope: WorkScope.assignee,
        unassigned: true,
        unlabeled: true,
        label: 'good first issue',
        milestone: 'v1.0',
        issueType: 'Bug',
        sort: WorkSort.comments,
        review: ReviewState.changes,
        draft: true,
      );
      expect(
        filter.query(
          repository: 'org/name',
          login: 'me',
          search: 'a "quote"',
          pull: false,
        ),
        r'repo:org/name is:issue in:title,body "a \"quote\"" is:closed assignee:me label:"good first issue" milestone:"v1.0" type:"Bug" sort:comments-desc',
      );
      expect(
        filter.query(repository: null, login: 'me', search: '', pull: true),
        'is:pr is:closed assignee:me is:draft label:"good first issue" milestone:"v1.0" review:changes-requested sort:comments-desc',
      );
    },
  );
  test(
    'Graph paging keeps cursors and participant metadata; filtering switches to search',
    () async {
      final api = WorkApi()..graph = true;
      Future<WorkPage> page({String? cursor, String search = ''}) =>
          api.workPage(
            repository: 'example/demo',
            login: 'example',
            pull: true,
            filter: WorkFilter(),
            search: search,
            cursor: cursor,
          );
      final result = await page();
      expect(result.items.single.isMerged, isTrue);
      expect(result.items.single.participantCount, 3);
      expect(api.queries.first, contains('OPEN,CLOSED,MERGED'));
      expect((await page(cursor: result.next)).next, isNull);
      expect(api.calls.last['after'], 'after-1');
      await page(search: 'build');
      expect(api.calls.last['query'], contains('in:title,body "build"'));
    },
  );
  testWidgets(
    'My work includes closed items and distinguishes matching numbers across repositories',
    (t) async {
      final api = WorkApi();
      await mount(t, const MyWorkPage(isPullRequest: false), client: api);
      expect(
        api.queries.single,
        '1:is:issue involves:example sort:updated-desc',
      );
      expect(find.text('Personal A'), findsOneWidget);
      expect(find.text('Personal B'), findsOneWidget);
    },
  );
  testWidgets('Work filters only apply on confirm and support option search', (
    t,
  ) async {
    final api = WorkApi();
    await mount(t, issues, client: api);
    expect(
      api.queries.single,
      '1:repo:example/demo is:issue sort:updated-desc',
    );
    await tap(t, find.byTooltip('排序与筛选'));
    await tap(t, find.text('已关闭').first);
    await tap(t, find.byTooltip('取消'));
    expect(api.queries, hasLength(1));
    await tap(t, find.byTooltip('排序与筛选'));
    await tap(t, find.text('开启').first);
    await tap(t, find.byTooltip('搜索').last);
    await t.enterText(find.byType(EditableText).last, 'android');
    await t.pumpAndSettle();
    await tap(t, find.text('platform: android'));
    await tap(t, find.byTooltip('保存'));
    expect(
      api.queries.last,
      '1:repo:example/demo is:issue is:open label:"platform: android" sort:updated-desc',
    );
  });
  testWidgets(
    'Work query waits 200ms, discards a late response and retains query on close',
    (t) async {
      final api = WorkApi();
      await mount(t, issues, client: api);
      await tap(t, find.byTooltip('搜索'));
      final field = find.byType(EditableText);
      await t.enterText(field, 'old');
      await t.pump(const Duration(milliseconds: 210));
      await t.enterText(field, 'new');
      await t.pump(const Duration(milliseconds: 170));
      expect(api.queries, hasLength(2));
      await t.pump(const Duration(milliseconds: 40));
      await t.pumpAndSettle();
      api.first.complete([work(3, title: 'Too late')]);
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('取消'));
      expect(find.text('New result'), findsOneWidget);
      expect(find.text('Too late'), findsNothing);
    },
  );
  testWidgets(
    'Failed next page retains previous rows and retries without duplicates',
    (t) async {
      final api = WorkApi()..failRead = true;
      await mount(t, issues, client: api);
      final position = t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(position.maxScrollExtent);
      await t.pumpAndSettle();
      expect(find.text('Item 25'), findsOneWidget);
      api.failRead = false;
      await t.ensureVisible(find.text('重试'));
      await tap(t, find.text('重试'));
      await t.pumpAndSettle();
      expect(api.queries.where((q) => q.startsWith('2:')), hasLength(2));
      expect(find.text('Item 25'), findsOneWidget);
      expect(find.text('Item 26'), findsOneWidget);
    },
  );
  testWidgets(
    'Issue template restores previous input on deselection and sends chosen metadata',
    (t) async {
      final api = WorkApi()..graph = true;
      await mount(t, composer(false), client: api);
      await tap(t, find.text('Open'));
      await t.enterText(find.byType(TextField).first, 'Manual');
      await tap(t, find.text('议题模板'));
      await tap(t, find.text('Bug report'));
      expect(find.text('Bug title'), findsOneWidget);
      expect(api.writes, isEmpty);
      await tap(t, find.text('议题模板'));
      await tap(t, find.text('不使用模板'));
      expect(find.text('Manual'), findsOneWidget);
      await tap(t, find.text('议题模板'));
      await tap(t, find.text('Bug report'));
      await tap(t, find.byTooltip('保存'));
      expect(api.writes.single['labelIds'], ['L1']);
      expect(api.writes.single['assigneeIds'], ['U1']);
      expect(api.writes.single['issueTemplate'], 'Bug report');
    },
  );
  testWidgets(
    'PR rejects identical refs, persists a draft, and blocks blind retry after timeout',
    (t) async {
      final api = WorkApi()..timeout = true;
      await mount(t, composer(true), client: api);
      await tap(t, find.text('Open'));
      await t.enterText(find.byType(TextField).first, 'Fix');
      await tap(t, find.text('源分支'));
      await tap(t, find.text('main').last);
      expect(find.text('源分支与目标分支不能相同'), findsOneWidget);
      expect(api.writes, isEmpty);
      await tap(t, find.text('源分支'));
      await tap(t, find.text('feature/one'));
      await tap(t, find.text('草稿'));
      await tap(t, find.byTooltip('取消'));
      await tap(t, find.text('Open'));
      expect(find.text('Fix'), findsOneWidget);
      expect(find.text('feature/one'), findsOneWidget);
      await tap(t, find.byTooltip('保存'));
      expect(api.writes.single['draft'], true);
      expect(api.writes.single['base'], 'main');
      expect(find.textContaining('创建结果不确定'), findsOneWidget);
      await tap(t, find.byTooltip('取消'));
      await tap(t, find.text('Open'));
      expect(find.textContaining('创建结果不确定'), findsOneWidget);
      api.timeout = false;
      await tap(t, find.textContaining('创建结果不确定'));
      await tap(t, find.text('确认'));
      await tap(t, find.byTooltip('保存'));
      expect(api.writes, hasLength(2));
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(find.text('Open').hitTestable(), findsOneWidget);
      await tap(t, find.text('Open'));
      expect(find.text('新建拉取请求'), findsOneWidget);
      expect(find.text('Fix'), findsNothing);
    },
  );
}
