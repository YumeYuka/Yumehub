import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/data/api/github_client.dart';
import 'package:yumehub/data/api/workspace.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/workspaces/file_links.dart';
import 'package:yumehub/features/workspaces/workspaces_page.dart';
import 'fixture.dart';

const head = 'abc1234567890123456789012345678901234567';
const tree = WorkspacesPage(owner: 'org', repo: 'repo', defaultBranch: 'main');
Map<String, dynamic> blameFixture() => {
  'repository': {
    'object': {
      'oid': head,
      'blame': {
        'ranges': [
          for (final i in [1, 5])
            {
              'startingLine': i,
              'endingLine': i + 1,
              'commit': {
                'oid': '01234567$i',
                'messageHeadline': 'Original change $i',
                'author': {'name': 'tester'},
              },
            },
        ],
      },
    },
  },
};

class TreeApi extends FixtureClient {
  final requests = <String>[];
  bool historyFails = false;
  Completer<List<RepoContentItem>>? pending;
  @override
  Future<List<RepoContentItem>> getContents(
    String owner,
    String repo, {
    String path = '',
    String? ref,
  }) async {
    requests.add('tree $ref $path');
    if (pending != null && path == 'docs' && ref == 'main') {
      return pending!.future;
    }
    return [
      if (path.isEmpty)
        RepoContentItem.fromJson({
          'name': 'docs',
          'path': 'docs',
          'type': 'dir',
        }),
      RepoContentItem.fromJson({
        'name': '$ref-guide.md',
        'path': '$path/guide.md'.replaceFirst(RegExp('^/'), ''),
      }),
      RepoContentItem.fromJson({
        'name': 'example.dart',
        'path': 'example.dart',
      }),
    ];
  }

  @override
  Future<List<CommitItem>> getCommits(
    String owner,
    String repo, {
    String? sha,
    String? path,
    int page = 1,
    int perPage = 30,
  }) async {
    requests.add('history $sha $path $perPage $page');
    if (historyFails) throw StateError('offline');
    return [
      CommitItem(
        sha: head,
        authorName: 'developer',
        message: 'Commit $sha ${path ?? ''}',
      ),
    ];
  }

  @override
  Future<List<String>> getBranches(
    String owner,
    String repo, {
    int page = 1,
  }) async {
    requests.add('branches $page');
    return ['main', 'feature/dev'];
  }

  @override
  Future<String> getFileContent(
    String owner,
    String repo,
    String path, {
    String? ref,
  }) async {
    requests.add('file $ref $path');
    if (path == 'guide.md') return '[Next](docs/next.md#section-1)';
    if (path == 'docs/next.md') {
      return '# Section\n\n${'paragraph\n\n' * 60}# Section\n\nTarget';
    }
    return 'a\nb\nc\nd\ne\nf';
  }

  @override
  Future<Map<String, dynamic>> queryGraph(
    String query, [
    Map<String, dynamic> variables = const {},
  ]) async {
    if (query.contains('WorkspaceBlame')) {
      requests.add('blame ${variables['revision']} ${variables['path']}');
      return blameFixture();
    }
    throw StateError('unexpected GraphQL');
  }
}

