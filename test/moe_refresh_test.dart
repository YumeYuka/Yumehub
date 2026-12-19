import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';

void main() {
  testWidgets('Reversing a pull on a short clamped list cancels the refresh', (
    t,
  ) async {
    var calls = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MoeRefresh(
            onRefresh: () async {
              calls++;
            },
            child: ListView(
              physics: const MoeRefreshPhysics(parent: ClampingScrollPhysics()),
              children: const [Text('row')],
            ),
          ),
        ),
      ),
    );
    final finger = await t.startGesture(const Offset(100, 180));
    await finger.moveBy(const Offset(0, 30));
    await t.pump();
    await finger.moveBy(const Offset(0, 160));
    await t.pump();
    expect(t.getTopLeft(find.text('row')).dy, greaterThan(56));
    await finger.moveBy(const Offset(0, -110));
    await t.pump();
    await finger.up();
    await t.pumpAndSettle();
    expect(calls, 0);
    expect(find.byType(MoeProgressRing), findsNothing);
  });
  for (final inline in [true, false]) {
    testWidgets(
      'Only release past threshold refreshes; retained rows, inline=$inline',
      (t) async {
        final done = Completer<void>();
        var calls = 0;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MoeRefresh(
                inline: inline,
                onRefresh: () {
                  calls++;
                  return done.future;
                },
                child: CustomScrollView(
                  physics: const MoeRefreshPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: [
                    if (inline)
                      const SliverToBoxAdapter(child: MoeRefreshSpace()),
                    const SliverToBoxAdapter(
                      child: SizedBox(height: 200, child: Text('retained')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final list = find.byType(CustomScrollView);
        final row = find.text('retained');
        final original = t.element(row);
        final start = t.getTopLeft(row).dy;
        await t.drag(list, const Offset(0, 64));
        await t.pumpAndSettle();
        expect(calls, 0);
        final drag = await t.startGesture(t.getCenter(list));
        await drag.moveBy(const Offset(0, 30));
        await t.pump();
        await drag.moveBy(const Offset(0, 145));
        await t.pump();
        expect(calls, 0);
        expect(find.byType(MoeProgressRing), findsOneWidget);
        await drag.up();
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        expect(calls, 1);
        expect(t.getTopLeft(row).dy, closeTo(start + 56, .1));
        await t.drag(list, const Offset(0, 180));
        await t.pump();
        expect(calls, 1);
        done.complete();
        await t.pumpAndSettle();
        expect(t.element(row), same(original));
        expect(find.byType(MoeProgressRing), findsNothing);
        expect(t.getTopLeft(row).dy, start);
      },
    );
  }
  testWidgets(
    'A short first page does not drop spare skeletons before reveal',
    (t) async {
      Future<void> draw(bool waiting) => t.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            slivers: [
              SkeletonSliver(
                ids: waiting ? [] : ['a'],
                loading: waiting,
                appending: false,
                placeholder: const SizedBox(height: 60, child: Text('pending')),
                itemBuilder: (_, _) => const Text('row'),
              ),
            ],
          ),
        ),
      );
      await draw(true);
      await draw(false);
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('pending'), findsNWidgets(4));
      await t.pumpAndSettle();
      expect(find.text('pending'), findsNothing);
      expect(find.byType(SkeletonSwap), findsOneWidget);
    },
  );
}
