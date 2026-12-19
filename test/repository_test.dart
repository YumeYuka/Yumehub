import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/data/api/github_client.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/repository/repository_page.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'fixture.dart';

class _RepoApi extends FixtureClient {
  bool readmeFails = false;
  int writes = 0, forks = 0;
  @override
  Future<RepoItem> getRepository(String owner, String repo) async =>
      RepoItem.fromJson({
        'full_name': '$owner/$repo',
        'open_issues_count': 23,
        'stargazers_count': 152,
        'forks_count': 15,
        'has_discussions': true,
        'license': {'spdx_id': 'MIT'},
      });
  @override
  Future<Map<String, int>> repositoryCounts(String owner, String repo) async =>
      {'pullRequests': 6, 'releases': 4};
  @override
  Future<String?> getReadme(String owner, String repo) async {
    if (readmeFails) throw StateError('offline');
    return '# Read me';
  }

  @override
  Future<void> setStarred(String owner, String repo, bool star) async {
    writes++;
    if (failWrite) throw StateError('offline');
  }

  @override
  Future<RepoItem> forkRepository(String owner, String repo) async {
    forks++;
    return getRepository('viewer', repo);
  }

  @override
  Future<WorkItem> createIssue(
    String owner,
    String repo,
    String title,
    String body,
  ) async {
    writes++;
    if (failWrite) throw StateError('offline');
    return WorkItem.fromJson({'number': 8, 'title': title});
  }

  @override
  Future<List<UserProfile>> repositoryPeople(
    String owner,
    String repo, {
    required bool watchers,
    int page = 1,
  }) async => [
    UserProfile.fromJson({'login': watchers ? 'watcher' : 'contributor'}),
  ];
}

const repo = RepositoryPage(owner: 'sample', repo: 'demo');
void main() {
  testWidgets(
    'Metadata pills keep full labels on wide screens and counts on narrow screens',
    (t) async {
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      t.view.devicePixelRatio = 1;
      for (final width in [800.0, 320.0]) {
        t.view.physicalSize = Size(width, 900);
        await mount(t, repo, client: _RepoApi());
        for (final label
            in width == 320 ? ['152', '15'] : ['152 星标', '15 复刻']) {
          expect(find.text(label), findsOneWidget, reason: label);
          final box = t.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(label),
              matching: find.byType(RichText),
            ),
          );
          expect(box.didExceedMaxLines, isFalse, reason: label);
        }
        expect(t.takeException(), isNull);
      }
    },
  );
  test('REST single-item page count uses the last relation not next', () {
    expect(
      repositoryPageCount(
        '<https://api.github.com/path?per_page=1&page=2>; rel="next", <https://api.github.com/path?page=810&per_page=1>; rel="last"',
        1,
      ),
      810,
    );
    expect(repositoryPageCount(null, 0), 0);
    expect(repositoryPageCount(null, 1), 1);
    expect(
      repositoryPageCount(
        '<https://api.github.com/path?page=2>; rel="next"',
        1,
      ),
      isNull,
    );
  });
  testWidgets(
    'README error leaves repository navigation usable and retries separately',
    (t) async {
      final api = _RepoApi()..readmeFails = true;
      await mount(t, repo, client: api);
      expect(find.text('17'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
      expect(find.text('代码'), findsOneWidget);
      expect(find.text('README 加载失败'), findsOneWidget);
      api.readmeFails = false;
      await t.ensureVisible(find.text('重试'));
      await t.pumpAndSettle();
      await tap(t, find.text('重试'));
      expect(find.byType(YumehubMarkdownView), findsOneWidget);
      await t.ensureVisible(find.text('更多'));
      await t.pumpAndSettle();
      await tap(t, find.text('更多'));
      await t.ensureVisible(find.text('贡献者'));
      await t.pumpAndSettle();
      await tap(t, find.text('贡献者'));
      expect(find.text('contributor'), findsOneWidget);
    },
  );
  testWidgets('Star rolls back on failure, fork needs confirmation', (t) async {
    final api = _RepoApi()..failWrite = true;
    await mount(t, repo, client: api);
    await tap(t, find.text('152 星标'));
    expect(api.writes, 1);
    expect(find.text('152 星标'), findsOneWidget);
    api.failWrite = false;
    await tap(t, find.text('152 星标'));
    expect(find.text('153 已星标'), findsOneWidget);
    await tap(t, find.text('15 复刻'));
    await tap(t, find.text('取消'));
    expect(api.forks, 0);
    await tap(t, find.text('15 复刻'));
    await tap(t, find.text('Fork'));
    expect(api.forks, 1);
  });
  testWidgets(
    'New issue local preview does not submit, failure retains draft',
    (t) async {
      final api = _RepoApi()..failWrite = true;
      await mount(t, repo, client: api);
      await tap(t, find.byTooltip('新建'));
      await tap(t, find.text('新建议题'));
      await t.enterText(find.byType(TextField).first, 'Example');
      await t.enterText(find.byType(TextField).last, '**Body**');
      await t.pumpAndSettle();
      await tap(t, find.text('预览'));
      expect(find.text('Body', findRichText: true), findsOneWidget);
      expect(api.writes, 0);
      await tap(t, find.byTooltip('保存'));
      expect(find.text('Example'), findsOneWidget);
      expect(api.writes, 1);
      api.failWrite = false;
      await tap(t, find.byTooltip('保存'));
      expect(api.writes, 2);
      expect(find.text('#8 Example'), findsOneWidget);
    },
  );
}
