import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:yumehub/ui/widgets/vector_path.dart';
import 'svg_timeline.dart';

Color? _color(String? value) {
  final s = value?.trim().toLowerCase();
  if (s == null || s == 'none') return null;
  if (s.startsWith('#')) {
    var hex = s.substring(1);
    if (hex.length == 3 || hex.length == 4) {
      hex = hex.split('').map((c) => '$c$c').join();
    }
    if (hex.length == 8) {
      hex = hex.substring(6) + hex.substring(0, 6);
    } else if (hex.length == 6) {
      hex = 'ff$hex';
    }
    return Color(int.tryParse(hex, radix: 16) ?? 0xff000000);
  }
  if (s.startsWith('rgb')) {
    final parts = svgNumbers(s);
    if (parts.length >= 3) {
      return Color.fromRGBO(
        parts[0].round(),
        parts[1].round(),
        parts[2].round(),
        parts.elementAtOrNull(3) ?? 1,
      );
    }
  }
  return const {
        'transparent': Colors.transparent,
        'purple': Color(0xff800080),
        'white': Colors.white,
        'grey': Color(0xff808080),
        'gray': Color(0xff808080),
        'red': Color(0xffff0000),
        'blue': Color(0xff0000ff),
        'green': Color(0xff008000),
      }[s] ??
      Colors.black;
}

typedef _Draw = void Function(Canvas canvas, double time);
typedef _Value = double Function(double time);
_Value _numberTrack(SvgTrack track, {double factor = 1}) {
  final values = track.values
      .map((v) => svgNumber(v) * (v.endsWith('%') ? factor / 100 : 1))
      .toList();
  return (time) {
    final s = track.sample(time);
    return ui.lerpDouble(values[s.index], values[s.index + 1], s.t)!;
  };
}

final _functions = RegExp(r'(\w+)\(([^)]*)\)');
_Draw _transform(String text, SvgTrack? track, String? origin) {
  final pivot = svgNumbers(origin);
  final parts = _functions.allMatches(text).toList();
  final source = track?.values.map(svgNumbers).toList();
  int offset = 0;
  final ops = <_Draw>[];
  for (final part in parts) {
    final args = svgNumbers(part[2]);
    final first = offset;
    offset += args.length;
    double arg(int index, double time, [double fallback = 0]) {
      if (index >= args.length) return fallback;
      if (source == null || track == null) return args[index];
      final s = track.sample(time);
      return ui.lerpDouble(
        source[s.index].elementAtOrNull(first + index) ?? args[index],
        source[s.index + 1].elementAtOrNull(first + index) ?? args[index],
        s.t,
      )!;
    }

    switch (part[1]) {
      case 'translate':
        ops.add((c, t) => c.translate(arg(0, t), arg(1, t)));
      case 'translateX':
        ops.add((c, t) => c.translate(arg(0, t), 0));
      case 'translateY':
        ops.add((c, t) => c.translate(0, arg(0, t)));
      case 'scale':
        ops.add((c, t) => c.scale(arg(0, t, 1), arg(1, t, arg(0, t, 1))));
      case 'rotate':
        ops.add((c, t) {
          final x = arg(1, t), y = arg(2, t);
          c.translate(x, y);
          c.rotate(arg(0, t) * math.pi / 180);
          c.translate(-x, -y);
        });
      case 'skewX':
        ops.add((c, t) => c.skew(math.tan(arg(0, t) * math.pi / 180), 0));
      case 'skewY':
        ops.add((c, t) => c.skew(0, math.tan(arg(0, t) * math.pi / 180)));
      case 'matrix':
        if (args.length == 6) {
          final m = Matrix4.identity()
            ..setEntry(0, 0, args[0])
            ..setEntry(1, 0, args[1])
            ..setEntry(0, 1, args[2])
            ..setEntry(1, 1, args[3])
            ..setEntry(0, 3, args[4])
            ..setEntry(1, 3, args[5]);
          ops.add((c, t) => c.transform(m.storage));
        }
    }
  }
  return (c, t) {
    if (pivot.length >= 2) c.translate(pivot[0], pivot[1]);
    for (final op in ops) {
      op(c, t);
    }
    if (pivot.length >= 2) c.translate(-pivot[0], -pivot[1]);
  };
}

