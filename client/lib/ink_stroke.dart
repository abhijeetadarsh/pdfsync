import 'dart:typed_data';
import 'dart:ui';

import 'package:perfect_freehand/perfect_freehand.dart';

/// Versioned so existing polylines retain their original appearance.
const smoothInkVersion = 'freehand-v1';

/// A filled, constant-width outline using Excalidraw's perfect-freehand
/// smoothing/streamline settings. All calculations use isotropic page units,
/// independent of zoom, viewport size, device and pointer pressure.
class InkGeometry {
  InkGeometry(List<Offset> points,
      {required double width, required double pageAspect}) {
    if (points.isEmpty) return;
    if (points.every((p) => p == points.first)) {
      path.addOval(Rect.fromCenter(
          center: points.first, width: width, height: width / pageAspect));
      return;
    }
    final outline = getStroke(
      [
        for (final p in points)
          PointVector(p.dx * 1000, p.dy * 1000 * pageAspect)
      ],
      options: StrokeOptions(
        size: width * 1000,
        thinning: 0,
        simulatePressure: false,
        smoothing: .5,
        streamline: .5,
        isComplete: true,
      ),
    );
    if (outline.isEmpty) return;
    // Quadratic midpoint curves round the outline, including its caps.
    path.moveTo(outline.first.dx, outline.first.dy);
    for (var i = 0; i < outline.length; i++) {
      final a = outline[i], b = outline[(i + 1) % outline.length];
      path.quadraticBezierTo(a.dx, a.dy, (a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    }
    path.close();
    path = scalePath(path, 1 / 1000, 1 / (1000 * pageAspect));
  }

  Path path = Path(); // normalized page coordinates, including stroke width

  void paint(Canvas canvas, Size size, Color color) {
    canvas.save();
    canvas.scale(size.width, size.height);
    canvas.drawPath(path, Paint()..color = color);
    canvas.restore();
  }

  /// Test the actual curved outline, with tolerance measured in screen pixels.
  /// Cached metric samples avoid regenerating the stroke during erasing.
  List<List<Offset>>? _contours;
  bool hit(Offset p, Size size, double tolerance) {
    final pixel = Offset(p.dx * size.width, p.dy * size.height);
    final bounds = path.getBounds();
    final screenBounds = Rect.fromLTRB(
        bounds.left * size.width,
        bounds.top * size.height,
        bounds.right * size.width,
        bounds.bottom * size.height);
    if (!screenBounds.inflate(tolerance).contains(pixel)) return false;
    if (path.contains(p)) return true;
    _contours ??= [
      for (final metric in scalePath(path, 1000, 1000).computeMetrics())
        [
          for (var d = 0.0; d < metric.length; d += 1)
            metric.getTangentForOffset(d)!.position / 1000,
          metric.getTangentForOffset(metric.length)!.position / 1000,
        ],
    ];
    for (final contour in _contours!) {
      for (var i = 1; i < contour.length; i++) {
        final a = Offset(
            contour[i - 1].dx * size.width, contour[i - 1].dy * size.height);
        final b =
            Offset(contour[i].dx * size.width, contour[i].dy * size.height);
        final ab = b - a;
        final length2 = ab.distanceSquared;
        final t = length2 == 0
            ? 0.0
            : (((pixel - a).dx * ab.dx + (pixel - a).dy * ab.dy) / length2)
                .clamp(0.0, 1.0);
        if ((pixel - (a + ab * t)).distance <= tolerance) return true;
      }
    }
    return false;
  }
}

Path scalePath(Path path, double x, double y) =>
    path.transform(Float64List.fromList([
      x,
      0,
      0,
      0,
      0,
      y,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      1,
    ]));
