import 'package:yumehub/core/state/app_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';
import 'package:yumehub/features/repositories/star_lists.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/data/api/discovery.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/repositories/repositories_page.dart';
import 'fixture.dart';

class _Switchable extends AuthNotifier {
  _Switchable(FixtureClient client)
    : super.withState(
        client,
        const AuthState(initialized: true, activeLogin: 'example', session: 1),
      );
  void change() {
    state = state.copyWith(activeLogin: 'other', session: 2);
  }
}

class _Stars extends FixtureClient {
  Completer<void>? pauseRead;
  int writes = 0;
  int reads = 0;
  bool mismatch = false;
  Set<String> ids = {'1', 'not-in-catalog'};
  bool fail = false, loop = false;
  @override
  Future<List<RepoItem>> getStarredRepos(String? login, {int page = 1}) async =>
      [
        RepoItem.fromJson({'full_name': 'example/main'}),
      ];
  @override
  Future<Map<String, dynamic>> queryGraph(
    String query, [
    Map<String, dynamic> variables = const {},
  ]) async {
    calls.add(variables);
    final second = variables['after'] != null;
    final item = {
      'id': '1',
      'name': 'Mobile',
      'slug': 'mobile',
      'description': 'Useful Widgets',
      'items': {'totalCount': 1},
    };
    if (query.contains('RepositoryUserLists') ||
        query.contains('UpdateUserListsForItem')) {
      final write = query.contains('UpdateUserListsForItem');
      if (write) {
        writes++;
        if (fail) throw StateError('timeout');
        if (!mismatch) ids = Set<String>.from(variables['input']['listIds']);
      } else {
        reads++;
        if (reads > 1 && pauseRead != null) {
          await pauseRead!.future;
        }
      }
      final result = {
        'id': 'repo',
        'lists': {
          'nodes': [
            for (final id in ids) {'id': id},
          ],
          'pageInfo': {'hasNextPage': false},
        },
      };
      return write
          ? {
              'updateUserListsForItem': {'item': result},
            }
          : {'repository': result};
    }
    if (query.contains('query UserLists(')) {
      return {
        'user': {
          'lists': {
            'nodes': [
              item,
              if (second)
                {...item, 'id': '2', 'name': 'Desktop', 'slug': 'desktop'},
            ],
            'pageInfo': {'hasNextPage': !second || loop, 'endCursor': 'next'},
          },
        },
      };
    }
    if (query.contains('query FetchList(')) {
      return {
        'list': {
          'items': {
            'nodes': [
              {
                'owner': {'login': 'example'},
                'name': variables['slug'],
              },
            ],
            'pageInfo': {'hasNextPage': false},
          },
        },
      };
    }
    if (query.contains('mutation CreateNewList(')) {
      writes++;
      if (fail) throw StateError('timeout');
      return {
        'createUserList': {
          'list': {...item, 'name': variables['input']['name']},
        },
      };
    }
    throw StateError('Unexpected operation');
  }
}

