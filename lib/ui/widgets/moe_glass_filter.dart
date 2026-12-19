import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';

/// Share the program only. Different surfaces may be drawn in the same frame
/// with different radii, so each one owns its own set of uniforms.
class MoeGlassFilter extends StatefulWidget {
  const MoeGlassFilter({
    super.key,
    required this.radius,
    required this.hdr,
    this.pressure = 0,
    this.contact,
    required this.child,
  });
  final double radius;
  final bool hdr;
  final double pressure;
  final Offset? contact;
  final Widget child;

  static Future<ui.FragmentProgram?>? _program;
  static Future<ui.FragmentProgram?> _load() async {
    if (!ui.ImageFilter.isShaderFilterSupported) return null;
    try {
      return await ui.FragmentProgram.fromAsset('shaders/moe_glass.frag');
    } catch (error) {
      debugPrint('Moe glass unavailable: ${error.runtimeType}');
      return null;
    }
  }

  @override
  State<MoeGlassFilter> createState() => _MoeGlassFilterState();
}

class _MoeGlassFilterState extends State<MoeGlassFilter> {
  ui.FragmentShader? _shader;
  ui.ImageFilter? _filter;
  double? _density;

  @override
  void initState() {
    super.initState();
    (MoeGlassFilter._program ??= MoeGlassFilter._load()).then((program) {
      if (!mounted || program == null) return;
      setState(() {
        _shader = program.fragmentShader();
        _filter = null;
      });
    });
  }

  @override
  void didUpdateWidget(MoeGlassFilter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.radius != oldWidget.radius ||
        widget.hdr != oldWidget.hdr ||
        widget.pressure != oldWidget.pressure ||
        widget.contact != oldWidget.contact) {
      _filter = null;
    }
  }

  ui.ImageFilter _makeFilter(double density) {
    final shader = _shader;
    if (shader == null) return ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20);
    shader
      ..setFloat(2, widget.radius * density)
      ..setFloat(3, density)
      ..setFloat(4, widget.hdr ? .78 : .43)
      ..setFloat(5, (widget.contact?.dx ?? 0) * density)
      ..setFloat(6, (widget.contact?.dy ?? 0) * density)
      ..setFloat(
        7,
        widget.contact == null ? 0 : widget.pressure.clamp(0.0, 1.0),
      );
    final sigma = 5 * density;
    return ui.ImageFilter.compose(
      inner: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      outer: ui.ImageFilter.shader(shader),
    );
  }

  @override
  Widget build(BuildContext context) {
    final density = MediaQuery.devicePixelRatioOf(context);
    if (density != _density) {
      _density = density;
      _filter = null;
    }
    return BackdropFilter(
      filter: _filter ??= _makeFilter(density),
      child: widget.child,
    );
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }
}
