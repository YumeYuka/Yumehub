import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/ui/widgets/moe_navigation.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'fixture.dart';

void main() {
  final main = find.byType(MoeGlass).first;
  final profile = find.byType(MoeGlass).last;
  final indicator = find.byKey(const ValueKey('moe-tab-indicator'));
  final explore = find.byIcon(Icons.explore);
  late StateSetter update;
  late bool compact;
  late int selected, visits;

  Future<void> showBar(
    WidgetTester t, {
    double width = 360,
    bool reduced = false,
  }) async {
    compact = false;
    selected = 2;
    visits = 0;
    await mount(
      t,
      MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: SizedBox(
          width: width,
          child: StatefulBuilder(
            builder: (_, setState) {
              update = setState;
              return MoeNavigation(
                tabs: const [
                  (Icons.home, 'Home'),
                  (Icons.inbox, 'Notifications'),
                  (Icons.explore, 'Explore'),
                ],
                selected: selected,
                onSelected: (index) => update(() => selected = index),
                compact: compact,
                onExpand: () => update(() => compact = false),
                avatar: const Icon(Icons.person),
                profileLabel: 'Profile',
                onProfile: () => visits++,
              );
            },
          ),
        ),
      ),
    );
  }

  testWidgets(
    'Navigation morph keeps avatar centered, moves selected icon and expands on tap',
    (t) async {
      await showBar(t);
      final start = t.getTopLeft(main);
      final avatar = t.getCenter(profile);
      final icon = t.getCenter(explore);
      expect(t.getSize(main), const Size(294, 58));
      expect(t.getSize(profile), const Size.square(58));
      update(() => compact = true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      expect(t.getSize(main).width, inExclusiveRange(44, 294));
      expect((t.getCenter(profile) - avatar).distance, lessThan(.001));
      expect(t.getCenter(explore).dx, inExclusiveRange(start.dx + 29, icon.dx));
      await t.pumpAndSettle();
      expect(t.getSize(main), const Size.square(44));
      expect(t.getSize(profile), const Size.square(44));
      expect(t.getTopLeft(main), start + const Offset(7, 7));
      expect(t.getCenter(explore), t.getCenter(main));
      expect((t.getCenter(profile) - avatar).distance, lessThan(.001));
      await tap(t, profile);
      expect(visits, 1);
      await tap(t, main);
      expect(selected, 2);
      expect(t.getSize(main), const Size(294, 58));
    },
  );

  testWidgets('Reversing during compaction does not reset the moving surface', (
    t,
  ) async {
    await showBar(t, width: 240);
    update(() => compact = true);
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    final size = t.getSize(main);
    update(() => compact = false);
    await t.pump();
    // Live bindings keep ticking while the rebuild is scheduled. The spring
    // can carry through another frame, but must not reset to either endpoint.
    final retargeted = t.getSize(main);
    expect(retargeted.width, inExclusiveRange(44, 174));
    expect(retargeted.width, lessThanOrEqualTo(size.width + .01));
    expect(
      (174 - retargeted.width) / 130,
      closeTo((58 - retargeted.height) / 14, .001),
    );
    await t.pumpAndSettle();
    expect(t.getSize(main), const Size(174, 58));
  });

  testWidgets('Reduced motion snaps both navigation springs immediately', (
    t,
  ) async {
    await showBar(t, reduced: true);
    update(() => compact = true);
    await t.pump();
    expect(t.getSize(main), const Size.square(44));
    update(() {
      compact = false;
      selected = 0;
    });
    await t.pump();
    expect(t.getSize(main), const Size(294, 58));
    expect(
      t.getCenter(indicator).dx,
      closeTo(t.getCenter(find.byIcon(Icons.home)).dx, .01),
    );
  });

  testWidgets('Tab selection slides across the bar and can be dragged back', (
    t,
  ) async {
    await showBar(t);
    final from = t.getCenter(indicator).dx;
    final home = t.getCenter(find.byIcon(Icons.home));
    await t.tapAt(home);
    await t.pump();
    await t.pump(const Duration(milliseconds: 90));
    expect(selected, 0);
    expect(t.getCenter(indicator).dx, inExclusiveRange(home.dx, from));
    await t.pumpAndSettle();
    final drag = await t.startGesture(home);
    await drag.moveBy(const Offset(30, 0));
    await drag.moveBy(const Offset(110, 0));
    await drag.cancel();
    await t.pumpAndSettle();
    expect(selected, 0);
    expect(t.getCenter(indicator).dx, closeTo(home.dx, .01));
    await t.dragFrom(home, const Offset(115, 0));
    await t.pumpAndSettle();
    expect(selected, 1);
  });
}
