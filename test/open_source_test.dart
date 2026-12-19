import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/features/settings/open_source_page.dart';
import 'package:yumehub/features/settings/settings_page.dart';

import 'fixture.dart';

void main() {
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  const indexPath = 'assets/open_source/index.json';
  const noticesPath = 'assets/open_source/notices.json';

  test('credits cover runtime dependencies exactly and have local notices', () {
    Map read(String path) => jsonDecode(File(path).readAsStringSync()) as Map;
    final graph = {
      for (final p in read('.dart_tool/package_graph.json')['packages'])
        p['name']: p,
    };
    final runtime = <String>{};
    void visit(String name) {
      if (!runtime.add(name)) return;
      for (final other in graph[name]['dependencies']) {
        visit(other);
      }
    }

    final direct = Set<String>.from(graph['yumehub']['dependencies']);
    direct.forEach(visit);
    final index = read(indexPath);
    final notices = read(noticesPath);
    for (final key in ['direct', 'indirect']) {
      final rows = (index[key] as List).cast<Map>();
      expect(
        rows.map((p) => p['name']),
        unorderedEquals(key == 'direct' ? direct : runtime.difference(direct)),
      );
      for (final p in rows) {
        final version = graph[p['name']]['version'];
        expect(p['version'], version == '0.0.0' ? isNot('0.0.0') : version);
      }
    }
    expect(notices, isNot(contains('yumehub')));
    for (final rows in index.values) {
      for (final item in rows) {
        final uri = Uri.parse(item['url']);
        expect(uri.path.toLowerCase(), isNot(startsWith('/yumeyuka/yumehub')));
        expect(uri.scheme, 'https');
        expect(uri.host, isNotEmpty);
        expect(uri.userInfo, isEmpty);
        if (item['notice'] == 'registry') {
          expect(item['name'], 'sky_engine');
        } else {
          expect(notices[item['notice']], isNotEmpty, reason: item['name']);
        }
      }
    }
    expect(notices['katex'], contains('Khan Academy'));
    expect(notices['lucide'], contains('Cole Bemis'));
    expect(notices['glasmio'], contains('NEORUAA'));
  });

  testWidgets(
    'settings lists third parties and opens their project URLs externally',
    (t) async {
      final calls = <MethodCall>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (
        call,
      ) async {
        calls.add(call);
        return true;
      });
      await mount(t, const SettingsPage());
      await t.scrollUntilVisible(
        find.text('开源说明'),
        320,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await tap(t, find.text('开源说明'));
      expect(find.text('Flutter 许可声明'), findsOneWidget);
      expect(find.text('第三方项目 · 3'), findsOneWidget);
      expect(find.textContaining('Yumehub'), findsNothing);
      await tap(t, find.text('Glasmio'));
      expect(calls.single.method, 'launch');
      expect(
        calls.single.arguments['url'],
        'https://github.com/YumeYuka/Glasmio',
      );
      expect(calls.single.arguments['useWebView'], isFalse);
      expect(calls.single.arguments['useSafariVC'], isFalse);
      // Preload the real large asset outside the fake clock (UTF-8 isolate).
      await t.runAsync(
        () => rootBundle.loadStructuredData<Map<String, String>>(
          noticesPath,
          (data) async => (jsonDecode(data) as Map).cast<String, String>(),
        ),
      );
      await tap(t, find.byTooltip('查看 Glasmio 许可证'));
      expect(find.byType(SelectableText), findsOneWidget);
      expect(
        t.widget<SelectableText>(find.byType(SelectableText)).data,
        contains('Copyright 2026 NEORUAA'),
      );
      expect(calls, hasLength(1));
    },
  );

  testWidgets(
    'search supports package names, purposes and licenses, including narrow screens',
    (t) async {
      t.view.physicalSize = const Size(320, 680);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await mount(t, const OpenSourcePage());
      await tap(t, find.byTooltip('搜索'));
      Future<void> search(String value) async {
        await t.enterText(find.byType(EditableText), value);
        await t.pump(const Duration(milliseconds: 300));
        await t.pumpAndSettle();
      }

      await search('no-result-xyz');
      expect(find.text('没有匹配的项目'), findsOneWidget);
      await search('状态表情');
      expect(find.text('GitHub gemoji'), findsOneWidget);
      await search('yumehub');
      expect(find.text('没有匹配的项目'), findsOneWidget);
      await search('cc by 4.0');
      expect(find.text('Material Icons'), findsOneWidget);
      await search('FLUTTER_SECURE_STORAGE_PLATFORM_INTERFACE');
      expect(
        find.text('flutter_secure_storage_platform_interface'),
        findsOneWidget,
      );
      expect(find.text('间接依赖 · 1'), findsOneWidget);
      expect(t.takeException(), isNull);
      await search('');
      expect(find.text('Flutter 许可声明'), findsOneWidget);
    },
  );

  testWidgets('English locale and failure to launch provide a copyable URL', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({'yumehub_lang': 'en'});
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      launcher,
      (_) async => false,
    );
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      },
    );
    await mount(t, const OpenSourcePage(), reset: false);
    expect(find.text('Open source'), findsOneWidget);
    await tap(t, find.text('Glasmio'));
    expect(find.text('Could not open source'), findsOneWidget);
    await tap(t, find.text('Copy link'));
    expect(copied, 'https://github.com/YumeYuka/Glasmio');
  });
}
