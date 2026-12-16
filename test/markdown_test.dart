import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:yumehub/features/markdown/documents.dart';
import 'package:yumehub/features/markdown/markup.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';

void main() {
  test(
    'Linked heading logos remain tappable images rather than underlined text',
    () {
      final logo =
          parseMarkup('''<a href="https://example.org/">
  <h1 align="center">
    <picture><img alt="Project" src="logo.png"></picture>
  </h1>
</a>''', false).single
              as md.Element;
      expect(logo.tag, 'img');
      expect(logo.attributes['src'], 'logo.png');
      expect(logo.attributes['href'], 'https://example.org/');
    },
  );
  test(
    'README picture selects theme and preserves its link, not event attributes',
    () {
      const input = '''<div align="center">
<a href="https://example.org">
<picture><source media="(prefers-color-scheme: dark)" srcset="dark.svg"/>
<img src="light.svg" alt="chart" onerror="bad"/></picture>
</a><script>hidden</script></div>''';
      for (final dark in [false, true]) {
        final root = parseMarkup(input, dark).single as md.Element;
        final image = root.children!.whereType<md.Element>().single;
        expect(image.tag, 'img');
        expect(image.attributes, {
          'src': dark ? 'dark.svg' : 'light.svg',
          'alt': 'chart',
          'href': 'https://example.org',
        });
        expect(root.textContent, isNot(contains('hidden')));
      }
    },
  );
  test(
    'Relative media resolves raw content but links keep the repository page',
    () {
      final base = Uri.parse('https://github.com/a/b/blob/main/docs/file.md');
      expect(
        markdownUri('../logo.svg', base, image: true).toString(),
        'https://raw.githubusercontent.com/a/b/main/logo.svg',
      );
      expect(
        markdownUri('read me.md', base).toString(),
        'https://github.com/a/b/blob/main/docs/read%20me.md',
      );
      for (final bad in [
        'javascript:void(0)',
        'file:///tmp/no',
        'data:image/svg,abc',
        'https://bad@host/a',
      ]) {
        expect(markdownUri(bad, base), isNull);
      }
    },
  );
  test('TOC does not index headings inside variable length fences', () {
    final sections = splitDocument(
      '# A\n````md\n# not heading\n```\n# still code\n````\n## B\n~~~\n## no\n~~~',
    );
    expect(sections.map((s) => s.title), ['A', 'B']);
  });
  test(
    'Offline reader isolates logins, replaces a document and keeps its base URL',
    () async {
      final dir = await Directory.systemTemp.createTemp('yume-docs');
      addTearDown(() => dir.delete(recursive: true));
      final a = DocumentStore('Alice', root: dir),
          b = DocumentStore('Bob', root: dir);
      final uri = Uri.parse('https://github.com/a/b/blob/main/file.md');
      await a.save('a/b/file.md', 'first');
      await a.save('a/b/file.md', 'second', baseUri: uri);
      expect(await b.list(), isEmpty);
      expect((await a.list()).single.baseUri, uri);
      expect(
        (await DocumentStore('alice', root: dir).open('a/b/file.md')).text,
        'second',
      );
      await a.remove('a/b/file.md');
      expect(await a.list(), isEmpty);
    },
  );
  test(
    'Saved images are deduplicated, independent of cache, replaced and deleted',
    () async {
      final root = await Directory.systemTemp.createTemp('yume-media');
      addTearDown(() => root.delete(recursive: true));
      final cache = await File('${root.path}/test.svg').writeAsString('<svg/>');
      final store = DocumentStore(
        'reader',
        root: root,
        cachedFile: (uri) async => uri.path.endsWith('.svg') ? cache : null,
      );
      final report = await store.save(
        'doc',
        '![art](./test.svg) ![duplicate](test.svg) ![missing](404.png)',
        baseUri: Uri.parse('https://github.com/org/repo/blob/main/README.md'),
      );
      expect(report, (saved: 1, total: 2));
      final snapshot = await store.open('doc');
      final copy = snapshot.images.values.single;
      expect(snapshot.images.keys.single.host, 'raw.githubusercontent.com');
      expect((await store.list()).single.count, 1);
      await cache.delete();
      expect(await copy.readAsString(), '<svg/>');
      await store.save('doc', 'updated');
      expect(await copy.exists(), isFalse);
      await cache.writeAsString('asset');
      await store.save('doc', '![other](https://example.org/asset.svg)');
      final next = (await store.open('doc')).images.values.single;
      await store.remove('doc');
      expect(await next.exists(), isFalse);
    },
  );
  testWidgets('GFM tasks, tables, formulas, HTML details and inline links', (
    t,
  ) async {
    String? target;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: YumehubMarkdownView(
              baseUri: Uri.parse('https://example.org/doc/'),
              onLinkTap: (value) => target = value,
              data: r'''# Title

- [x] **done** and [next](next.md)
- [ ] pending

| one | two |
| --- | --- |
| a | b |

```math
\frac{a}{b}
```

<details><summary>Open</summary><p>Hidden</p></details>
''',
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.check_box), findsOneWidget);
    expect(find.byType(Math), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
    await t.tap(find.text('next', findRichText: true));
    expect(target, 'https://example.org/doc/next.md');
    await t.tap(find.text('Open', findRichText: true));
    await t.pumpAndSettle();
    expect(find.text('Hidden', findRichText: true), findsOneWidget);
  });
}
