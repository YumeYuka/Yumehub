import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/locale/app_strings.dart';
import 'package:yumehub/data/api/discovery.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/explore/discovery_page.dart';
import 'package:yumehub/features/repositories/repository_card.dart';
import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/features/repositories/repositories_page.dart';
import 'package:yumehub/ui/widgets/moe_menu.dart';
import 'fixture.dart';

class _Client extends FixtureClient {
  bool failLanguages = false;
  final pages = <int>[];
  @override
  Future<List<RepoItem>> getMyRepos({int page = 1}) async {
    pages.add(page);
    if (page == 1) return List.generate(30, (i) => _repo('lib$i'));
    return [
      RepoItem.fromJson({
        'full_name': 'example/NextPage',
        'stargazers_count': 77,
        'language': 'Kotlin',
      }),
    ];
  }

  String? next;
  @override
  Future<Map<String, dynamic>> queryGraph(
    String query, [
    Map<String, dynamic> variables = const {},
  ]) async {
    calls.add(variables);
    if (query.contains('ExploreFilterLanguages')) {
      if (failLanguages) throw StateError('offline');
      return {
        'programmingLanguages': [
          {'name': 'Rust'},
          {'name': 'Dart'},
          {'name': 'Dart'},
        ],
        'spokenLanguages': [
          {'name': 'English', 'code': 'en'},
        ],
      };
    }
    final rows = [
      for (final name in ['demo', 'widgets'])
        {
          'owner': {'login': 'example'},
          'name': name,
          'description': name == 'widgets' ? 'Toolkit' : 'Notes',
          'stargazerCount': 9,
          'openGraphImageUrl': 'https://other.example.org/asset',
        },
    ];
    final data = {
      'nodes': rows,
      'pageInfo': {'hasNextPage': next != null, 'endCursor': next},
    };
    return {
      'trendingRepositories': rows,
      'topic': {'repositories': data},
      'search': data,
    };
  }
}

RepoItem _repo(String name) =>
    RepoItem.fromJson({'full_name': 'example/$name'});
Widget _cards(Future<RepositoryBatch> Function(String?) load) =>
    RepositoryCards(strings: const AppStrings(AppLanguage.en), load: load);
