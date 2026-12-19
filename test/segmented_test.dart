import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/ui/widgets/moe_segmented.dart';
import 'fixture.dart';

void main() {
  testWidgets('Prebuilt segments can unmount without ever running layout', (
    t,
  ) async {
    await mount(
      t,
      const _SkipLayout(
        child: MoeSegmented<int>(
          items: {0: 'a', 1: 'b'},
          selected: 0,
          onSelected: null,
        ),
      ),
    );
    await t.pumpWidget(const SizedBox.shrink());
    expect(t.takeException(), isNull);
  });
  final indicator = find.byKey(const ValueKey('moe-segment-indicator'));
  late int selected;
  late List<int> changes;
  Future<void> show(
    WidgetTester t, {
    bool reduced = false,
    bool rtl = false,
    bool enabled = true,
    bool accept = true,
    bool dark = false,
  }) async {
    selected = 0;
    changes = [];
    await mount(
      t,
      Center(
        child: SizedBox(
          width: 300,
          child: Theme(
            data: dark ? ThemeData.dark() : ThemeData.light(),
            child: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Directionality(
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                child: StatefulBuilder(
                  builder: (context, update) => MoeSegmented<int>(
                    selected: selected,
                    items: const {0: 'First', 1: 'Second', 2: 'Third'},
                    onSelected: !enabled
                        ? null
                        : (value) {
                            changes.add(value);
                            if (accept) update(() => selected = value);
                          },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('Capsule inset and moving selection preserve fixed hit targets', (
    t,
  ) async {
    await show(t);
    final start = t.getCenter(find.text('First')).dx;
    final end = t.getCenter(find.text('Third')).dx;
    expect(t.getSize(indicator), const Size(96, 28));
    expect(t.getCenter(indicator).dx, closeTo(start, .01));
    await t.tap(find.text('Third'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(t.getCenter(indicator).dx, inExclusiveRange(start, end));
    await t.pumpAndSettle();
    expect(t.getCenter(indicator).dx, closeTo(end, .01));
    await t.drag(find.text('Third'), const Offset(-200, 0));
    await t.pumpAndSettle();
    expect(changes, [2, 0]);
    expect(t.getCenter(indicator).dx, closeTo(start, .01));
  });

  testWidgets('Cancelled or rejected previews roll back to the confirmed tab', (
    t,
  ) async {
    await show(t, accept: false);
    final start = t.getCenter(indicator);
    final drag = await t.startGesture(start);
    await drag.moveBy(const Offset(25, 0));
    await drag.moveBy(const Offset(90, 0));
    await t.pumpAndSettle();
    expect(t.getCenter(indicator).dx, greaterThan(start.dx));
    await drag.cancel();
    await t.pumpAndSettle();
    expect(changes, isEmpty);
    expect(t.getCenter(indicator).dx, closeTo(start.dx, .01));
    await t.drag(find.text('First'), const Offset(200, 0));
    await t.pumpAndSettle();
    expect(changes, [2]);
    expect(t.getCenter(indicator).dx, closeTo(start.dx, .01));
  });

  testWidgets(
    'RTL selection uses the dark capsule and respects reduced motion',
    (t) async {
      await show(t, reduced: true, rtl: true, dark: true);
      final decoration =
          t.widget<DecoratedBox>(indicator).decoration as ShapeDecoration;
      expect(decoration.color, const Color(0xff636366));
      final start = t.getCenter(indicator).dx;
      await t.tap(find.text('Third'));
      await t.pump();
      expect(t.getCenter(indicator).dx, closeTo(start - 200, .01));
      await t.drag(find.text('Third'), const Offset(100, 0));
      await t.pumpAndSettle();
      expect(changes, [2, 1]);
    },
  );

  testWidgets('Disabled segments do not respond to tap or drag', (t) async {
    await show(t, enabled: false);
    await t.tap(find.text('Second'));
    await t.drag(find.text('First'), const Offset(200, 0));
    await t.pumpAndSettle();
    expect(changes, isEmpty);
  });
}

// Like a transient offscreen PageView slot: build the element, skip layout.
class _SkipLayout extends SingleChildRenderObjectWidget {
  const _SkipLayout({required super.child});
  @override
  RenderBox createRenderObject(BuildContext context) => _NoLayoutBox();
}

class _NoLayoutBox extends RenderBox
    with RenderObjectWithChildMixin<RenderBox> {
  @override
  void performLayout() {
    size = constraints.smallest;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {}
}
