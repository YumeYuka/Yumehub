import 'dart:convert';
import 'dart:math' as math;
import 'package:xml/xml.dart';

// This file runs in a worker isolate. Keep the result free of UI handles.
typedef Attributes = Map<String, String>;
final _number = RegExp(r'[-+]?(?:\d*\.\d+|\d+\.?\d*)(?:[Ee][-+]?\d+)?');
double svgNumber(String? s, [double fallback = 0]) {
  final n = s == null ? null : double.tryParse(_number.firstMatch(s)?[0] ?? '');
  return n != null && n.isFinite && n.abs() <= 1e7 ? n : fallback;
}

List<double> svgNumbers(String? s) => [
  for (final m in _number.allMatches(s ?? '')) svgNumber(m[0]),
];
double _ms(String? s) => svgNumber(s) * (s?.endsWith('ms') == true ? 1 : 1000);
Attributes _declarations(String text) {
  final result = <String, String>{};
  for (final part in text.split(';')) {
    final colon = part.indexOf(':');
    if (colon < 1) continue;
    final key = part.substring(0, colon).trim(),
        value = part.substring(colon + 1).trim();
    if (key == 'font') {
      final match = RegExp(r'(?:(\d00|bold)\s+)?([.\d]+px)').firstMatch(value);
      if (match != null) {
        result['font-size'] = match[2]!;
        if (match[1] != null) result['font-weight'] = match[1]!;
      }
    } else {
      result[key] = value;
    }
  }
  return result;
}

class SvgTrack {
  SvgTrack(
    this.property,
    this.times,
    this.values,
    this.duration, {
    this.delay = 0,
    this.period = 0,
    this.ease = false,
  });
  final String property;
  final List<double> times;
  final List<String> values;
  final double duration, delay, period;
  final bool ease;
  double progress(double ms) {
    final time = period > 0 ? ms % period : ms;
    final p = ((time - delay) / duration).clamp(0.0, 1.0);
    return ease ? p * p * (3 - 2 * p) : p;
  }

  ({int index, double t}) sample(double ms) {
    final p = progress(ms);
    var lo = 0, hi = times.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) ~/ 2;
      if (times[mid] <= p) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final dt = times[hi] - times[lo];
    return (
      index: lo,
      t: dt == 0 ? 1.0 : ((p - times[lo]) / dt).clamp(0.0, 1.0),
    );
  }
}

class SvgLayer {
  SvgLayer(this.tag, this.style, this.tracks, this.children);
  final String tag;
  final Attributes style;
  final List<SvgTrack> tracks;
  final List<SvgLayer> children;
}

class SvgGradient {
  const SvgGradient(this.style, this.stops);
  final Attributes style;
  final List<Attributes> stops;
}

class SvgScene {
  SvgScene(
    this.viewBox,
    this.width,
    this.height,
    this.root,
    this.duration,
    this.repeat,
    this.gradients,
  );
  final Map<String, SvgGradient> gradients;
  final List<double> viewBox;
  final double width, height, duration;
  final bool repeat;
  final SvgLayer root;
}

typedef _Frames = Map<String, Map<double, String>>;

class _Styles {
  final selectors = <String, Attributes>{};
  final keyframes = <String, _Frames>{};
  static final _rule = RegExp(r'([^{}]+)\{([^{}]*)\}');
  static final _block = RegExp(
    r'@(keyframes|supports|media|font-face)\s*([^{}]*)\{((?:[^{}]|\{[^{}]*\})*)\}',
  );
  static final _duration = RegExp(r'^(?:\d*\.)?\d+m?s$');
  _Styles(String source) {
    final vars = <String, String>{};
    for (final rule in _rule.allMatches(source)) {
      if (rule[1]!.trim() == ':root') vars.addAll(_declarations(rule[2]!));
    }
    final css = source
        .replaceAllMapped(
          RegExp(r'var\((--[\w-]+)\)'),
          (m) => vars[m[1]] ?? 'none',
        )
        .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
        .replaceAllMapped(_block, (m) {
          if (m[1] != 'keyframes') return '';
          final frames = keyframes[m[2]!.trim()] = {};
          for (final rule in _rule.allMatches(m[3]!)) {
            final props = _declarations(rule[2]!);
            for (final key in rule[1]!.split(',')) {
              final t = switch (key.trim()) {
                'from' => 0.0,
                'to' => 1.0,
                _ => svgNumber(key) / 100,
              };
              for (final p in props.entries) {
                (frames[p.key] ??= {})[t] = p.value;
              }
            }
          }
          return '';
        });
    for (final rule in _rule.allMatches(css)) {
      final props = _declarations(rule[2]!);
      for (final raw in rule[1]!.split(',')) {
        final selector = raw.trim();
        if (selector.contains(RegExp(r'\s'))) continue;
        (selectors[selector] ??= {}).addAll(props);
      }
    }
  }
  Attributes style(XmlElement node, Attributes parent) {
    final tag = node.localName;
    final attrs = {for (final a in node.attributes) a.localName: a.value};
    final classes = (attrs['class'] ?? '').split(RegExp(r'\s+'));
    final result = {
      for (final key in const [
        'fill',
        'stroke',
        'color',
        'stroke-width',
        'stroke-linecap',
        'font-size',
        'font-weight',
        'font-family',
        'text-anchor',
        'dominant-baseline',
        'fill-opacity',
        'stroke-opacity',
      ])
        if (parent[key] != null) key: parent[key]!,
      ...attrs,
      ...?selectors['*'],
      ...?selectors[tag],
      for (final c in classes) ...?selectors['.$c'],
      if (classes.length > 1) ...?selectors['.${classes.join('.')}'],
      if (attrs['id'] != null) ...?selectors['#${attrs['id']}'],
      if (attrs['style'] != null) ..._declarations(attrs['style']!),
    };
    return result;
  }