/// Compile once: paths, paragraph layout, colors, transforms and timing tables
/// never have to be parsed again by the frame callback.
class _DisplayList {
  _DisplayList(this.scene, this.images) {
    draw = _compile(scene.root).draw;
  }
  final SvgScene scene;
  final Map<SvgLayer, ui.Image> images;
  final _pictures = <ui.Picture>[];
  final _text = <TextPainter>[];
  late final _Draw draw;
  void dispose() {
    for (final p in _pictures) {
      p.dispose();
    }
    for (final p in _text) {
      p.dispose();
    }
  }

  double _length(String? value, double base, [double fallback = 0]) =>
      value?.endsWith('%') == true
      ? svgNumber(value) * base / 100
      : svgNumber(value, fallback);
  ui.Shader? _gradient(SvgGradient gradient, Rect bounds) {
    final a = gradient.style;
    final absolute = a['gradientUnits'] == 'userSpaceOnUse';
    double coord(String key, double origin, double size, double fallback) {
      final value = a[key];
      if (value == null) return origin + size * fallback;
      if (value.endsWith('%')) return origin + size * svgNumber(value) / 100;
      return absolute ? svgNumber(value) : origin + svgNumber(value) * size;
    }

    Offset point(String i) => Offset(
      coord('x$i', bounds.left, bounds.width, i == '1' ? 0 : 1),
      coord('y$i', bounds.top, bounds.height, 0),
    );
    final start = point('1'), end = point('2');
    if (start == end) return null;
    final stops = <double>[], colors = <Color>[];
    for (final stop in gradient.stops) {
      final value = stop['offset'] ?? '0';
      stops.add(
        (svgNumber(value) / (value.endsWith('%') ? 100 : 1)).clamp(
          stops.lastOrNull ?? 0.0,
          1.0,
        ),
      );
      final color = _color(stop['stop-color']) ?? Colors.black;
      colors.add(
        color.withValues(
          alpha: (color.a * svgNumber(stop['stop-opacity'], 1)).clamp(0, 1),
        ),
      );
    }
    return ui.Gradient.linear(start, end, colors, stops);
  }