void main() {
  test(
    'Star catalog deduplicates nodes, stops repeated cursors, and trims created names',
    () async {
      final api = _Stars();
      expect((await api.starLists('example')).map((e) => e.name), [
        'Mobile',
        'Desktop',
      ]);
      api.loop = true;
      await expectLater(api.starLists('example'), throwsFormatException);
      await expectLater(api.createStarList('  '), throwsArgumentError);
      expect((await api.createStarList('  New  ')).name, 'New');
      expect(api.calls.last['input'], {
        'name': 'New',
        'description': '',
        'isPrivate': false,
      });
    },
  );
  testWidgets(
    'Other account lists are read only; description search and confirmation select the list',
    (t) async {
      final api = _Stars();
      await mount(
        t,
        const RepositoriesPage(login: 'peer', starredOnly: true),
        client: api,
      );
      await tap(t, find.byIcon(LucideIcons.listFilter));
      expect(find.text('新建列表'), findsNothing);
      await tap(t, find.byIcon(LucideIcons.search).last);
      await t.enterText(find.byType(EditableText), 'widgets');
      await t.pumpAndSettle();
      await tap(t, find.text('Mobile'));
      await tap(t, find.byTooltip('确认'));
      expect(api.calls.last, {'login': 'peer', 'slug': 'mobile'});
      expect(find.text('example / mobile'), findsOneWidget);
      await tap(t, find.byIcon(LucideIcons.listFilter));
      await tap(t, find.text('已加星标'));
      await tap(t, find.byTooltip('确认'));
      expect(find.text('example / main'), findsOneWidget);
      expect(api.writes, 0);
    },
  );
  testWidgets(
    'Creating a public list requires confirmation and does not repeat after an uncertain result',
    (t) async {
      final api = _Stars()..fail = true;
      await mount(t, const RepositoriesPage(starredOnly: true), client: api);
      await tap(t, find.byIcon(LucideIcons.listFilter));
      await tap(t, find.text('新建列表'));
      expect(api.writes, 0);
      await t.enterText(find.byType(EditableText), 'example');
      await t.pump();
      await tap(t, find.byTooltip('创建公开列表'));
      expect(api.writes, 1);
      expect(find.textContaining('无法确认'), findsOneWidget);
      expect(
        t
            .widget<IconButton>(
              find
                  .ancestor(
                    of: find.byIcon(LucideIcons.check),
                    matching: find.byType(IconButton),
                  )
                  .last,
            )
            .onPressed,
        isNull,
      );
    },
  );

  Future<_Stars> open(WidgetTester t) async {
    final api = _Stars();
    await mount(
      t,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showMoePanel<void>(
            context: context,
            builder: (_) =>
                const RepositoryListsSheet(owner: 'example', name: 'demo'),
          ),
          child: const Text('open'),
        ),
      ),
      client: api,
    );
    await tap(t, find.text('open'));
    await tap(t, find.byIcon(LucideIcons.search));
    return api;
  }

  testWidgets(
    'Save merges only changed memberships with concurrent and undisplayed IDs',
    (t) async {
      final api = await open(t);
      await tap(t, find.text('Mobile'));
      await tap(t, find.text('Desktop'));
      api.ids.add('elsewhere');
      await tap(t, find.byTooltip('保存'));
      expect(api.writes, 1);
      expect(api.ids, {'2', 'not-in-catalog', 'elsewhere'});
      expect(api.reads, 2);
      expect(find.text('管理星标列表'), findsNothing);
    },
  );
  testWidgets('Dismissal and unchanged drafts never write memberships', (
    t,
  ) async {
    final api = await open(t);
    await tap(t, find.text('Mobile'));
    await tap(t, find.byTooltip('取消'));
    await tap(t, find.text('open'));
    await tap(t, find.byTooltip('保存'));
    expect(api.writes, 0);
  });
  testWidgets(
    'Unexpected mutation response offers a read instead of repeating a write',
    (t) async {
      final api = await open(t);
      api.mismatch = true;
      await tap(t, find.text('Mobile'));
      await tap(t, find.byTooltip('保存'));
      await tap(t, find.textContaining('未确认保存结果'));
      expect(api.writes, 1);
      expect(api.reads, 3);
      expect(find.text('Mobile'), findsOneWidget);
    },
  );

  testWidgets(
    'Account switch while re-reading memberships never submits the previous draft',
    (t) async {
      final api = _Stars()..pauseRead = Completer<void>();
      final auth = _Switchable(api);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            githubClientProvider.overrideWithValue(api),
            authProvider.overrideWith((_) => auth),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: RepositoryListsSheet(owner: 'example', name: 'demo'),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, find.text('Mobile'));
      await t.tap(find.byIcon(LucideIcons.check).first);
      await t.pump();
      expect(api.reads, 2);
      auth.change();
      await t.pump();
      api.pauseRead!.complete();
      await t.pumpAndSettle();
      expect(api.writes, 0);
      expect(find.text('Desktop'), findsNothing);
    },
  );
}
