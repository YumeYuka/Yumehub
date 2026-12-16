import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/features/markdown/svg_scene.dart';
import 'package:yumehub/features/markdown/svg_timeline.dart';

const moving = '''<svg width="100" height="20"><style>
:root{--first:#00ff00;--next:#0000ff}
.cell{fill:var(--first);animation:none 2s linear infinite;width:20px;height:20px}
@keyframes move{0%,10%{transform:translate(0px,0px);fill:var(--first)}90%,100%{transform:translate(80px,0px);fill:var(--next)}}
.cell.live{animation-name:move}
</style><rect class="cell live"/></svg>''';
void main() {
  test(
    'Linked badge gradients and multiline descriptions keep their geometry',
    () {
      final scene = parseSvgScene(
        '''<svg width="120" height="32"><style>.label{fill:white}</style>
 <linearGradient id="s" x2="0" y2="100%"><stop offset="0" stop-color="#fff" stop-opacity=".1"/><stop offset="1" stop-opacity=".1"/></linearGradient>
 <a href="https://example.org"><rect width="120" height="32" fill="url(#s)"/><text class="label"><tspan>first</tspan><tspan dy="15">second</tspan></text></a></svg>''',
      )!;
      final group = scene.root.children.single;
      expect(group.children.last.style['content'], 'first\nsecond');
      expect(
        scene
            .gradients[group.children.first.style['fill']]!
            .stops
            .first['stop-opacity'],
        '.1',
      );
    },
  );
  test(
    'Multi-selector keyframes resolve variables before interpolation and loop',
    () {
      final scene = parseSvgScene(moving)!;
      expect(scene.duration, 2000);
      expect(scene.repeat, isTrue);
      final cell = scene.root.children.single;
      expect(cell.style['fill'], '#00ff00');
      final fill = cell.tracks.firstWhere((t) => t.property == 'fill');
      expect(fill.values, ['#00ff00', '#00ff00', '#0000ff', '#0000ff']);
      expect(fill.sample(3000).t, closeTo(.5, 1e-6));
    },
  );
  test(
    'Animated text paths are sequenced instead of overprinting each other',
    () {
      final scene = parseSvgScene(
        '''<svg viewBox="0 0 200 30">
 <path id="a"><animate attributeName="d" values="m0,15 h0;m0,15 h200;m0,15 h0" dur="2s" keyTimes="0;0.7;1"/></path>
 <path id="b"><animate attributeName="d" values="m0,15 h0;m0,15 h200;m0,15 h0" dur="1s"/></path>
 <text><textPath href="#a">first</textPath></text><text><textPath href="#b">second</textPath></text></svg>''',
      )!;
      final text = scene.root.children.where((e) => e.tag == 'text').toList();
      expect(scene.duration, 3000);
      expect(text.first.tracks.single.sample(1400).index, 1);
      expect(text.last.tracks.single.progress(1500), 0);
      expect(text.last.tracks.single.progress(2500), .5);
    },
  );
  test('Badge logo supports bounded inline SVG only, never a remote image', () {
    final payload = base64Encode(
      utf8.encode(
        '<svg viewBox="0 0 10 10"><rect width="10" height="10"/></svg>',
      ),
    );
    final scene = parseSvgScene(
      '''<svg width="150" height="20"><image href="https://example.org/icon"/><image width="12" height="12" href="data:image/svg+xml;base64,$payload"/><text textLength="40">Label</text></svg>''',
    )!;
    expect(scene.root.children.map((e) => e.tag), ['svg', 'text']);
    expect(scene.root.children.first.style['width'], '12');
    expect(
      parseSvgScene('<svg width="4" height="5"><path d="M0 0"/></svg>'),
      isNull,
    );
  });
  testWidgets('Canvas animation actually moves and recolors pixels over time', (
    t,
  ) async {
    final key = GlobalKey();
    await t.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: NativeSvg(scene: parseSvgScene(moving)!),
          ),
        ),
      ),
    );
    Future<List<int>> pixel(int x) async {
      final box =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      return (await t.runAsync(() async {
        final im = await box.toImage();
        final bytes = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
        im.dispose();
        return bytes!.buffer.asUint8List((1000 + x) * 4, 4).toList();
      }))!;
    }

    await t.pump();
    expect(await pixel(10), [0, 255, 0, 255]);
    await t.pump(const Duration(milliseconds: 1900));
    expect(await pixel(10), [0, 0, 0, 0]);
    expect(await pixel(90), [0, 0, 255, 255]);
    await t.pumpWidget(const SizedBox());
  });
}