  ({_Draw draw, bool moving}) _compile(SvgLayer layer) {
    final a = layer.style, tag = layer.tag;
    final tracks = {for (final t in layer.tracks) t.property: t};
    final box = scene.viewBox;
    final x = _length(a['x'], box[2]), y = _length(a['y'], box[3]);
    final w = _length(a['width'], box[2]), h = _length(a['height'], box[3]);
    final opacity = svgNumber(a['opacity'], 1);
    final alpha = tracks['opacity'] == null
        ? null
        : _numberTrack(tracks['opacity']!);
    final transformTrack = tracks['transform'];
    final transform =
        transformTrack?.values.where((s) => s.contains('(')).firstOrNull ??
        a['transform'];
    final apply = transform == null
        ? null
        : _transform(transform, transformTrack, a['transform-origin']);
    final ops = <_Draw>[];
    bool moving = layer.tracks.isNotEmpty;
    if (tag == 'svg' || tag == 'g') {
      if (tag == 'svg' && layer != scene.root) {
        final view = svgNumbers(a['viewBox']);
        ops.add((c, t) {
          c.translate(x, y);
          if (view.length == 4 &&
              view[2] > 0 &&
              view[3] > 0 &&
              w > 0 &&
              h > 0) {
            c.scale(w / view[2], h / view[3]);
            c.translate(-view[0], -view[1]);
          }
        });
      }
      final children = layer.children.map(_compile).toList();
      final hasMotion = children.any((child) => child.moving);
      moving = moving || hasMotion;
      final still = <_Draw>[];
      void flush() {
        if (still.isEmpty) return;
        if (hasMotion && still.length > 2) {
          final rec = ui.PictureRecorder();
          final canvas = Canvas(rec);
          for (final op in still) {
            op(canvas, 0);
          }
          final picture = rec.endRecording();
          _pictures.add(picture);
          ops.add((c, t) => c.drawPicture(picture));
        } else {
          ops.addAll(still);
        }
        still.clear();
      }

      for (final child in children) {
        if (child.moving) {
          flush();
          ops.add(child.draw);
        } else {
          still.add(child.draw);
        }
      }
      flush();
    } else if (tag == 'png') {
      final image = images[layer];
      if (image != null) {
        final from = Rect.fromLTWH(
          0,
          0,
          image.width.toDouble(),
          image.height.toDouble(),
        );
        final to = Rect.fromLTWH(x, y, w, h);
        final paint = Paint()..filterQuality = FilterQuality.medium;
        ops.add((c, t) => c.drawImageRect(image, from, to, paint));
      }
    } else if (tag == 'text' || tag == 'foreignObject') {
      final fontSize =
          (svgNumber(a['font-size'], 16) *
                  ((a['font-size'] ?? '').endsWith('em') ? 16 : 1))
              .clamp(1.0, 1024.0);
      final weight = a['font-weight'] == 'bold'
          ? 700
          : svgNumber(a['font-weight'], 400).round();
      final text = a['content'] ?? '';
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontWeight: FontWeight.values[(weight ~/ 100 - 1).clamp(0, 8)],
            fontSize: fontSize,
            color: (_color(a['fill']) ?? Colors.black).withValues(
              alpha: svgNumber(a['fill-opacity'], 1).clamp(0, 1),
            ),
            fontFamily: a['font-family']?.contains('mono') == true
                ? 'monospace'
                : null,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 16,
      )..layout();
      _text.add(painter);
      final left = switch (a['text-anchor']) {
        'middle' => -painter.width / 2,
        'end' => -painter.width,
        _ => 0.0,
      };
      final top = switch (a['dominant-baseline']) {
        'middle' || 'central' => -painter.height / 2,
        'hanging' => 0.0,
        _ => -painter.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      };
      final reveal = tracks['d'];
      final widths = reveal?.values
          .map((v) => svgNumbers(v).lastOrNull ?? 0.0)
          .toList();
      final resize = tracks['font-size'] == null
          ? null
          : _numberTrack(tracks['font-size']!);
      final limit = svgNumber(a['textLength']);
      ops.add((c, t) {
        if (reveal != null && widths != null) {
          final s = reveal.sample(t);
          final length = ui.lerpDouble(
            widths[s.index],
            widths[s.index + 1],
            s.t,
          )!;
          if (length <= 0) return;
          c.clipRect(Rect.fromLTWH(0, 0, length, box[3]));
        }
        c.translate(x, y);
        if (resize != null) c.scale(resize(t) / fontSize);
        if (limit > 0 && painter.width > 0) c.scale(limit / painter.width, 1);
        painter.paint(c, Offset(left, top));
      });
    } else {
      final shape = Path();
      final rx = svgNumber(a['rx']), ry = svgNumber(a['ry'], rx);
      final width = tracks['width'] == null
          ? null
          : _numberTrack(tracks['width']!, factor: w);
      final height = tracks['height'] == null
          ? null
          : _numberTrack(tracks['height']!, factor: h);
      final cx = svgNumber(a['cx']), cy = svgNumber(a['cy']);
      bool dot = false;
      switch (tag) {
        case 'rect':
          shape.addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, y, w, h),
              Radius.elliptical(rx, ry),
            ),
          );
        case 'circle':
        case 'ellipse':
          shape.addOval(
            Rect.fromCenter(
              center: Offset(cx, cy),
              width: 2 * svgNumber(a['r'], rx),
              height: 2 * svgNumber(a['r'], ry),
            ),
          );
        case 'line':
          final x1 = svgNumber(a['x1']),
              x2 = svgNumber(a['x2']),
              y1 = svgNumber(a['y1']),
              y2 = svgNumber(a['y2']);
          dot =
              (x1 - x2).abs() < .1 &&
              (y1 - y2).abs() < .1 &&
              a['stroke-linecap'] == 'round';
          if (dot) {
            shape.addOval(
              Rect.fromCircle(
                center: Offset(x1, y1),
                radius: svgNumber(a['stroke-width'], 1) / 2,
              ),
            );
          } else {
            shape.moveTo(x1, y1);
            shape.lineTo(x2, y2);
          }
        case 'polygon':
        case 'polyline':
          final points = svgNumbers(a['points']);
          if (points.length >= 4) {
            shape.addPolygon([
              for (var i = 0; i + 1 < points.length; i += 2)
                Offset(points[i], points[i + 1]),
            ], tag == 'polygon');
          }
        case 'path':
          try {
            shape.addPath(parseVectorPath(a['d']), Offset.zero);
          } on FormatException {
            return (draw: (c, t) {}, moving: false);
          }
      }
      if (a['fill-rule'] == 'evenodd') shape.fillType = PathFillType.evenOdd;
      final dash = tracks['stroke-dashoffset'];
      final metric = dash == null ? null : shape.computeMetrics().firstOrNull;
      final reveal = dash == null ? null : _numberTrack(dash);
      final dashLength = svgNumber(a['stroke-dasharray'], metric?.length ?? 0);
      for (final key in tag == 'line' ? ['stroke'] : ['fill', 'stroke']) {
        final value = a[key] ?? (key == 'fill' ? 'black' : null);
        final color = _color(value == 'currentColor' ? a['color'] : value);
        if (color == null) continue;
        final stroke = key == 'stroke' && !dot;
        final paint = Paint()
          ..color = color.withValues(
            alpha: (color.a * svgNumber(a['$key-opacity'], 1)).clamp(0, 1),
          )
          ..style = stroke ? PaintingStyle.stroke : PaintingStyle.fill
          ..strokeWidth = svgNumber(a['stroke-width'], 1)
          ..strokeCap = (a['stroke-linecap'] == 'round'
              ? StrokeCap.round
              : StrokeCap.butt);
        if (value != null && value.startsWith('url(')) {
          final gradient = scene.gradients[value];
          if (gradient == null) continue;
          paint.shader = _gradient(gradient, shape.getBounds());
          if (paint.shader == null) continue;
        }
        if (stroke && paint.strokeWidth <= 0) continue;
        final track = tracks[key];
        final colors = track?.values.map(_color).toList();
        ops.add((c, t) {
          if (track != null && colors != null) {
            final s = track.sample(t);
            paint.color =
                Color.lerp(colors[s.index], colors[s.index + 1], s.t) ?? color;
          }
          if (tag == 'rect' && (height != null || width != null)) {
            c.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(x, y, width?.call(t) ?? w, height?.call(t) ?? h),
                Radius.elliptical(rx, ry),
              ),
              paint,
            );
          } else if (stroke &&
              metric != null &&
              reveal != null &&
              dashLength > 0) {
            final length =
                metric.length * (1 - reveal(t) / dashLength).clamp(0, 1);
            if (length > 0) c.drawPath(metric.extractPath(0, length), paint);
          } else {
            c.drawPath(shape, paint);
          }
        });
      }
    }
    final save =
        apply != null ||
        tag == 'svg' ||
        tag == 'text' ||
        tag == 'foreignObject';
    void paint(Canvas c, double t) {
      final opacityNow = (alpha?.call(t) ?? opacity).clamp(0.0, 1.0);
      if (opacityNow == 0) return;
      if (save) c.save();
      apply?.call(c, t);
      if (opacityNow < 1) {
        c.saveLayer(
          null,
          Paint()..color = Colors.white.withValues(alpha: opacityNow),
        );
      }
      for (final op in ops) {
        op(c, t);
      }
      if (opacityNow < 1) c.restore();
      if (save) c.restore();
    }

    return (draw: paint, moving: moving);
  }
}

