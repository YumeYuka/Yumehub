import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/explore/explore_page.dart';
import 'package:yumehub/features/notifications/notification_sheet.dart';
import 'package:yumehub/features/notifications/notifications_page.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/moe_search_toolbar.dart';
import 'package:yumehub/ui/widgets/moe_selection_sheet.dart';
import 'fixture.dart';

void main() {
  testWidgets(
    'Notification filter expands, searches all reasons, cancels a draft, and filters locally',
    (t) async {
      final api = await mount(t, const NotificationsPage());
      final calls = api.calls.length;
      Future<void> open() async {
        await tap(t, find.byTooltip('筛选通知'));
        final sheet = find.byType(MoeSelectionSheet);
        final start = t.getSize(sheet).height;
        await tap(
          t,
          find.descendant(of: sheet, matching: find.byTooltip('搜索')),
        );
        expect(t.getSize(sheet).height, greaterThan(start));
        await t.enterText(find.byType(EditableText), '批准');
        await t.pumpAndSettle();
        expect(find.text('请求批准部署'), findsOneWidget);
        await t.enterText(find.byType(EditableText), 'abc_zzz');
        await t.pumpAndSettle();
        expect(find.text('没有匹配的筛选项'), findsOneWidget);
        await t.enterText(find.byType(EditableText), '到了你');
        await t.pumpAndSettle();
        await tap(t, find.text('提到了你'));
      }

      await open();
      await tap(
        t,
        find.descendant(
          of: find.byType(MoeSheetHeader),
          matching: find.byTooltip('取消'),
        ),
      );
      expect(find.text('Message-READ'), findsOneWidget);
      await open();
      await tap(t, find.byTooltip('确认'));
      expect(find.text('Message-READ'), findsNothing);
      expect(find.text('Message-UNREAD'), findsOneWidget);
      expect(api.calls.length, calls);
    },
  );
  testWidgets(
    'Thread sheet preserves author, disables unsupported mutations, and closes without a write',
    (t) async {
      final graph = NotificationItem.fromGraph({
        'id': '1',
        'title': 'Subject',
        'summaryItemAuthor': {'login': 'tester'},
        'reason': 'MENTION',
      }).copyWith(unread: false);
      expect(graph.authorLogin, 'tester');
      final api = await mount(
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showMoePanel<void>(
              context: context,
              builder: (_) =>
                  NotificationSheet(graph, done: false, pending: true),
            ),
            child: const Text('Sheet'),
          ),
        ),
      );
      await tap(t, find.text('Sheet'));
      expect(find.text('tester'), findsOneWidget);
      expect(find.text('通知详情'), findsOneWidget);
      for (final label in ['标为未读', '标为完成']) {
        final row = t.widget<YumehubListRow>(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(YumehubListRow),
          ),
        );
        expect(row.onTap, isNull);
      }
      await tap(t, find.byTooltip('关闭'));
      expect(api.calls, isEmpty);
    },
  );
  testWidgets(
    'Explore sort is searchable, retains draft after closing search and avoids IME',
    (t) async {
      addTearDown(t.view.resetViewInsets);
      await mount(t, const ExplorePage());
      await tap(t, find.byTooltip('排序与筛选'));
      await tap(t, find.byTooltip('搜索').last);
      t.view.viewInsets = FakeViewPadding(
        bottom: 220 * t.view.devicePixelRatio,
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(EditableText), '最早');
      await t.pumpAndSettle();
      expect(find.text('最早优先'), findsOneWidget);
      expect(find.text('活动类型'), findsNothing);
      expect(
        t.getBottomLeft(find.byType(MoeSearchToolbar)).dy,
        lessThanOrEqualTo(380),
      );
      await tap(t, find.text('最早优先'));
      await tap(t, find.byTooltip('关闭'));
      expect(find.byType(MoeSearchToolbar), findsNothing);
      expect(
        t
            .widget<MoeChoiceRow>(
              find.ancestor(
                of: find.text('最早优先'),
                matching: find.byType(MoeChoiceRow),
              ),
            )
            .selected,
        isTrue,
      );
      await tap(t, find.byTooltip('取消'));
    },
  );
  testWidgets('Sheet blur respects saved transparency preference', (t) async {
    for (final solid in [true, false]) {
      SharedPreferences.setMockInitialValues({
        'yumehub_reduceTransparency': solid,
      });
      await mount(
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showMoePanel<void>(
              context: context,
              builder: (_) => const SizedBox(height: 200, child: Text('body')),
            ),
            child: const Text('open'),
          ),
        ),
        reset: false,
      );
      await tap(t, find.text('open'));
      expect(
        find.byType(BackdropFilter),
        solid ? findsNothing : findsOneWidget,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    }
  });
  testWidgets(
    'Predictive back preserves normal Moe push, scales both pages and cancels or commits',
    (t) async {
      final navigator = GlobalKey<NavigatorState>();
      final theme = buildYumehubTheme(
        isDark: false,
        accent: Colors.green,
        predictiveBack: true,
        backProgress: .5,
      ).copyWith(platform: TargetPlatform.android);
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: theme,
          home: const Scaffold(body: Text('home')),
        ),
      );
      final route = MoePageRoute<void>(
        builder: (_) => const Scaffold(body: Text('detail')),
      );
      navigator.currentState!.push(route);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(t.getTopLeft(find.text('detail')).dx, greaterThan(250));
      await t.pumpAndSettle();
      Future<void> event(String name, [double progress = 0]) async {
        final message = const StandardMethodCodec().encodeMethodCall(
          MethodCall(name, {
            'progress': progress,
            'swipeEdge': 0,
            'touchOffset': [10.0, 200.0],
          }),
        );
        await t.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.backGesture.name,
          message,
          (_) {},
        );
        await t.pump();
      }

      for (final cancel in [true, false]) {
        await event('startBackGesture');
        await event('updateBackGestureProgress', .6);
        expect(route.animation!.value, closeTo(.7, .01));
        expect(navigator.currentState!.userGestureInProgress, isTrue);
        await event(cancel ? 'cancelBackGesture' : 'commitBackGesture');
        expect(route.animation!.value, closeTo(.7, .01));
        await t.pumpAndSettle();
        expect(navigator.currentState!.userGestureInProgress, isFalse);
        expect(find.text('detail'), cancel ? findsOneWidget : findsNothing);
      }
      expect(find.text('home'), findsOneWidget);
    },
  );
}
