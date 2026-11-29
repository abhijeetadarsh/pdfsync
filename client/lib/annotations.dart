import 'dart:math';
import 'dart:ui';

import 'ink_stroke.dart';
import 'sync/record.dart';

/// Annotation geometry is stored in *normalized page coordinates*
/// (0..1, origin top-left), so it lands in the same spot on a phone, a 4K
/// monitor, or a zoomed-in tablet, independent of render resolution.
///
/// data schemas:
///   highlight: {page, type:'highlight', color, rects:[[x,y,w,h], ...]}
///   ink:       {page, type:'ink', color, width, points:[x0,y0,x1,y1,...],
///               smoothing?:'freehand-v1', pageAspect?:height/width}
///   note:      {page, type:'note', color, pos:[x,y], text}
/// All types may include createdHlc: a stable creation timestamp used to paint
/// older annotations first and hit-test newer annotations first. Legacy records
/// fall back to their record HLC, with the annotation ID breaking ties.
enum Tool { pan, highlight, ink, note, eraser }

class Ann {
  Ann(this.rec);
  final SyncRecord rec;
  Map<String, dynamic> get d => rec.data;
  String get id => rec.id;
  int get page => d['page'] as int;
  String get type => d['type'] as String;
  Color get color => Color(d['color'] as int);

  // Parsed once per Ann (a new Ann is made whenever the store changes):
  // painting and eraser hit tests read these on every frame / pointer move.
  late final List<Rect> rects = ((d['rects'] as List?) ?? const [])
      .map((r) => (r as List).map((v) => (v as num).toDouble()).toList())
      .map((r) => Rect.fromLTWH(r[0], r[1], r[2], r[3]))
      .toList();

  late final List<Offset> points = () {
    final p = ((d['points'] as List?) ?? const [])
        .map((v) => (v as num).toDouble())
        .toList();
    return [for (var i = 0; i + 1 < p.length; i += 2) Offset(p[i], p[i + 1])];
  }();

  double get width => (d['width'] as num?)?.toDouble() ?? 0.003;
  late final Offset pos = () {
    final p = (d['pos'] as List).map((v) => (v as num).toDouble()).toList();
    return Offset(p[0], p[1]);
  }();

  bool get isSmoothInk => d['smoothing'] == smoothInkVersion;
  double get pageAspect {
    final value = (d['pageAspect'] as num?)?.toDouble() ?? 1;
    return value.isFinite && value > 0 ? value : 1;
  }

  late final InkGeometry inkGeometry =
      InkGeometry(points, width: width, pageAspect: pageAspect);

  String get text => (d['text'] as String?) ?? '';

  /// Hit test (used by the eraser and note taps). [p] is normalized; the test
  /// itself runs in page pixels ([pageSize]) so the tolerance is the same in
  /// both directions – normalized units would make it huge vertically on tall
  /// pages (a 0.015 tolerance on a 15000 px high page is 225 px).
  bool hit(Offset p, Size pageSize, {double tolPx = 12}) {
    Offset px(Offset o) =>
        Offset(o.dx * pageSize.width, o.dy * pageSize.height);
    final pp = px(p);
    switch (type) {
      case 'highlight':
        return rects.any((r) =>
            Rect.fromPoints(px(r.topLeft), px(r.bottomRight))
                .inflate(tolPx)
                .contains(pp));
      case 'ink':
        if (isSmoothInk) return inkGeometry.hit(p, pageSize, tolPx);
        final pts = points.map(px).toList();
        final reach = tolPx + width * pageSize.width / 2;
        for (var i = 0; i + 1 < pts.length; i++) {
          if (_distToSegment(pp, pts[i], pts[i + 1]) < reach) return true;
        }
        return pts.length == 1 && (pts.first - pp).distance < reach;
      case 'note':
        return (px(pos) - pp).distance < tolPx * 2;
    }
    return false;
  }
}

double _distToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

/// 4 decimals ≈ 0.06 px on an A4 page at 150 dpi – plenty, and keeps JSON small.
double q(double v) => (v * 10000).roundToDouble() / 10000;

List<double> flatten(List<Offset> pts) => [
      for (final p in pts) ...[q(p.dx), q(p.dy)]
    ];

String newId() {
  final r = Random.secure();
  return List.generate(
      16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}
