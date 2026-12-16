import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/features/markdown/documents.dart';
import 'package:yumehub/features/settings/settings_page.dart';
import 'package:yumehub/features/settings/accent_picker.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/ui/widgets/moe_slider.dart';
import 'fixture.dart';

void main() {
  testWidgets('Dark slider uses a full-height fill and reaches 1% in RTL', (
    t,
  ) async {
    double value = .505;
    await mount(
      t,
      Theme(
        data: buildYumehubTheme(isDark: true, accent: kAccentPalette.first),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Center(
            child: SizedBox(
              width: 280,
              child: StatefulBuilder(
                builder: (context, update) => MoeSlider(
                  value: value,
                  label: 'Back',
                  min: .01,
                  color: kAccentPalette.first,
                  onChanged: (v) => update(() => value = v),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final fill = find.byKey(const ValueKey('moe-slider-fill'));
    expect(t.getSize(fill), const Size(140, 6));
    expect(
      t.getTopRight(fill).dx,
      closeTo(t.getTopRight(find.byType(MoeSlider)).dx, .01),
    );
    await t.drag(find.byType(MoeSlider), const Offset(160, 0));
    await t.pumpAndSettle();
    expect(value, closeTo(.01, .0001));
    expect(t.getSize(fill).width, closeTo(0, .001));
  });
  testWidgets('Theme and language survive rebuilding the settings screen', (
    t,
  ) async {
    await mount(t, const SettingsPage());
    await tap(t, find.text('主题'));
    await tap(t, find.text('深色'));
    await tap(t, find.text('应用语言'));
    await tap(t, find.text('English'));
    await mount(t, const SettingsPage(), reset: false);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('App language'), findsOneWidget);
  });
  testWidgets(
    'Accent palette applies immediately and opacity survives mode changes',
    (t) async {
      await mount(t, const SettingsPage());
      await tap(t, find.text('强调色').last);
      final prefs = await SharedPreferences.getInstance();
      await tap(t, find.byKey(const ValueKey('palette-#00374A')));
      expect(prefs.getInt('yumehub_customAccent'), 0xff00374a);
      await tap(t, find.text('光谱'));
      await tap(t, find.byKey(const ValueKey('palette-#FF3B30')));
      expect(prefs.getInt('yumehub_customAccent'), 0xffff3b30);
      final slider = find.byKey(const ValueKey('accent-opacity'));
      await t.ensureVisible(slider);
      await t.pumpAndSettle();
      await tap(t, slider);
      expect(find.text('50%'), findsOneWidget);
      final dot = find.byKey(const ValueKey('quick-#34C759'));
      await t.ensureVisible(dot);
      await t.pumpAndSettle();
      await tap(t, dot);
      expect(
        prefs.getInt('yumehub_customAccent')! >> 24,
        inInclusiveRange(127, 128),
      );
    },
  );
  testWidgets('Accent picker saves a custom slider color', (t) async {
    await mount(t, const SettingsPage());
    await tap(t, find.text('默认').first);
    await tap(t, find.text('自定义'));
    await tap(t, find.text('滑块'));
    final picker = find.byType(AccentPicker);
    final slider = find
        .descendant(of: picker, matching: find.byType(Slider))
        .first;
    final track = find
        .descendant(
          of: picker,
          matching: find.byKey(const ValueKey('moe-slider-fill')),
        )
        .first;
    expect(t.getSize(track).height, 6);
    expect(t.getSize(track).width, greaterThan(0));
    await tap(t, slider);
    await tap(t, find.byTooltip('关闭'));
    await mount(t, const SettingsPage(), reset: false);
    expect(find.text('自定义'), findsOneWidget);
    await tap(t, find.text('自定义'));
    await tap(t, find.text('默认'));
    await mount(t, const SettingsPage(), reset: false);
    expect(find.text('默认'), findsOneWidget);
    await tap(t, find.text('强调色').last);
    expect(find.text('滑块'), findsOneWidget);
  });
  testWidgets(
    'Reader TOC jumps to headings, remembers position and skips fenced headings',
    (t) async {
      final text =
          '# Start\n\n```\n# Not a heading\n```\n\n${List.filled(48, 'Sample text').join('\n\n')}\n\n## Finish\n\nEnd';
      final page = DocumentReader(title: 'reader.md', text: text);
      await mount(t, page);
      await tap(t, find.byTooltip('目录'));
      expect(find.text('Not a heading'), findsNothing);
      await tap(
        t,
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('Finish'),
        ),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getDouble(DocumentStore('example').positionKey('reader.md')),
        greaterThan(400),
      );
      await mount(t, page, reset: false);
      final end = find.byType(YumehubMarkdownView).last;
      expect(
        t.getTopLeft(end).dy,
        lessThan(t.getSize(find.byType(Scaffold).first).height),
      );
    },
  );
}
