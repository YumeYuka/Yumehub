import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/workflow_status.dart';
import 'package:yumehub/ui/widgets/moe_search_toolbar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/features/home/home_page.dart';
import 'package:yumehub/features/notifications/notifications_page.dart';
import 'package:yumehub/main.dart' show MainShell;
import 'fixture.dart';

void main() {
  testWidgets('Back dismisses floating inbox search before returning to Home', (
    t,
  ) async {
    await mount(t, const MainShell());
    await t.tapAt(t.getCenter(find.byIcon(LucideIcons.inbox)));
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('搜索').hitTestable());
    expect(find.byType(MoeSearchToolbar), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(MoeSearchToolbar), findsNothing);
    expect(find.text('收件箱').hitTestable(), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byTooltip('编辑首页').hitTestable(), findsOneWidget);
  });
  test('Notification metadata survives local read state changes', () {
    final row = NotificationItem.fromGraph({
      'id': 'pr',
      'isUnread': true,
      'subject': {
        '__typename': 'PullRequest',
        'isDraft': true,
        'pullRequestState': 'OPEN',
        'url': 'https://github.com/example/demo/pull/22',
      },
    }).copyWith(unread: false);
    expect(row.draft, isTrue);
    expect(row.status, 'OPEN');
    expect(row.issueNumber, 22);
    final now = DateTime.now();
    expect(
      formatRelativeTime(now.subtract(const Duration(minutes: 5))),
      '5 分钟前',
    );
    expect(
      formatRelativeTime(now.subtract(const Duration(days: 42)), isZh: false),
      '42 days ago',
    );
  });
  testWidgets(
    'CI state icons distinguish failure, pending, cancelled and success',
    (t) async {
      await mount(
        t,
        const Row(
          children: [
            WorkflowStatusIcon('FAILURE'),
            WorkflowStatusIcon('pending'),
            WorkflowStatusIcon('CANCELLED'),
            WorkflowStatusIcon('success'),
            WorkflowStatusIcon('IN_PROGRESS'),
          ],
        ),
      );
      expect(
        t.widget<Icon>(find.byIcon(LucideIcons.circleX)).color,
        YumehubColors.closedRed(false),
      );
      expect(
        t.widget<Icon>(find.byIcon(LucideIcons.circleCheck)).color,
        YumehubColors.openGreen(false),
      );
      expect(find.byIcon(LucideIcons.circleSlash), findsOneWidget);
      expect(find.byIcon(LucideIcons.clock), findsOneWidget);
      expect(find.byIcon(LucideIcons.circlePlay), findsOneWidget);
    },
  );

  test('Work order handles upgrades and removes unknown or duplicate keys', () {
    expect(decodeWorkOrder(['bad']), defaultWorkOrder);
    expect(decodeWorkOrder(['orgs', 'orgs', 'bad', '|', '|']).take(2), [
      'orgs',
      '|',
    ]);
    expect(
      decodeWorkOrder(['orgs', 'orgs', 'bad', '|', '|']),
      unorderedEquals(defaultWorkOrder),
    );
  });
  testWidgets('Home edits cancel or persist across a new ProviderScope', (
    t,
  ) async {
    await mount(t, const HomePage());
    expect(find.text('议题'), findsOneWidget);
    for (final button in ['取消', '保存']) {
      await tap(t, find.byTooltip('编辑首页'));
      await tap(t, find.byKey(const ValueKey('issues')));
      await tap(t, find.byTooltip(button));
      expect(find.text('议题'), button == '取消' ? findsOneWidget : findsNothing);
    }
    await mount(t, const HomePage(), reset: false);
    expect(find.text('议题'), findsNothing);
    expect(find.text('组织'), findsOneWidget);
  });
  testWidgets('Favorite search debounces and persists selection', (t) async {
    await mount(t, const HomePage());
    await tap(t, find.byTooltip('编辑首页'));
    await tap(t, find.text('收藏'));
    await t.enterText(find.byType(EditableText), 'demo');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    await Scrollable.ensureVisible(
      t.element(find.text('example/demo')),
      alignment: .5,
    );
    await t.pumpAndSettle();
    await tap(t, find.text('example/demo'));
    await tap(t, find.byTooltip('保存'));
    await mount(t, const HomePage(), reset: false);
    expect(find.textContaining('demo'), findsOneWidget);
  });
  testWidgets('Notification load, retry, search, unread and done', (t) async {
    final client = await mount(
      t,
      const NotificationsPage(),
      client: FixtureClient()..failRead = true,
    );
    client.failRead = false;
    await tap(t, find.text('重试'));
    expect(find.text('Message-READ'), findsOneWidget);
    expect(find.text('example/demo #12'), findsNWidgets(2));
    final top = t.getTopLeft(find.text('收件箱'));
    await tap(t, find.byTooltip('搜索'));
    expect(t.getTopLeft(find.text('收件箱')), top);
    expect(t.getTopLeft(find.byType(MoeSearchToolbar)).dy, greaterThan(top.dy));
    await t.enterText(find.byType(EditableText), 'unread');
    await t.pumpAndSettle();
    expect(find.text('Message-READ'), findsNothing);
    expect(find.text('Message-UNREAD'), findsOneWidget);
    await tap(t, find.byTooltip('搜索'));
    expect(
      t.widget<EditableText>(find.byType(EditableText)).controller.text,
      'unread',
    );
    await t.enterText(find.byType(EditableText), '');
    await tap(t, find.byTooltip('关闭'));
    expect(find.byType(MoeSearchToolbar), findsNothing);
    await tap(t, find.text('已完成'));
    expect(find.text('Message-DONE'), findsOneWidget);
    await tap(t, find.text('未读'));
    expect(find.text('Message-DONE'), findsNothing);
    expect(client.calls.last['filterBy']['statuses'], ['UNREAD']);
    for (final failure in [true, false]) {
      client.failWrite = failure;
      if (!failure) expect(find.text('通知更新失败，请重试'), findsOneWidget);
      await t.longPress(find.text('Message-UNREAD'));
      await t.pumpAndSettle();
      await tap(t, find.text('标为已读'));
      expect(
        find.text('Message-UNREAD'),
        failure ? findsOneWidget : findsNothing,
      );
    }
  });
}
