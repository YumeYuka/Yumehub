import 'package:dio/dio.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/data/api/dashboard.dart';
import 'package:yumehub/features/explore/explore_page.dart';
import 'package:yumehub/features/explore/feed_content.dart';
import 'package:yumehub/features/profile/edit_profile.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/features/profile/profile_detail_row.dart';
import 'package:yumehub/features/profile/status_sheet.dart';
import 'fixture.dart';

class _OrganizationClient extends FixtureClient {
  final paths = <String>[];
  int users = 0;
  int? error;
  @override
  Future<UserProfile> getUser(String login) async {
    users++;
    return UserProfile.fromJson({
      'login': login,
      'type': 'Organization',
      'name': 'Test Org',
    });
  }

  @override
  Future<String> getFileContent(
    String owner,
    String repo,
    String path, {
    String? ref,
  }) async {
    paths.add('$owner/$repo/$path');
    final request = RequestOptions(path: path);
    if (error != null) {
      throw DioException(
        requestOptions: request,
        response: Response(requestOptions: request, statusCode: error),
      );
    }
    return '# Organization';
  }
}

class _FeedClient extends FixtureClient {
  final toggles = <bool>[];
  @override
  Map<String, dynamic> get dashboardData {
    final result = super.dashboardData;
    result['viewer']['dashboard']['feed']['items']['nodes'] = [
      {
        'identifier': 'follow',
        '__typename': 'FollowedUserFeedItem',
        'follower': {'login': 'tester'},
        'followee': {
          'name': 'Test Person',
          'login': 'target',
          'viewerIsFollowing': true,
          'bio': 'Sample bio',
          'followers': {'totalCount': 42},
          'repositories': {'totalCount': 3},
        },
      },
    ];
    return result;
  }

  @override
  Future<void> setFollowing(String login, bool follow) async {
    expect(login, 'target');
    toggles.add(follow);
  }
}

