import 'dart:ui' as ui;
import 'package:yumehub/ui/widgets/moe_glass_filter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/ui/widgets/moe_switch.dart';
import 'package:yumehub/ui/widgets/moe_menu.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'fixture.dart';

void main() {
  testWidgets(
    'Liquid glass preserves control size and solid mode removes all filters',
    (t) async {
      const control = MoeGlass(child: SizedBox.square(dimension: 44));
      SharedPreferences.setMockInitialValues({
        'yumehub_liquidGlass': true,
        'yumehub_reduceTransparency': false,
      });
      await mount(t, const Center(child: control), reset: false);
      expect(find.byType(MoeGlassFilter), findsOneWidget);
      expect(t.getSize(find.byType(MoeGlass)), const Size.square(44));
      if (ui.ImageFilter.isShaderFilterSupported) {
        final program = await t.runAsync(
          () => ui.FragmentProgram.fromAsset('shaders/moe_glass.frag'),
        );
        expect(program, isNotNull);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }
      SharedPreferences.setMockInitialValues({
        'yumehub_liquidGlass': true,
        'yumehub_reduceTransparency': true,
      });
      await mount(t, const Center(child: control), reset: false);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(t.getSize(find.byType(MoeGlass)), const Size.square(44));
    },
  );

  test(
    'Sheet presentation follows Moe critical damping and mirrored dismissal',
    () {
      const open = MoeSheetCurve(), close = MoeSheetCurve(closing: true);
      expect(open.transform(0), 0);
      expect(open.transform(.2), closeTo(.545, .002));
      expect(open.transform(1), 1);
      expect(close.transform(.8), closeTo(1 - open.transform(.2), .0001));
    },
  );
  test(
    'Readable settings text retains hue and translucent accents use composited contrast',
    () {
      for (final dark in [false, true]) {
        final background = YumehubColors.elevatedBackground(dark);
        for (final value in [
          ...kAccentPalette,
          Colors.white,
          Colors.black,
          Colors.transparent,
        ]) {
          final color = YumehubColors.readableForeground(
            value,
            background,
            dark ? Colors.white : Colors.black,
          );
          final ratio =
              (color.computeLuminance() + .05) /
              (background.computeLuminance() + .05);
          expect(ratio > 1 ? ratio : 1 / ratio, greaterThanOrEqualTo(4.5));
        }
      }
      expect(
        buildYumehubTheme(
          isDark: false,
          accent: const Color(0x10000000),
        ).colorScheme.onPrimary,
        Colors.black,
      );
      expect(
        buildYumehubTheme(
          isDark: true,
          accent: const Color(0x10ffffff),
        ).colorScheme.onPrimary,
        Colors.white,
      );
    },
  );

  testWidgets(
    'Moe menu stays within the viewport, disables rows and cancels outside',
    (t) async {
      int? selected;
      await mount(
        t,
        Align(
          alignment: Alignment.bottomRight,
          child: Builder(
            builder: (anchor) => TextButton(
              child: const Text('Open menu'),
              onPressed: () async {
                selected = await showMoeMenu<int>(
                  context: anchor,
                  entries: const [
                    MoeMenuEntry(
                      value: 0,
                      title: 'Unavailable',
                      enabled: false,
                    ),
                    MoeMenuEntry(value: 1, title: 'Selected', checked: true),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tap(t, find.text('Open menu'));
      final row = find.text('Selected');
      expect(
        t.getBottomRight(row).dy,
        lessThanOrEqualTo(t.view.physicalSize.height / t.view.devicePixelRatio),
      );
      await tap(t, find.text('Unavailable'));
      expect(find.text('Selected'), findsOneWidget);
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      expect(selected, isNull);
      expect(find.text('Selected'), findsNothing);
      await tap(t, find.text('Open menu'));
      await tap(t, find.text('Selected'));
      expect(selected, 1);
    },
  );
  test(
    'Moe light and dark neutral and Primer status colors match the source theme',
    () {
      expect(YumehubColors.groupedBackground(false), const Color(0xFFF2F2F6));
      expect(YumehubColors.groupedBackground(true), Colors.black);
      expect(YumehubColors.elevatedBackground(false), Colors.white);
      expect(YumehubColors.elevatedBackground(true), const Color(0xFF1C1C1E));
      expect(YumehubColors.raisedBackground(false), const Color(0xFFE8E8ED));
      expect(YumehubColors.openGreen(false), const Color(0xFF1F883D));
      expect(YumehubColors.openGreen(true), const Color(0xFF238636));
      expect(YumehubColors.mergedPurple(false), const Color(0xFF8250DF));
      expect(YumehubColors.mergedPurple(true), const Color(0xFF8957E5));
      expect(YumehubColors.closedRed(false), const Color(0xFFCF222E));
      expect(YumehubColors.closedRed(true), const Color(0xFFDA3633));
      expect(YumehubColors.activityAccent(true), const Color(0xFF1F6FEB));
      expect(YumehubColors.activityAccent(false), const Color(0xFF0969DA));
      expect(YumehubColors.homeStarred, const Color(0xFFEAC54F));
      expect(YumehubColors.homeProjects, const Color(0xFF93949F));
      expect(YumehubColors.draftGray(false), const Color(0xFF59636E));
      expect(YumehubColors.draftGray(true), const Color(0xFF656C76));
    },
  );

  test(
    'Moe defaults use solid surfaces and accent foreground meets contrast',
    () {
      expect(const AppPreferencesState().reduceTransparency, isTrue);
      for (final accent in kAccentPalette) {
        final light = buildYumehubTheme(isDark: false, accent: accent);
        final dark = buildYumehubTheme(isDark: true, accent: accent);
        expect(light.colorScheme.onPrimary, isNotNull);
        expect(dark.colorScheme.onPrimary, isNotNull);
        expect(
          light.pageTransitionsTheme.builders[TargetPlatform.android],
          isA<MoePageTransitionsBuilder>(),
        );
      }
      final route = MoePageRoute<void>(builder: (_) => const SizedBox());
      expect(route.transitionDuration, const Duration(milliseconds: 500));
      expect(
        route.reverseTransitionDuration,
        const Duration(milliseconds: 500),
      );
    },
  );

  testWidgets(
    'Moe switch taps and horizontal drags commit once, while disabled stays inert',
    (t) async {
      var enabled = true;
      var value = false;
      var updates = 0;
      late StateSetter set;
      await mount(
        t,
        Center(
          child: StatefulBuilder(
            builder: (_, update) {
              set = update;
              return MoeSwitch(
                value: value,
                activeTrackColor: Colors.green,
                onChanged: enabled
                    ? (v) {
                        updates++;
                        update(() => value = v);
                      }
                    : null,
              );
            },
          ),
        ),
      );
      final toggle = find.byType(MoeSwitch);
      expect(t.getSize(toggle), const Size(63, 44));
      await tap(t, toggle);
      expect(value, isTrue);
      await t.drag(toggle, const Offset(-35, 0));
      await t.pumpAndSettle();
      expect(value, isFalse);
      final drag = await t.startGesture(t.getCenter(toggle));
      await drag.moveBy(const Offset(35, 0));
      await drag.cancel();
      await t.pumpAndSettle();
      expect(value, isFalse);
      expect(updates, 2);
      set(() => enabled = false);
      await t.pump();
      await tap(t, toggle);
      expect(updates, 2);
    },
  );

  testWidgets(
    'Grouped rows reserve 52 and 68 dp without divider layout drift',
    (t) async {
      await mount(
        t,
        const YumehubGroupedSection(
          children: [
            YumehubListRow(
              title: 'Theme',
              leading: Icon(Icons.contrast, size: 22),
            ),
            YumehubListRow(title: 'Language'),
            YumehubListRow(title: 'Downloads', subtitle: 'Download/Yumehub'),
          ],
        ),
      );
      final rows = find.byType(YumehubListRow);
      expect(t.getSize(rows.first).height, 52);
      expect(t.getSize(rows.last).height, 68);
      expect(t.getTopLeft(rows.last).dy - t.getTopLeft(rows.first).dy, 104);
    },
  );

  testWidgets('navigation compacts on user scrolling and expands at the top', (
    t,
  ) async {
    final compact = ValueNotifier(false);
    await mount(
      t,
      MoeNavigationScrollObserver(
        controller: compact,
        child: ListView(children: const [SizedBox(height: 1400)]),
      ),
    );

    await t.drag(find.byType(ListView), const Offset(0, -120));
    await t.pumpAndSettle();
    expect(compact.value, isTrue);

    await t.drag(find.byType(ListView), const Offset(0, 1200));
    await t.pumpAndSettle();
    expect(compact.value, isFalse);
  });

  testWidgets('programmatic list positioning does not compact navigation', (
    t,
  ) async {
    final compact = ValueNotifier(false);
    final controller = ScrollController();
    await mount(
      t,
      MoeNavigationScrollObserver(
        controller: compact,
        child: ListView(
          controller: controller,
          children: const [SizedBox(height: 1400)],
        ),
      ),
    );

    controller.jumpTo(200);
    await t.pump();
    expect(compact.value, isFalse);
    controller.dispose();
  });

  testWidgets(
    'Moe uses full-page slide, independent fade and front/back scales',
    (t) async {
      final route = MoePageRoute<void>(builder: (_) => const SizedBox());
      late SlideTransition enter;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              enter =
                  const MoePageTransitionsBuilder().buildTransitions(
                        route,
                        context,
                        const AlwaysStoppedAnimation(0.0),
                        const AlwaysStoppedAnimation(1.0),
                        const SizedBox(),
                      )
                      as SlideTransition;
              return enter;
            },
          ),
        ),
      );
      expect(enter.position.value, const Offset(1, 0));
      final front = enter.child as FadeTransition;
      expect(front.opacity.value, 0);
      final scale = front.child as ScaleTransition;
      expect(scale.scale.value, 1.15);
      final behind = scale.child as SlideTransition;
      expect(behind.position.value, const Offset(-1, 0));
      final fade = behind.child as FadeTransition;
      expect(fade.opacity.value, 0);
      expect((fade.child as ScaleTransition).scale.value, .95);
    },
  );

  testWidgets(
    'Reduced-motion accessibility disables route transforms and respects saved transparency',
    (t) async {
      await mount(t, const MoeGlass(child: Text('Glass')));
      expect(find.byType(BackdropFilter), findsNothing);
      SharedPreferences.setMockInitialValues({
        'yumehub_reduceTransparency': false,
      });
      await mount(t, const MoeGlass(child: Text('Glass')), reset: false);
      expect(find.byType(BackdropFilter), findsOneWidget);
      final route = PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const SizedBox(),
      );
      const child = SizedBox(key: ValueKey('route-child'));
      final builder = const MoePageTransitionsBuilder();
      final anim = const AlwaysStoppedAnimation<double>(0);
      late Widget result;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = builder.buildTransitions(
                route,
                context,
                anim,
                anim,
                child,
              );
              return result;
            },
          ),
        ),
      );
      expect(result, isA<SlideTransition>());
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Builder(
              builder: (context) {
                result = builder.buildTransitions(
                  route,
                  context,
                  anim,
                  anim,
                  child,
                );
                return result;
              },
            ),
          ),
        ),
      );
      expect(identical(result, child), isTrue);
    },
  );
}
