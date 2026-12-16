import 'dart:ui';
import 'package:path_parsing/path_parsing.dart';

Path parseVectorPath(String? data) {
  final proxy = _PathBuilder();
  writeSvgPathDataToPath(data, proxy);
  return proxy.path;
}

class _PathBuilder implements PathProxy {
  final path = Path();
  @override
  void moveTo(double x, double y) => path.moveTo(x, y);
  @override
  void lineTo(double x, double y) => path.lineTo(x, y);
  @override
  void cubicTo(double a, double b, double c, double d, double x, double y) =>
      path.cubicTo(a, b, c, d, x, y);
  @override
  void close() => path.close();
}