void main() {
  test('Release previews separate block text and only show GitHub covers', () {
    DashboardEvent release(String url) => DashboardEvent.fromGraph({
      'identifier': 'release',
      '__typename': 'PublishedReleaseFeedItem',
      'release': {
        'name': '  ',
        'tagName': 'v2',
        'shortDescriptionHTML':
            '<h1><b>v</b>2</h1><p>First<br>Second &amp; third</p><ul><li>A</li><li>B</li></ul>',
        'repository': {
          'name': 'demo',
          'owner': {'login': 'abc'},
          'openGraphImageUrl': url,
        },
      },
    })!;
    const image = 'https://opengraph.githubassets.com/test';
    final item = release(image);
    expect(item.title, 'v2');
    expect(item.description, 'v2 First Second & third A B');
    expect(item.cover, image);
    for (final url in [
      'http://opengraph.githubassets.com/test',
      'https://example.org/test',
      'https://opengraph.githubassets.com:8080/test',
    ]) {
      expect(release(url).cover, isNull);
    }
  });

  testWidgets('Feed titles and bodies use the detail and compact type scales', (
    t,
  ) async {
    await mount(t, const ExplorePage());
    final title = t.widget<Text>(find.text('v1.3.13'));
    final body = t.widget<Text>(find.text('Release notes & changes'));
    expect(title.style!.fontSize, 18);
    expect(title.maxLines, 2);
    expect(body.style!.fontSize, 16);
    expect(body.maxLines, 3);
    expect(body.style!.height, 1.5);
    expect(
      t.getTopLeft(find.text('Release notes & changes')).dy -
          t.getBottomLeft(find.text('v1.3.13')).dy,
      closeTo(4, .01),
    );
    final pr = DashboardEvent.fromGraph({
      'identifier': 'pr',
      '__typename': 'MergedPullRequestFeedItem',
      'pullRequest': {
        'title': 'Merged',
        'bodyText': 'Compact preview',
        'number': 12,
        'repository': {
          'name': 'demo',
          'owner': {'login': 'abc'},
        },
      },
    })!;
    await mount(
      t,
      FeedContent(
        item: pr,
        zh: true,
        onOpen: () {},
        onHeading: () {},
        onToggle: () {},
        selected: null,
        busy: false,
      ),
    );
    expect(t.widget<Text>(find.text('Merged')).style!.fontSize, 16);
    expect(t.widget<Text>(find.text('Compact preview')).style!.fontSize, 14);
    expect(find.text('#12'), findsNothing);
  });

  testWidgets('Follow card prompts before unfollow and cancel makes no write', (
    t,
  ) async {
    final client = _FeedClient();
    await mount(t, const ExplorePage(), client: client);
    expect(find.text('Test Person'), findsOneWidget);
    expect(find.text('3 个仓库 · 42 个关注者'), findsOneWidget);
    final action = find.text('已关注');
    await t.ensureVisible(action);
    await t.pumpAndSettle();
    await tap(t, action);
    await tap(t, find.text('取消'));
    expect(client.toggles, isEmpty);
    await tap(t, action);
    await tap(t, find.text('取消关注').last);
    expect(client.toggles, [false]);
    expect(find.text('关注'), findsOneWidget);
  });

  testWidgets(
    'Organization README retries only the file and resolves relative links in profile/',
    (t) async {
      final client = _OrganizationClient()..error = 503;
      await mount(t, const ProfilePage(login: 'team'), client: client);
      expect(client.paths, ['team/.github/profile/README.md']);
      expect(find.text('Test Org'), findsOneWidget);
      final retry = find.text('README 加载失败，请重试');
      await t.ensureVisible(retry);
      await t.pumpAndSettle();
      client.error = null;
      await tap(t, retry);
      expect(client.users, 1);
      expect(client.paths.length, 2);
      expect(retry, findsNothing);
      final view = t.widget<YumehubMarkdownView>(
        find.byType(YumehubMarkdownView),
      );
      expect(
        view.baseUri.toString(),
        'https://github.com/team/.github/blob/HEAD/profile/README.md',
      );
    },
  );

  testWidgets('Missing organization README has no retry row', (t) async {
    final client = _OrganizationClient()..error = 404;
    await mount(t, const ProfilePage(login: 'team'), client: client);
    expect(client.paths.single, 'team/.github/profile/README.md');
    expect(find.text('README 加载失败，请重试'), findsNothing);
    expect(find.byType(YumehubMarkdownView), findsNothing);
  });

  testWidgets(
    'Profile details match Moe geometry and README has no extra heading',
    (t) async {
      await mount(t, const ProfilePage());
      final detail = find.byType(ProfileDetailRow);
      expect(t.getSize(detail.first).height, 60);
      final username = t.widget<Text>(find.text('用户名'));
      expect(username.style!.fontSize, 13);
      expect(find.text('README.md'), findsNothing);
      await tap(t, find.byTooltip('切换账号'));
      expect(find.text('添加账号'), findsOneWidget);
      await tap(t, find.text('example').last);
      expect(find.text('添加账号'), findsNothing);
    },
  );

  testWidgets('Multiline profile biography expands without truncating text', (
    t,
  ) async {
    await mount(
      t,
      const SizedBox(
        width: 280,
        child: ProfileDetailRow(
          title: 'Biography with multiple lines\nSecond line\nThird line',
          subtitle: 'Biography',
          icon: Icons.person,
          multiline: true,
        ),
      ),
    );
    expect(t.getSize(find.byType(ProfileDetailRow)).height, greaterThan(90));
    expect(t.widget<Text>(find.textContaining('Second line')).maxLines, isNull);
  });
  test(
    'Feed deduplicates related events and converts release previews',
    () async {
      final page = await FixtureClient().dashboard('example');
      expect(page.items.map((item) => item.event.id), ['release', 'star']);
      expect(page.items.first.description, 'Release notes & changes');
      expect(page.items.last.group, 'Stars');
    },
  );
  testWidgets('Explore sort and filter apply on save and survive reload', (
    t,
  ) async {
    await mount(t, const ExplorePage());
    expect(find.text('v1.3.13'), findsOneWidget);
    await tap(t, find.byTooltip('排序与筛选'));
    await tap(t, find.text('最早优先'));
    final releases = find.text('发布版本');
    await Scrollable.ensureVisible(t.element(releases), alignment: .5);
    await t.pumpAndSettle();
    await tap(t, releases);
    await tap(t, find.byTooltip('保存'));
    await mount(t, const ExplorePage(), reset: false);
    expect(find.text('v1.3.13'), findsNothing);
    expect(find.text('Sample repository'), findsOneWidget);
  });
  test(
    'Contribution years use Jan–Dec UTC and count actual day streaks',
    () async {
      final api = FixtureClient();
      final calendar = await api.getContributionCalendar('example', year: 2025);
      expect(calendar!.streak, (active: 29, longest: 1));
      expect(api.calls.single['from'], '2025-01-01T00:00:00Z');
      expect(api.calls.single['to'], '2025-12-31T23:59:59Z');
      expect(calendar.commits, 95);
    },
  );
  testWidgets(
    'Profile editor retains changes after failed save and can retry',
    (t) async {
      final client = await mount(t, const ProfilePage());
      expect(find.text('4 个关注者'), findsOneWidget);
      await tap(t, find.text('编辑信息'));
      const name = ValueKey('profile-0');
      await t.enterText(find.byKey(name), 'Changed');
      await t.pumpAndSettle();
      client.failWrite = true;
      await tap(t, find.byTooltip('保存'));
      expect(find.textContaining('草稿已保留'), findsOneWidget);
      expect(find.text('Changed'), findsOneWidget);
      client.failWrite = false;
      await tap(t, find.byTooltip('保存'));
      expect(find.text('Changed'), findsOneWidget);
      expect(client.displayName, 'Changed');
    },
  );
  testWidgets('Profile status supports text and limited availability', (
    t,
  ) async {
    final api = await mount(t, const StatusSheet(null));
    await t.enterText(find.byType(EditableText), 'Reviewing');
    await t.pumpAndSettle();
    expect(find.text('剩余 71 个字符'), findsOneWidget);
    await tap(t, find.byTooltip('保存'));
    expect(api.calls.last['input']['message'], 'Reviewing');
  });
  testWidgets('Social link validation, duplicate detection and removal', (
    t,
  ) async {
    final api = await mount(t, const SocialLinksPage());
    for (final url in [
      'javascript:alert(1)',
      'https://example.org/',
      'https://example.org/',
    ]) {
      await t.enterText(find.byType(EditableText), url);
      await tap(t, find.byTooltip('添加链接'));
      if (!url.startsWith('https')) expect(api.links, isEmpty);
    }
    expect(api.links, ['https://example.org/']);
    expect(find.text('该链接已在个人资料中'), findsOneWidget);
    await tap(t, find.byTooltip('删除'));
    await tap(t, find.text('删除'));
    expect(api.links, isEmpty);
  });
}
