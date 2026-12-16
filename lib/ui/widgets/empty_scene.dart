import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'vector_path.dart';
part 'empty_paths.dart';

enum EmptyScene { inbox, done, search, offline }

class _Face {
  _Face(
    String d,
    this.fill,
    this.stroke, {
    this.dashed = false,
    bool ring = false,
    String? clipData,
  }) : path = parseVectorPath(d),
       clip = clipData == null ? null : parseVectorPath(clipData) {
    if (ring) path.fillType = PathFillType.evenOdd;
  }
  final String fill, stroke;
  final Path path;
  final Path? clip;
  final bool dashed;
  late final metric = path.computeMetrics().first;
  late final outline = _dash();
  Path _dash() {
    final out = Path();
    for (double a = 0; a < metric.length; a += 4.5) {
      out.addPath(metric.extractPath(a, a + 2), Offset.zero);
    }
    return out;
  }
}

class SceneMessage extends StatefulWidget {
  const SceneMessage(this.scene, this.title, {super.key});
  final EmptyScene scene;
  final String title;
  @override
  State<SceneMessage> createState() => _SceneMessageState();
}

class _SceneMessageState extends State<SceneMessage>
    with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1460),
  )..forward();
  @override
  void didUpdateWidget(SceneMessage old) {
    super.didUpdateWidget(old);
    if (old.scene != widget.scene) clock.forward(from: 0);
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: const Alignment(0, -.1),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            size: const Size(168, 140),
            painter: _ScenePainter(widget.scene, Theme.of(context), clock),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          widget.title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14),
        ),
      ],
    ),
  );
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.scene, this.theme, this.clock) : super(repaint: clock);
  final EmptyScene scene;
  final ThemeData theme;
  final Animation<double> clock;
  @override
  void paint(Canvas canvas, Size size) {
    final bg = theme.scaffoldBackgroundColor,
        fg = theme.colorScheme.onSurface,
        accent = theme.colorScheme.primary;
    Color mix(Color color, double amount) => Color.lerp(bg, color, amount)!;
    canvas.save();
    canvas.scale(size.width / 156, size.height / 130);
    canvas.translate(78, 36);
    void draw(List<_Face> faces, double time) {
      for (final (index, face) in faces.indexed) {
        final elapsed = time - math.min(index * 34, 560);
        if (elapsed <= 0) break;
        final t = const Cubic(
          .65,
          0,
          .35,
          1,
        ).transform((elapsed / 640).clamp(0, 1));
        final line = switch (face.stroke) {
          'accent' => accent,
          'faint' => mix(fg, .2),
          _ => mix(fg, .46),
        };
        if (face.clip != null) {
          canvas.save();
          canvas.clipPath(face.clip!);
        }
        if (face.fill != 'none' && t > .62) {
          final fill = switch (face.fill) {
            'glass' => mix(accent, .07),
            'accent' => mix(accent, .16),
            'accent-side' => mix(accent, .32),
            'hole' => mix(fg, .16),
            'right' => mix(fg, .12),
            'left' => mix(fg, .07),
            _ => mix(fg, .03),
          };
          canvas.drawPath(
            face.path,
            Paint()
              ..color = fill.withValues(alpha: ((t - .62) / .38).clamp(0, 1)),
          );
        }
        final stroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = (face.stroke == 'accent' && face.fill == 'none'
              ? 1.5
              : 1)
          ..color = face.dashed
              ? line.withValues(alpha: (elapsed / 420).clamp(0, 1))
              : line;
        canvas.drawPath(
          face.dashed
              ? face.outline
              : t >= .62
              ? face.path
              : face.metric.extractPath(0, face.metric.length * t / .62),
          stroke,
        );
        if (face.clip != null) canvas.restore();
      }
    }

    draw(_tile, clock.value * 1460);
    draw(switch (scene) {
      EmptyScene.search => _search,
      EmptyScene.inbox => _inbox,
      EmptyScene.done => _done,
      EmptyScene.offline => _offline,
    }, clock.value * 1460 - 260);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.theme != theme || old.scene != scene;
}
