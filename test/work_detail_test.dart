import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/data/api/work_activity.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/workdetail/pull_changes.dart';
import 'package:yumehub/features/workdetail/work_detail_page.dart';
import 'package:yumehub/features/markdown/markup.dart';
import 'fixture.dart';

const sha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

class _Api extends FixtureClient {
  bool fallback = false, timeout = false, pull = false, stale = false;
  String state = 'open', subscription = 'UNSUBSCRIBED';
  final messages = <String>[];
  final changes = <String>[];
  Map<String, dynamic>? merge;
  @override
  bool get authenticated => true;
  Map<String, dynamic> get rights => {
    'id': 'id',
    'viewerCanClose': true,
    'viewerCanSubscribe': true,
    'viewerSubscription': subscription,
    'headRefOid': sha,
    'mergeable': 'MERGEABLE',
    'mergeStateStatus': 'CLEAN',
    'repository': {'viewerPermission': 'WRITE', 'squashMergeAllowed': true},
  };
  WorkItem get item => WorkItem.fromJson({
    'number': 1,
    'node_id': 'id',
    'title': 'One',
    'state': state,
    'body': 'Description',
    'user': {'login': 'tester'},
    if (pull) ...{
      'head': {'ref': 'dev', 'sha': stale ? 'changed' : sha},
      'base': {'ref': 'main'},
      'changed_files': 1,
      'commits': 1,
    },
  }, fallbackRepo: 'example/demo');
  @override
  Future<WorkItem> getWorkDetail(
    String owner,
    String repo,
    int number, {
    required bool isPullRequest,
  }) async => item;
  @override
  Future<List<Map<String, dynamic>>> workActivity(
    String owner,
    String repo,
    int number, {
    required int page,
    required bool commentsOnly,
  }) async {
    if (failRead || !commentsOnly && fallback) {
      throw StateError('private exception');
    }
    const row = {
      'id': 10,
      'event': 'commented',
      'user': {'login': 'cat'},
      'body': 'Hello',
    };
    return [row, row];
  }

  @override
  Future<Map<String, dynamic>> queryGraph(
    String query, [
    Map<String, dynamic> variables = const {},
  ]) async {
    if (query.contains('query WorkAccess')) return {'node': rights};
    if (query.contains('mutation WorkSubscription')) {
      subscription = variables['state'];
      return {
        'updateSubscription': {'subscribable': rights},
      };
    }
    if (query.contains('mutation MergeWork')) {
      merge = variables['input'];
      return {
        'mergePullRequest': {
          'pullRequest': {'id': 'id', 'merged': true},
        },
      };
    }
    throw StateError('Unexpected call');
  }

  @override
  Future<WorkComment> createComment(
    String owner,
    String repo,
    int number,
    String body,
  ) async {
    messages.add(body);
    if (timeout) throw TimeoutException('no response');
    return WorkComment(id: 11, authorLogin: 'example', body: body);
  }

  @override
  Future<void> updateIssueState(
    String owner,
    String repo,
    int number,
    String next,
  ) async {
    changes.add(next);
    state = next;
  }

  @override
  Future<List<DiffFileItem>> getPullRequestFiles(
    String owner,
    String repo,
    int number, {
    int page = 1,
  }) async => [
    const DiffFileItem(
      filename: 'app.dart',
      status: 'modified',
      additions: 1,
      deletions: 1,
      patch: '@@ -8 +8 @@\n-old\n+new',
    ),
  ];
}