void main() {
  test(
    'Real ranking markup keeps rank order, language and counts; refuses unrelated HTML',
    () {
      const source =
          '''<a href="/trending/dart?since=daily">Dart</a><a href="/trending?spoken_language_code=en">English</a>
    <article class="Box-row"><h2><a href="/alice/first"></a></h2><p>Why &amp; how</p><span itemprop="programmingLanguage">Dart</span><a href="/alice/first/stargazers">1,005</a><a href="/alice/first/forks">12</a></article>
    <article class="Box-row"><h2><a href="/bob/second"></a></h2></article>''';
      final result = parseTrending(source);
      expect(result.map((r) => r.name), ['first', 'second']);
      expect(
        (
          result.first.description,
          result.first.language,
          result.first.stars,
          result.first.forks,
        ),
        ('Why & how', 'Dart', 1005, 12),
      );
      final languages = parseRankingLanguages(source, spoken: true);
      expect(languages.programming, ['Dart']);
      expect(languages.spoken, {'en': 'English'});
      expect(
        () => parseTrending('<html>offline</html>'),
        throwsFormatException,
      );
    },
  );
  test(
    'Awesome uses topic and cursor; search combines query, language and sort; invalid cursors fail',
    () async {
      final c = _Client()..next = 'page-two';
      final batch = await c.featuredRepos(query: '', updated: false);
      expect(c.calls.single, {'order': 'STARGAZERS'});
      expect(batch.next, 'page-two');
      expect(batch.items.first.coverUrl, isNull);
      c.next = null;
      await c.featuredRepos(
        query: 'apps',
        updated: true,
        language: 'C++',
        after: batch.next,
      );
      expect(c.calls.last, {
        'after': 'page-two',
        'query': 'apps language:"C++" topic:awesome sort:updated-desc',
      });
      c.next = 'loop';
      await expectLater(
        c.featuredRepos(query: '', updated: false, after: 'loop'),
        throwsFormatException,
      );
    },
  );
  testWidgets(
    'Local trend search matches descriptions without a new request, and closing keeps the query',
    (t) async {
      final c = _Client();
      await mount(t, const TrendingPage(), client: c);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byType(RepositoryResultCard), findsNWidgets(2));
      await tap(t, find.byIcon(LucideIcons.search));
      await t.enterText(find.byType(EditableText), 'TOOL');
      await t.pump(const Duration(milliseconds: 201));
      await t.pumpAndSettle();
      expect(find.text('example / demo'), findsNothing);
      expect(find.text('example / widgets'), findsOneWidget);
      await tap(t, find.byIcon(LucideIcons.x));
      expect(find.byType(EditableText), findsNothing);
      expect(c.calls, [
        {'period': 'DAILY'},
      ]);
    },
  );
  testWidgets(
    'Period and language remain drafts until confirmed, retry restores options',
    (t) async {
      final c = _Client()..failLanguages = true;
      await mount(t, const TrendingPage(), client: c);
      await tap(t, find.byIcon(LucideIcons.listFilter));
      await tap(t, find.text('本周'));
      c.failLanguages = false;
      await tap(t, find.byIcon(LucideIcons.search).last);
      await t.ensureVisible(find.text('重试加载语言'));
      await t.pumpAndSettle();
      await tap(t, find.text('重试加载语言'));
      await t.enterText(find.byType(EditableText), 'rus');
      await t.pumpAndSettle();
      await tap(t, find.text('Rust'));
      expect(c.calls.where((e) => e.containsKey('period')).length, 1);
      await tap(t, find.byTooltip('确认'));
      expect(c.calls.last, {'period': 'WEEKLY', 'language': 'Rust'});
      await tap(t, find.byIcon(LucideIcons.listFilter));
      await tap(t, find.text('本月'));
      await tap(t, find.byTooltip('取消'));
      expect(c.calls.length, 4);
    },
  );
  testWidgets(
    'Append keeps old cards, retries the failed cursor and deduplicates case-insensitive names',
    (t) async {
      final calls = <String?>[];
      await mount(
        t,
        _cards((cursor) async {
          calls.add(cursor);
          if (cursor == null) return (items: [_repo('One')], next: 'two');
          if (calls.length == 2) throw StateError('fail');
          return (items: [_repo('one'), _repo('Two')], next: 'two');
        }),
      );
      expect(find.text('example / One'), findsOneWidget);
      await tap(t, find.text('Retry'));
      expect(calls, [null, 'two', 'two']);
      expect(find.byType(RepositoryResultCard), findsNWidgets(2));
    },
  );
  testWidgets(
    'Refresh invalidates an outstanding append and ignores stale completion',
    (t) async {
      final append = Completer<RepositoryBatch>();
      var first = true;
      await mount(
        t,
        _cards((cursor) async {
          if (cursor != null) return append.future;
          if (!first) return (items: [_repo('Fresh')], next: null);
          first = false;
          return (items: [_repo('Old')], next: 'next');
        }),
      );
      expect(find.byType(CardSkeleton), findsOneWidget);
      await t.widget<MoeRefresh>(find.byType(MoeRefresh)).onRefresh();
      await t.pumpAndSettle();
      append.complete((items: [_repo('Stale')], next: null));
      await t.pumpAndSettle();
      expect(find.text('example / Fresh'), findsOneWidget);
      expect(find.text('example / Stale'), findsNothing);
    },
  );

  testWidgets(
    'Searching beyond page one loads the next batch once; sort reuses it',
    (t) async {
      final c = _Client();
      await mount(t, const RepositoriesPage(), client: c);
      expect(c.pages, [1]);
      await tap(t, find.byIcon(LucideIcons.search));
      await t.enterText(find.byType(EditableText), 'nextpage');
      await t.pump(const Duration(milliseconds: 220));
      await t.pumpAndSettle();
      expect(c.pages, [1, 2]);
      expect(find.text('example / NextPage'), findsOneWidget);
      await t.enterText(find.byType(EditableText), '');
      await t.pump(const Duration(milliseconds: 220));
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('关闭'));
      await tap(t, find.byIcon(LucideIcons.listFilter));
      await tap(t, find.text('星标数'));
      await tap(t, find.byTooltip('确认'));
      expect(c.pages, [1, 2]);
      expect(
        t.getTopLeft(find.text('example / NextPage')).dy,
        lessThan(t.getTopLeft(find.text('example / lib0')).dy),
      );
    },
  );
  testWidgets(
    'Holding an anchor then sliding can commit once or cancel without a selection',
    (t) async {
      final picks = <int>[];
      await mount(
        t,
        Center(
          child: MoeMenuButton<int>(
            tooltip: 'Actions',
            entries: const [
              MoeMenuEntry(value: 1, title: 'First'),
              MoeMenuEntry(value: 2, title: 'Blocked', enabled: false),
              MoeMenuEntry(value: 3, title: 'Last'),
            ],
            onSelected: picks.add,
          ),
        ),
      );
      for (final label in ['Blocked', 'outside', 'cancel', 'Last']) {
        final drag = await t.startGesture(
          t.getCenter(find.byTooltip('Actions')),
        );
        await t.pump(const Duration(milliseconds: 650));
        await t.pumpAndSettle();
        expect(find.text('First'), findsOneWidget);
        await drag.moveTo(
          label == 'outside'
              ? const Offset(10, 10)
              : t.getCenter(find.text(label == 'cancel' ? 'Last' : label)),
        );
        await t.pump();
        if (label == 'cancel') {
          await drag.cancel();
        } else {
          await drag.up();
        }
        await t.pumpAndSettle();
        expect(find.text('First'), findsNothing);
        expect(picks, label == 'Last' ? [3] : <int>[]);
      }
      await t.longPress(find.byTooltip('Actions'));
      await t.pumpAndSettle();
      expect(find.text('First'), findsOneWidget);
      await tap(t, find.text('First'));
      expect(picks, [3, 1]);
      await tap(t, find.byTooltip('Actions'));
      await t.dragFrom(t.getCenter(find.text('First')), const Offset(0, 88));
      await t.pumpAndSettle();
      expect(picks, [3, 1, 3]);
    },
  );

  testWidgets('Unused menu anchor can be unmounted before the first press', (
    t,
  ) async {
    await mount(
      t,
      MoeMenuButton<int>(
        tooltip: 'Unused',
        entries: const [MoeMenuEntry(value: 1, title: 'A')],
        onSelected: (_) {},
      ),
    );
    await t.pumpWidget(const SizedBox.shrink());
    expect(t.takeException(), isNull);
  });
}
