import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'dart:async';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/features/repositories/repository_card.dart';
import 'package:yumehub/core/locale/app_strings.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/ui/widgets/moe_animated_icon.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/refreshable_list.dart';

const _placeholder = SizedBox(
  width: 200,
  height: 60,
  child: Text('placeholder'),
);
Widget panel(Widget? body, {bool reduced = false}) => MaterialApp(
  home: Scaffold(
    body: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Align(
        alignment: Alignment.topLeft,
        child: SkeletonSwap(placeholder: _placeholder, child: body),
      ),
    ),
  ),
);

void main() {
  testWidgets('README lines start at the heading margin in LTR and RTL', (
    t,
  ) async {
    for (final direction in TextDirection.values) {
      await t.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: const Align(
              child: SizedBox(
                width: 360,
                child: MarkdownSkeleton(compact: true),
              ),
            ),
          ),
        ),
      );
      final blocks = find.byType(SkeletonBlock);
      expect(blocks, findsNWidgets(6));
      double edge(int i) => direction == TextDirection.ltr
          ? t.getTopLeft(blocks.at(i)).dx
          : t.getTopRight(blocks.at(i)).dx;
      for (var i = 3; i < 6; i++) {
        expect(edge(i), closeTo(edge(0), .01));
      }
    }
  });

  testWidgets(
    'Repository card keeps its surface and scrollable through reveal and refresh',
    (t) async {
      var page = Completer<List<RepoItem>>();
      final item = RepoItem.fromJson({
        'full_name': 'example/demo',
        'language': 'Dart',
        'stargazers_count': 1000,
      });
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepositoryCards(
              load: (_) async => (items: await page.future, next: null),
              strings: const AppStrings(AppLanguage.en),
            ),
          ),
        ),
      );
      final cards = find.byType(YumehubGroupedSection);
      final first = t.element(cards.first);
      final scroll = t.element(find.byType(CustomScrollView));
      expect(cards, findsNWidgets(4));
      page.complete([item]);
      await t.pump();
      await t.pump(const Duration(milliseconds: 240));
      expect(cards, findsNWidgets(4));
      expect(t.element(cards.first), same(first));
      await t.pumpAndSettle();
      expect(t.element(cards), same(first));
      expect(
        t.getTopRight(find.text('Dart')).dx,
        closeTo(t.getTopRight(find.byType(RepositoryResultCard)).dx - 16, .01),
      );
      page = Completer<List<RepoItem>>();
      unawaited(t.widget<MoeRefresh>(find.byType(MoeRefresh)).onRefresh());
      await t.pump();
      expect(find.byType(CardSkeleton), findsNothing);
      page.complete([item]);
      await t.pumpAndSettle();
      expect(t.element(find.byType(CustomScrollView)), same(scroll));
      expect(t.element(cards), same(first));
    },
  );
  testWidgets(
    'Static pending slot, overlapping minima, hit testing and stable body',
    (t) async {
      var taps = 0;
      final body = GestureDetector(
        onTap: () => taps++,
        behavior: HitTestBehavior.opaque,
        child: const SizedBox(width: 200, height: 160, child: Text('ready')),
      );
      await t.pumpWidget(panel(null));
      await t.pumpAndSettle(const Duration(milliseconds: 10));
      expect(t.binding.hasScheduledFrame, isFalse);
      await t.pumpWidget(panel(body));
      final element = t.element(find.text('ready'));
      double height() => t.getSize(find.byType(SkeletonSwap)).height;
      await t.pump(const Duration(milliseconds: 390));
      expect(height(), 60);
      await t.tapAt(const Offset(20, 20));
      expect(taps, 0);
      await t.pump(const Duration(milliseconds: 100));
      expect(height(), inExclusiveRange(60, 160));
      await t.tapAt(const Offset(20, 20));
      expect(taps, 1);
      await t.pumpAndSettle();
      expect(height(), 160);
      expect(t.element(find.text('ready')), same(element));
      expect(find.text('placeholder'), findsNothing);
    },
  );
  testWidgets('Wait for the route plus 220 ms, not the sum of both holds', (
    t,
  ) async {
    final ready = ValueNotifier(false);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('open'))));
    Navigator.of(t.element(find.text('open'))).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 500),
        pageBuilder: (_, _, _) => Scaffold(
          body: Align(
            child: ValueListenableBuilder(
              valueListenable: ready,
              builder: (_, show, _) => SkeletonSwap(
                placeholder: _placeholder,
                child: show ? const SizedBox(height: 140, width: 200) : null,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    ready.value = true;
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 401));
    await t.pump(const Duration(milliseconds: 200));
    expect(t.getSize(find.byType(SkeletonSwap)).height, 60);
    await t.pump(const Duration(milliseconds: 80));
    expect(t.getSize(find.byType(SkeletonSwap)).height, greaterThan(60));
    await t.pumpAndSettle();
    ready.dispose();
  });
  testWidgets('Reduced motion, reversal and disposal cancel delayed slots', (
    t,
  ) async {
    const body = Text('cached');
    await t.pumpWidget(panel(body));
    expect(find.text('placeholder'), findsNothing);
    await t.pumpWidget(panel(null));
    await t.pump(const Duration(milliseconds: 90));
    await t.pumpWidget(panel(body));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('placeholder'), findsNothing);
    await t.pumpWidget(panel(null));
    await t.pump(const Duration(milliseconds: 125));
    expect(find.text('placeholder'), findsOneWidget);
    await t.pumpWidget(panel(body));
    await t.pump(const Duration(milliseconds: 470));
    await t.pumpWidget(panel(null));
    await t.pumpWidget(panel(body, reduced: true));
    expect(find.text('placeholder'), findsNothing);
    await t.pumpWidget(panel(body));
    await t.pumpWidget(panel(null));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Initial slots follow ids through reorder, append skips prepended rows',
    (t) async {
      Future<void> render(
        List<String> ids, {
        bool loading = false,
        bool append = false,
      }) => t.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            slivers: [
              SkeletonSliver(
                ids: ids,
                loading: loading,
                appending: append,
                placeholder: _placeholder,
                itemBuilder: (_, i) =>
                    SizedBox(height: 60, child: Text(ids[i])),
              ),
            ],
          ),
        ),
      );
      Element slot(String text) => t.element(
        find.ancestor(of: find.text(text), matching: find.byType(SkeletonSwap)),
      );
      await render([], loading: true);
      expect(find.byType(SkeletonSwap), findsNWidgets(4));
      final first = t.element(find.byType(SkeletonSwap).first);
      await render(['a', 'b']);
      expect(slot('a'), same(first));
      await t.pumpAndSettle();
      await render(['b', 'a'], loading: true, append: true);
      expect(slot('a'), same(first));
      final tail = slot('placeholder');
      await render(['new', 'b', 'a', 'c']);
      expect(slot('c'), same(tail));
      expect(slot('new'), isNot(same(tail)));
      await t.pumpAndSettle();
      await render(['a', 'b'], loading: true);
      expect(find.text('placeholder'), findsNothing);
    },
  );
  testWidgets(
    'Refresh failure preserves rows, denied access drops them, retry recovers',
    (t) async {
      var request = Completer<List<String>>();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RefreshableList<String>(
              load: () => request.future,
              empty: const Text('empty'),
              error: 'failed',
              retry: 'retry',
              builder: (items) =>
                  ListView(children: [for (final item in items) Text(item)]),
            ),
          ),
        ),
      );
      request.complete(['first']);
      await t.pumpAndSettle();
      final first = t.element(find.text('first'));
      request = Completer<List<String>>();
      final refresh = t.widget<MoeRefresh>(find.byType(MoeRefresh)).onRefresh;
      unawaited(refresh());
      await t.pump();
      expect(find.byType(SkeletonRows), findsNothing);
      request.completeError(StateError('offline'));
      await t.pumpAndSettle();
      expect(t.element(find.text('first')), same(first));
      request = Completer<List<String>>();
      await t.tap(find.text('failed · retry'));
      final options = RequestOptions(path: '/');
      request.completeError(
        DioException(
          requestOptions: options,
          response: Response(requestOptions: options, statusCode: 403),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('first'), findsNothing);
      request = Completer<List<String>>();
      await t.tap(find.text('retry'));
      await t.pump();
      request.complete(['second']);
      await t.pumpAndSettle();
      expect(find.text('second'), findsOneWidget);
    },
  );
  testWidgets(
    'All placeholder layouts fit a narrow dark viewport with scaled fonts',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: SizedBox(
                width: 260,
                child: SkeletonPage(
                  child: Column(
                    children: [
                      for (final shape in CardShape.values)
                        CardSkeleton(shape, cover: true),
                      const SourceSkeleton(),
                      const MarkdownSkeleton(),
                      const HeaderSkeleton(profile: true),
                      const SkeletonRows(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      await t.pumpAndSettle();
      expect(t.binding.hasScheduledFrame, isFalse);
    },
  );
  testWidgets(
    'Incoming star outlives the outgoing glyph; reduced motion is immediate',
    (t) async {
      Widget icon(IconData data, {bool reduced = false}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: MoeAnimatedIcon(data, size: 22),
        ),
      );
      await t.pumpWidget(icon(Icons.add));
      await t.pumpWidget(icon(Icons.star));
      await t.pump(const Duration(milliseconds: 60));
      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(find.byIcon(Icons.star), findsOneWidget);
      await t.pump(const Duration(milliseconds: 80));
      expect(find.byIcon(Icons.add), findsNothing);
      await t.pumpWidget(icon(Icons.check, reduced: true));
      expect(find.byIcon(Icons.star), findsNothing);
      expect(find.byIcon(Icons.check), findsOneWidget);
    },
  );
}