const issue = WorkDetailPage(
  owner: 'example',
  repo: 'demo',
  number: 1,
  isPullRequest: false,
);
const pull = WorkDetailPage(
  owner: 'example',
  repo: 'demo',
  number: 1,
  isPullRequest: true,
);
void main() {
  test('Patch counts old and new sides independently across hunks', () {
    final lines = parsePatch(
      '@@ -1,2 +4,2 @@ title\n a\n-b\n+c\n\\ No newline at end of file\n@@ -10 +23 @@\n last',
    );
    expect(lines.map((e) => (e.old, e.current)), [
      (null, null),
      (1, 4),
      (2, null),
      (null, 5),
      (null, null),
      (null, null),
      (10, 23),
    ]);
  });
  test(
    'Review events retain body and date; URLs shorten only for bare work links',
    () {
      final e = WorkEvent.decode({
        'event': 'reviewed',
        'id': 10,
        'state': 'approved',
        'body': 'LGTM',
        'submitted_at': '2026-01-01',
        'user': {'login': 'a'},
      }, commentsOnly: false)!;
      expect(e.comment?.body, 'LGTM');
      expect(e.comment?.createdAt?.year, 2026);
      final base = Uri.parse('https://github.com/flutter/flutter/issues/1'),
          link = Uri.parse('https://github.com/flutter/rfc/pull/58');
      expect(workReference(link, base, link.toString()), 'flutter/rfc#58');
      expect(workReference(link, base, 'original title'), isNull);
    },
  );
  testWidgets(
    'Activity errors do not block issue and fallback deduplicates comments',
    (t) async {
      final api = _Api()..failRead = true;
      await mount(t, issue, client: api);
      expect(find.text('Description'), findsOneWidget);
      expect(find.textContaining('private exception'), findsNothing);
      api
        ..failRead = false
        ..fallback = true;
      await tap(t, find.text('重试'));
      expect(find.text('Hello'), findsOneWidget);
      expect(find.textContaining('仅显示评论'), findsOneWidget);
    },
  );
  testWidgets(
    'Reply drafts survive cancellation, render Markdown and clear on success',
    (t) async {
      final api = _Api();
      await mount(t, issue, client: api);
      await tap(t, find.text('评论'));
      await t.enterText(find.byType(TextField), '**Draft**');
      await tap(t, find.byTooltip('取消'));
      await tap(t, find.text('评论'));
      expect(find.text('**Draft**'), findsOneWidget);
      await tap(t, find.text('预览'));
      expect(find.text('Draft'), findsOneWidget);
      await tap(t, find.text('发送'));
      expect(api.messages, ['**Draft**']);
      await tap(t, find.text('评论'));
      expect(find.text('**Draft**'), findsNothing);
    },
  );
  testWidgets('Unconfirmed reply stays locked after dismiss and reopen', (
    t,
  ) async {
    final api = _Api()..timeout = true;
    await mount(t, issue, client: api);
    await tap(t, find.text('评论'));
    await t.enterText(find.byType(TextField), 'Maybe posted');
    await t.pumpAndSettle();
    await tap(t, find.text('发送'));
    await tap(t, find.byTooltip('取消'));
    await tap(t, find.text('评论'));
    expect(find.textContaining('发送结果不确定'), findsOneWidget);
    expect(
      t.widget<FilledButton>(find.widgetWithText(FilledButton, '发送')).onPressed,
      isNull,
    );
    expect(api.messages, ['Maybe posted']);
  });
  testWidgets(
    'Subscription and close require selection and explicit confirmation',
    (t) async {
      final api = _Api();
      await mount(t, issue, client: api);
      await tap(t, find.byTooltip('通知设置'));
      await tap(t, find.text('忽略'));
      expect(api.subscription, 'IGNORED');
      await tap(t, find.byTooltip('编辑'));
      await tap(t, find.text('关闭'));
      expect(api.changes, isEmpty);
      await tap(t, find.text('确认'));
      expect(api.changes, ['closed']);
    },
  );
  testWidgets(
    'Merge checks permissions and revalidates the displayed revision',
    (t) async {
      final api = _Api()..pull = true;
      expect(
        WorkAccess({
          ...api.rights,
          'reviewDecision': 'CHANGES_REQUESTED',
        }).mergeMethods(api.item),
        isEmpty,
      );
      await mount(t, pull, client: api);
      await tap(t, find.text('合并'));
      await tap(t, find.text('压缩并合并'));
      api.stale = true;
      await tap(t, find.text('确认'));
      expect(api.merge, isNull);
    },
  );
  testWidgets(
    'Merge sends exactly the permitted method and expected head to fixture',
    (t) async {
      final api = _Api()..pull = true;
      await mount(t, pull, client: api);
      await tap(t, find.text('合并'));
      await tap(t, find.text('压缩并合并'));
      expect(api.merge, isNull);
      await tap(t, find.text('确认'));
      expect(api.merge, {
        'pullRequestId': 'id',
        'mergeMethod': 'SQUASH',
        'expectedHeadOid': sha,
      });
    },
  );
  testWidgets('Open changed file and view patch with old and new numbers', (
    t,
  ) async {
    final api = _Api()..pull = true;
    await mount(t, pull, client: api);
    await tap(t, find.text('变更文件'));
    await tap(t, find.text('app.dart'));
    expect(find.text('+new'), findsOneWidget);
    expect(find.text('8 '), findsNWidgets(2));
  });
}
