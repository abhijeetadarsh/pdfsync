import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfsync/annotations.dart';
import 'package:pdfsync/ink_stroke.dart';
import 'package:pdfsync/sync/local_store.dart';
import 'package:pdfsync/sync/record.dart';
import 'package:pdfsync/ui/annotation_layer.dart';
import 'package:pdfsync/ui/input_policy.dart';
import 'package:sembast/sembast_memory.dart';

Map<String, dynamic> ink(int color, {bool smooth = true}) => {
      'page': 1,
      'type': 'ink',
      'color': color,
      'width': .1,
      'points': [.1, .5, .9, .5],
      if (smooth) 'smoothing': smoothInkVersion,
      'pageAspect': 1.0,
    };

void main() {
  late LocalStore store;
  var databaseNumber = 0;
  late String databaseName;
  setUp(() async {
    databaseName = 'annotation-order-${databaseNumber++}';
    store = await LocalStore.fromDatabase(
        await databaseFactoryMemory.openDatabase(databaseName));
  });
  tearDown(() => store.close());
  Future<List<String>> order() async =>
      (await store.watchAnnotations('doc').first).map((r) => r.id).toList();

  test('creation order survives edits, undo/redo, reopen and reversed sync',
      () async {
    final first =
        await store.put('annotation', 'z-first', ink(0xFFFF0000), docId: 'doc');
    await store.put('annotation', 'a-second', ink(0xFF0000FF), docId: 'doc');
    expect(await order(), ['z-first', 'a-second']);
    expect(first.data['createdHlc'], first.hlc);
    await store.put('annotation', first.id, ink(0xFF00FF00), docId: 'doc');
    expect(await order(), ['z-first', 'a-second']);
    await store.delete('annotation', first.id, docId: 'doc');
    // Redo creation uses the original payload without a creation stamp.
    await store.put('annotation', first.id, ink(0xFFFF0000), docId: 'doc');
    expect(await order(), ['z-first', 'a-second']);
    final records = await store.watchAnnotations('doc').first;
    await store.close();
    store = await LocalStore.fromDatabase(
        await databaseFactoryMemory.openDatabase(databaseName));
    expect(await order(), ['z-first', 'a-second']);
    final replica = await LocalStore.fromDatabase(
        await databaseFactoryMemory.openDatabase('annotation-replica'));
    addTearDown(replica.close);
    await replica.applyRemote(
        records.reversed.map((r) => SyncRecord.fromWire(r.toWire())).toList(),
        1);
    expect((await replica.watchAnnotations('doc').first).map((r) => r.id),
        ['z-first', 'a-second']);
  });

  test('legacy HLC fallback and deterministic ties survive editing', () async {
    SyncRecord legacy(String id, String stamp) => SyncRecord(
        kind: 'annotation',
        id: id,
        docId: 'doc',
        hlc: stamp,
        data: ink(0xFFFF0000, smooth: false));
    await store.applyRemote([
      legacy('b', '1731650000001-0000-node'),
      legacy('a', '1731650000001-0000-node'),
      legacy('z', '1731650000000-0000-node'),
    ], 1);
    expect(await order(), ['z', 'a', 'b']);
    await store.put('annotation', 'z', ink(0xFF00FF00), docId: 'doc');
    expect(await order(), ['z', 'a', 'b']);
  });

  for (final smooth in [false, true]) {
    testWidgets('overlap paints and selects newest on top (smooth: $smooth)',
        (tester) async {
      final records = (await tester.runAsync(() async {
        await store.put(
            'annotation', 'z-first', ink(0xFFFF0000, smooth: smooth),
            docId: 'doc');
        await store.put(
            'annotation',
            'a-second',
            {
              ...ink(0xFF0000FF, smooth: smooth),
              'points': [.5, .1, .5, .9],
            },
            docId: 'doc');
        return store.watchAnnotations('doc').first;
      }))!;
      final annotations = ValueNotifier<Map<int, List<Ann>>>(
          {1: records.map(Ann.new).toList()});
      final policy = InputPolicy();
      addTearDown(annotations.dispose);
      addTearDown(policy.dispose);
      Ann? selected;
      Ann? erased;
      const capture = Key('capture');
      await tester.pumpWidget(MaterialApp(
          home: Center(
              child: SizedBox(
        width: 200,
        height: 200,
        child: RepaintBoundary(
            key: capture,
            child: AnnotationLayer(
              pageNumber: 1,
              annotations: annotations,
              tool: Tool.eraser,
              color: const Color(0xFF000000),
              policy: policy,
              onCreate: (_) {},
              onDelete: (a) => erased = a,
              onNoteTap: (_) {},
              onNewNote: (_) {},
              onContextMenu: (a, _) => selected = a,
            )),
      ))));
      final boundary =
          tester.renderObject<RenderRepaintBoundary>(find.byKey(capture));
      final bytes = (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes =
            await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return bytes;
      }))!;
      final centerPixel = (100 * 200 + 100) * 4;
      expect(bytes.buffer.asUint8List().sublist(centerPixel, centerPixel + 4),
          [0, 0, 255, 255]);
      final center = tester.getCenter(find.byKey(capture));
      final click = await tester.startGesture(center,
          kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
      await click.up();
      expect(selected?.id, 'a-second');
      await tester.tapAt(center);
      expect(erased?.id, 'a-second');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