void main() {
  test(
    'Source decoding preserves the BOM and split UTF-8, rejects binaries and oversized streams',
    () async {
      expect(
        await readSource(
          Stream.fromIterable([
            [0xef, 0xbb, 0xbf, 0xe4],
            [0xbd, 0xa0],
          ]),
        ),
        '\ufeff你',
      );
      for (final data in [
        [65, 0, 66],
        [255],
        [65, 66, 67, 68],
      ]) {
        await expectLater(
          readSource(Stream.value(data), limit: 3),
          throwsA(isA<UnsupportedSource>()),
        );
      }
    },
  );
  test(
    'Workspace paths encode special names and keep slash branches intact',
    () {
      expect(encodeRepoPath('dir/a ?#%.md'), 'dir/a%20%3F%23%25.md');
      expect(() => encodeRepoPath('dir/../x'), throwsArgumentError);
      final base = blobUri('ORG', 'repo', 'feature/dev', 'docs/Read me.md');
      String? target(String value) =>
          markdownTarget(base.resolve(value), 'org', 'repo', 'feature/dev');
      expect(target('foo%23bar.md#next'), 'docs/foo#bar.md');
      expect(
        target('https://github.com/org/repo/blob/feature%2Fdev/file.md'),
        'file.md',
      );
      expect(target('../src/file.dart'), isNull);
      expect(target('https://github.com/org/repo/blob/main/Readme.md'), isNull);
      expect(
        target('https://github.com.evil/org/repo/blob/feature/dev/README.md'),
        isNull,
      );
    },
  );
  test(
    'Blame validates the requested commit, gaps and ordered line intervals',
    () {
      final data = blameFixture();
      final blame = FileBlame.parse(data, head);
      expect(blame.at(2)?.start, 1);
      expect(blame.at(3), isNull);
      expect(blame.at(6)?.start, 5);
      expect(() => FileBlame.parse(data, 'mismatch'), throwsFormatException);
      data['repository']['object']['blame']['ranges'][1]['startingLine'] = 2;
      expect(() => FileBlame.parse(data, head), throwsFormatException);
    },
  );
  testWidgets(
    'Workspace loads branches on demand, preserves directory and returns to root',
    (t) async {
      final api = TreeApi();
      await mount(t, tree, client: api);
      expect(api.requests.where((r) => r.startsWith('branches')), isEmpty);
      await tap(t, find.text('docs'));
      expect(find.text('Commit main docs'), findsOneWidget);
      await tap(t, find.byTooltip('切换分支'));
      await tap(t, find.byTooltip('搜索'));
      await t.enterText(find.byType(EditableText), 'feature');
      await t.pump(const Duration(milliseconds: 330));
      await t.pumpAndSettle();
      await tap(t, find.text('feature/dev'));
      expect(api.requests, contains('tree feature/dev docs'));
      expect(find.text('feature/dev-guide.md'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('docs'), findsOneWidget);
      await tap(t, find.byTooltip('提交历史'));
      expect(api.requests, contains('history feature/dev null 30 1'));
    },
  );
  testWidgets(
    'Failed commits never block content or let late navigation replace the root',
    (t) async {
      final api = TreeApi()..historyFails = true;
      await mount(t, tree, client: api);
      api.pending = Completer();
      await t.tap(find.text('docs'));
      await t.pump();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      api.pending!.complete([]);
      await t.pumpAndSettle();
      expect(find.text('docs'), findsOneWidget);
      expect(api.requests.where((v) => v == 'tree main '), hasLength(1));
      await tap(t, find.text('example.dart'));
      expect(api.requests.last, 'file main example.dart');
      await tap(t, find.text('1'));
      expect(find.text('复制永久链接'), findsNothing);
    },
  );
  testWidgets(
    'Pinned source, line selection, blame and file history use distinct refs',
    (t) async {
      final api = TreeApi();
      await mount(t, tree, client: api);
      await tap(t, find.text('example.dart'));
      expect(api.requests.last, 'file $head example.dart');
      await tap(t, find.text('1'));
      await tap(t, find.text('选择结束行'));
      await tap(t, find.text('5'));
      expect(find.textContaining('L1-L5'), findsOneWidget);
      await tap(t, find.text('追溯第 5 行'));
      expect(find.text('Original change 5'), findsOneWidget);
      expect(api.requests.last, 'blame $head example.dart');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('更多'));
      await tap(t, find.text('文件历史'));
      expect(api.requests.last, 'history main example.dart 30 1');
    },
  );
  testWidgets(
    'Markdown navigation stays inside the same repository and scrolls to the duplicate heading',
    (t) async {
      final api = TreeApi();
      await mount(t, tree, client: api);
      await tap(t, find.text('main-guide.md'));
      await tap(t, find.text('Next'));
      expect(api.requests.last, 'file $head docs/next.md');
      expect(find.text('Target').hitTestable(), findsOneWidget);
    },
  );
}
