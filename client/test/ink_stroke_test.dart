import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfsync/annotations.dart';
import 'package:pdfsync/ink_stroke.dart';
import 'package:pdfsync/sync/record.dart';

void main() {
  test('single points and repeated points produce a round, erasable dot', () {
    for (final points in [
      [const Offset(.4, .3)],
      List.filled(4, const Offset(.4, .3)),
    ]) {
      final geometry = InkGeometry(points, width: .006, pageAspect: 1.5);
      expect(geometry.path.contains(const Offset(.4, .3)), isTrue);
      expect(
          geometry.hit(const Offset(.4, .3), const Size(400, 600), 12), isTrue);
      expect(geometry.hit(const Offset(.8, .8), const Size(400, 600), 12),
          isFalse);
    }
  });

  test('constant thickness and round caps scale with page width, not pressure',
      () {
    final points = [for (var i = 0; i < 50; i++) Offset(.1 + i * .01, .4)];
    for (final width in [.0015, .003, .006, .009]) {
      final geometry = InkGeometry(points, width: width, pageAspect: 2);
      final bounds = scalePath(geometry.path, 1000, 2000).getBounds();
      expect(bounds.height, closeTo(width * 1000, .1));
      expect(bounds.left, lessThan(100));
      expect(bounds.right, greaterThan(590));
    }
  });

  test('eraser hits the curved outline and uses screen-pixel tolerance at zoom',
      () {
    final points = [
      for (var i = 0; i < 100; i++)
        Offset(.1 + i * .007, .4 + sin(i / 10) * .1),
    ];
    final geometry = InkGeometry(points, width: .006, pageAspect: 1.5);
    final boundary = geometry.path.computeMetrics().first;
    final onCurve = boundary.getTangentForOffset(boundary.length / 3)!.position;
    for (final size in [const Size(400, 600), const Size(4000, 6000)]) {
      expect(geometry.hit(onCurve, size, 12), isTrue);
      expect(geometry.hit(const Offset(.95, .95), size, 12), isFalse);
    }
    final straight = InkGeometry([const Offset(.1, .4), const Offset(.9, .4)],
        width: .003, pageAspect: 1.5);
    expect(
        straight.hit(const Offset(.5, .41), const Size(400, 600), 12), isTrue);
    expect(straight.hit(const Offset(.5, .41), const Size(4000, 6000), 12),
        isFalse);
  });

  test('legacy ink retains its width, coordinates and original hit testing',
      () {
    final legacy =
        Ann(SyncRecord(kind: 'annotation', id: 'old', hlc: '', data: {
      'type': 'ink',
      'page': 1,
      'color': 0xFF000000,
      'points': [.1, .2, .4, .6],
    }));
    expect(legacy.isSmoothInk, isFalse);
    expect(legacy.width, .003);
    expect(legacy.points, [const Offset(.1, .2), const Offset(.4, .6)]);
    expect(legacy.hit(const Offset(.1, .2), const Size(400, 600)), isTrue);
  });

  test('smoothed geometry and width survive wire serialization', () {
    final record = SyncRecord(kind: 'annotation', id: 'new', hlc: '', data: {
      'type': 'ink',
      'page': 1,
      'color': 0xFFE03131,
      'smoothing': smoothInkVersion,
      'width': .009,
      'pageAspect': 1.5,
      'points': [.1, .2, .2, .3, .4, .6],
    });
    final original = Ann(record);
    final copy = Ann(SyncRecord.fromWire(record.toWire()));
    expect(copy.width, original.width);
    expect(copy.pageAspect, original.pageAspect);
    expect(copy.inkGeometry.path.getBounds(),
        original.inkGeometry.path.getBounds());
    expect(copy.color, original.color);
    expect(copy.isSmoothInk, isTrue);
  });
}