class NativeSvg extends StatefulWidget {
  const NativeSvg({super.key, required this.scene, this.width, this.height});
  final SvgScene scene;
  final double? width, height;
  @override
  State<NativeSvg> createState() => _NativeSvgState();
}

class _NativeSvgState extends State<NativeSvg>
    with SingleTickerProviderStateMixin {
  late _DisplayList display;
  late final controller = AnimationController(vsync: this);
  ScrollPosition? scroll;
  bool pending = false, reduceMotion = false;
  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Map<SvgLayer, ui.Image> images = {};
  void _clear() {
    display.dispose();
    for (final image in images.values) {
      image.dispose();
    }
    images = {};
  }

  Future<void> _logos(List<SvgLayer> layers) async {
    final current = display;
    final decoded = <SvgLayer, ui.Image>{};
    for (final layer in layers) {
      if (!mounted || current != display) break;
      try {
        final bytes = base64Decode(layer.style['bytes']!);
        final data = bytes.buffer.asByteData();
        if (bytes.length < 24 ||
            data.getUint32(0) != 0x89504e47 ||
            data.getUint32(16) > 512 ||
            data.getUint32(20) > 512) {
          continue;
        }
        final codec = await ui.instantiateImageCodec(bytes);
        try {
          decoded[layer] = (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } on Exception {
        /* Do not discard a whole badge because one logo is bad. */
      }
    }
    if (!mounted || current != display) {
      for (final image in decoded.values) {
        image.dispose();
      }
      return;
    }
    if (decoded.isNotEmpty) {
      setState(() {
        display.dispose();
        images = decoded;
        display = _DisplayList(widget.scene, images);
      });
    }
  }

  void _prepare() {
    display = _DisplayList(widget.scene, images);
    final logos = <SvgLayer>[];
    void visit(SvgLayer node) {
      if (node.tag == 'png') logos.add(node);
      node.children.forEach(visit);
    }

    visit(widget.scene.root);
    if (logos.isNotEmpty) _logos(logos);
    controller.duration = Duration(
      milliseconds: math.max(1, widget.scene.duration.round()),
    );
    controller.reset();
    _checkVisibility();
  }

  @override
  void didUpdateWidget(NativeSvg old) {
    super.didUpdateWidget(old);
    if (old.scene != widget.scene) {
      _clear();
      _prepare();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduceMotion = MediaQuery.disableAnimationsOf(context);
    final next = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (next != scroll) {
      scroll?.removeListener(_checkVisibility);
      scroll = next;
      scroll?.addListener(_checkVisibility);
    }
    _checkVisibility();
  }

  void _checkVisibility() {
    if (pending || widget.scene.duration <= 0) return;
    pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      pending = false;
      if (!mounted) return;
      if (reduceMotion) {
        controller.value = widget.scene.repeat ? 0.5 : 1;
        return;
      }
      final box = context.findRenderObject() as RenderBox?;
      final visible =
          box != null &&
          box.hasSize &&
          (box.localToGlobal(Offset.zero) & box.size).overlaps(
            Offset.zero & MediaQuery.sizeOf(context),
          );
      if (!visible) {
        controller.stop();
        return;
      }
      if (!controller.isAnimating) {
        if (widget.scene.repeat) {
          controller.repeat();
        } else if (!controller.isCompleted) {
          controller.forward();
        }
      }
    });
  }

  @override
  void dispose() {
    scroll?.removeListener(_checkVisibility);
    controller.dispose();
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.scene;
    final w =
        widget.width ??
        (widget.height == null ? s.width : widget.height! * s.width / s.height);
    final h = widget.height ?? w * s.height / s.width;
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        width: w,
        height: h,
        child: CustomPaint(painter: _ScenePainter(display, controller)),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.display, this.clock) : super(repaint: clock);
  final _DisplayList display;
  final Animation<double> clock;
  @override
  void paint(Canvas canvas, Size size) {
    final box = display.scene.viewBox;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final scale = math.min(size.width / box[2], size.height / box[3]);
    canvas.translate(
      (size.width - box[2] * scale) / 2,
      (size.height - box[3] * scale) / 2,
    );
    canvas.scale(scale);
    canvas.translate(-box[0], -box[1]);
    display.draw(canvas, clock.value * display.scene.duration);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.display != display;
}