  List<SvgTrack> animations(Attributes a) {
    final animation = a['animation'] ?? '';
    final parts = animation.split(RegExp(r'\s+'));
    final frames =
        keyframes[a['animation-name'] ??
            parts.where(keyframes.containsKey).firstOrNull];
    if (frames == null) return [];
    final times = parts.where(_duration.hasMatch).toList();
    final duration = _ms(a['animation-duration'] ?? times.firstOrNull);
    if (duration <= 0) return [];
    final delay = _ms(a['animation-delay'] ?? times.elementAtOrNull(1));
    final repeat =
        parts.contains('infinite') ||
        a['animation-iteration-count'] == 'infinite';
    final result = <SvgTrack>[];
    for (final frame in frames.entries) {
      final fallback = a[frame.key] ?? (frame.key == 'opacity' ? '1' : '0');
      final values = {0.0: fallback, 1.0: fallback, ...frame.value};
      final keys = values.keys.toList()..sort();
      result.add(
        SvgTrack(
          frame.key,
          keys,
          [for (final key in keys) values[key]!],
          duration,
          delay: delay,
          period: repeat ? duration : 0,
          ease: animation.contains('ease'),
        ),
      );
    }
    return result;
  }
}

SvgTrack? _smil(XmlElement node, {double offset = 0, double cycle = 0}) {
  final attr = node.getAttribute;
  final property = attr('attributeName');
  final duration = _ms(attr('dur'));
  if (property == null || duration <= 0) return null;
  var values =
      attr(
        'values',
      )?.split(';').map((s) => s.trim()).where((s) => s.isNotEmpty).toList() ??
      [attr('from') ?? '0', attr('to') ?? '0'];
  if (values.length < 2 || values.length > 4096) return null;
  var times = svgNumbers(attr('keyTimes'));
  if (times.length != values.length) {
    times = List.generate(values.length, (i) => i / (values.length - 1));
  }
  if (node.localName == 'animateTransform') {
    values = [for (final v in values) "${attr('type')}($v)"];
  }
  return SvgTrack(
    property,
    times,
    values,
    duration,
    delay: cycle > 0 ? offset : _ms(attr('begin')),
    period: cycle > 0
        ? cycle
        : attr('repeatCount') == 'indefinite'
        ? duration
        : 0,
  );
}

/// A bounded subset for data cards, profile animations and charts. Other SVGs
/// stay on the vector_graphics backend (including ordinary icons and gradients).
SvgScene? parseSvgScene(String source) {
  if (source.length > 2400000 || source.contains('<!ENTITY')) return null;
  if (!source.contains(
    RegExp(
      r'<(?:style|animate|textPath|text\b[^>]*textLength|svg[^>]*>\s*<g[^>]*>\s*<svg)',
    ),
  )) {
    return null;
  }
  final svg = XmlDocument.parse(source).rootElement;
  if (svg.localName != 'svg') return null;
  final elements = svg.descendantElements.take(10001).toList();
  if (elements.length > 10000) return null;
  final css = elements
      .where((e) => e.localName == 'style')
      .map((e) => e.innerText)
      .join('\n');
  if (css.length > 300000) return null;
  final styles = _Styles(css);
  final gradients = <String, SvgGradient>{};
  for (final g
      in elements.where((e) => e.localName == 'linearGradient').take(128)) {
    final id = g.getAttribute('id');
    if (id == null) continue;
    final stops = g.childElements
        .where((e) => e.localName == 'stop')
        .take(64)
        .map((e) => styles.style(e, {}))
        .toList();
    if (stops.length >= 2) {
      gradients['url(#$id)'] = SvgGradient(styles.style(g, {}), stops);
    }
  }
  var box = svgNumbers(svg.getAttribute('viewBox'));
  double dimension(String name, int index) {
    final v = svg.getAttribute(name);
    final fallback = box.elementAtOrNull(index) ?? 0;
    return v == null || v.endsWith('%') ? fallback : svgNumber(v);
  }

  final width = dimension('width', 2), height = dimension('height', 3);
  if (box.length != 4) box = [0, 0, width, height];
  if (width <= 0 ||
      height <= 0 ||
      box[2] <= 0 ||
      box[3] <= 0 ||
      width > 32768 ||
      height > 32768) {
    return null;
  }
  final typing = <String, XmlElement>{};
  for (final e in elements.where((e) => e.localName == 'path')) {
    final anim = e.getElement('animate');
    final id = e.getAttribute('id');
    if (id != null && anim?.getAttribute('attributeName') == 'd') {
      typing['#$id'] = anim!;
    }
  }
  final cycle = typing.values.fold(
    0.0,
    (n, e) => n + _ms(e.getAttribute('dur')),
  );
  final reveals = <String, SvgTrack>{};
  double offset = 0;
  for (final pair in typing.entries) {
    final track = _smil(pair.value, offset: offset, cycle: cycle);
    if (track == null) continue;
    reveals[pair.key] = track;
    offset += track.duration;
  }
  double duration = 0;
  bool repeat = false;
  int totalFrames = 0, layerCount = 0, pngCount = 0;
  SvgLayer? build(XmlElement e, Attributes parent, int depth) {
    if (++layerCount > 10000 || depth > 48) return null;
    final tag = e.localName == 'a' ? 'g' : e.localName;
    if (tag == 'image') {
      // A badge logo may itself be a small embedded vector. Never resolve an
      // external reference or recurse into further nested data images.
      final uri = e.attributes
          .where((a) => a.localName == 'href')
          .firstOrNull
          ?.value;
      const pngPrefix = 'data:image/png;base64,';
      if (uri != null &&
          uri.startsWith(pngPrefix) &&
          uri.length <= 65536 &&
          pngCount < 12) {
        pngCount++;
        return SvgLayer(
          'png',
          {
            ...styles.style(e, parent),
            'bytes': uri.substring(pngPrefix.length),
          },
          [],
          [],
        );
      }
      const prefix = 'data:image/svg+xml;base64,';
      if (uri == null || !uri.startsWith(prefix) || uri.length > 65536) {
        return null;
      }
      try {
        final source = utf8.decode(base64Decode(uri.substring(prefix.length)));
        if (source.contains('<!ENTITY') || source.contains('<image')) {
          return null;
        }
        final icon = XmlDocument.parse(source).rootElement;
        if (icon.localName != 'svg') return null;
        for (final attr in ['x', 'y', 'width', 'height']) {
          final value = e.getAttribute(attr);
          if (value != null) icon.setAttribute(attr, value);
        }
        return build(icon, {}, depth + 1);
      } on FormatException {
        return null;
      }
    }
    if (!const {
      'svg',
      'g',
      'text',
      'rect',
      'path',
      'circle',
      'ellipse',
      'line',
      'polygon',
      'polyline',
      'foreignObject',
    }.contains(tag)) {
      return null;
    }
    final a = styles.style(e, parent);
    if (a['display'] == 'none' || a['visibility'] == 'hidden') return null;
    final tracks = styles.animations(a);
    for (final child in e.childElements.where(
      (n) => n.localName == 'animate' || n.localName == 'animateTransform',
    )) {
      final anim = _smil(child);
      if (anim != null && anim.property != 'd') tracks.add(anim);
    }
    if (tag == 'text' || tag == 'foreignObject') {
      final path = e.getElement('textPath');
      final href = path?.attributes
          .where((a) => a.localName == 'href')
          .firstOrNull
          ?.value;
      final reveal = reveals[href];
      if (reveal != null) {
        tracks.add(reveal);
        a['y'] =
            svgNumbers(reveal.values.first).elementAtOrNull(1)?.toString() ??
            '0';
      }
      if (tag == 'foreignObject') {
        final heading = e.childElements.firstOrNull;
        if (heading == null || !['h1', 'h2'].contains(heading.localName)) {
          return null;
        }
        a.addAll(styles.style(heading, a));
        a['fill'] = a['color'] ?? 'black';
        a['text-anchor'] = 'middle';
        a['x'] = '50%';
        a['y'] = '35';
      }
      final spans = e.childElements
          .where((c) => c.localName == 'tspan')
          .toList();
      if (spans.length > 1 &&
          spans
              .skip(1)
              .any(
                (c) =>
                    c.getAttribute('dy') != null || c.getAttribute('y') != null,
              )) {
        a['content'] = spans.map((c) => c.innerText.trim()).join('\n');
      } else {
        a['content'] = e.innerText.replaceAll(RegExp(r'\s+'), ' ').trim();
      }
    }
    for (final anim in tracks) {
      totalFrames += anim.times.length;
      if (totalFrames > 50000) {
        throw const FormatException('SVG animation too complex');
      }
      duration = math.max(
        duration,
        math.max(anim.delay + anim.duration, anim.period),
      );
      repeat = repeat || anim.period > 0;
    }
    final children = (tag == 'svg' || tag == 'g')
        ? e.childElements
              .map((c) => build(c, a, depth + 1))
              .whereType<SvgLayer>()
              .toList()
        : <SvgLayer>[];
    return SvgLayer(tag, a, tracks, children);
  }

  final root = build(svg, {}, 0);
  return root == null
      ? null
      : SvgScene(
          box,
          width,
          height,
          root,
          duration.clamp(0, 3600000),
          repeat,
          gradients,
        );
}
