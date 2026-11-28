import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:pdfsync/annotations.dart';
import 'package:pdfsync/ink_stroke.dart';
import 'package:pdfsync/sync/api_client.dart';
import 'package:pdfsync/sync/local_store.dart';
import 'package:pdfsync/sync/sync_engine.dart';
import 'package:pdfsync/sync/thumbnails.dart';
import 'package:pdfsync/ui/annotation_layer.dart';
import 'package:pdfsync/ui/app_theme.dart';
import 'package:pdfsync/ui/reader_page.dart';
import 'package:sembast/sembast_memory.dart' show databaseFactoryMemory;

import 'sync_integration_test.dart' show MemBlobCache;

void main() {
  for (final scenario in [
    (PointerDeviceKind.touch, const Size(390, 844)),
    (PointerDeviceKind.mouse, const Size(1280, 800)),
    (PointerDeviceKind.stylus, const Size(800, 1280)),
  ]) {
    final (kind, size) = scenario;
    testWidgets('smooth ink, saved appearance and style preferences: $kind',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late LocalStore store;
      late SyncEngine engine;
      await tester.runAsync(() async {
        await pdfrxInitialize();
        store = await LocalStore.fromDatabase(
            await databaseFactoryMemory.openDatabase('ink-${kind.name}'));
        final blobs = MemBlobCache();
        await blobs.put('pdf-${kind.name}', _pdf());
        final api = ApiClient('http://localhost:1');
        engine = SyncEngine(store, api,
            blobs: blobs,
            thumbnails: ThumbnailService(store, api, blobs,
                cache: MemBlobCache(), render: (_) async => null));
        await store.put('document', 'doc', {
          'title': 'Ink regression',
          'sha256': 'pdf-${kind.name}',
          'pageCount': 1
        });
        await store.setMeta('annotationInkWidth', .006);
        await store.setMeta('annotationCustomColor', 0xFF8A2BE2);
        await store.setMeta('annotationColor', 0xFF8A2BE2);
      });
      addTearDown(() async {
        engine.dispose();
        await tester.runAsync(store.close);
      });
      final doc = await tester.runAsync(() => store.get('document', 'doc'));
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.build(Brightness.dark),
          home: RepaintBoundary(
              key: const Key('reader-capture'),
              child: ReaderPage(engine: engine, doc: doc!))));
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byType(AnnotationLayer).evaluate().isNotEmpty) break;
      }
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byTooltip('Pen'));
      await tester.pumpAndSettle();
      final layer =
          tester.widget<AnnotationLayer>(find.byType(AnnotationLayer));
      expect(layer.color, const Color(0xFF8A2BE2));
      expect(layer.inkWidth, .006);
      expect(find.byTooltip('Pen thickness'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'toolbar fits $size');
      final origin =
          tester.getRect(find.byType(PdfViewer)).center - const Offset(50, 10);
      final gesture = await tester.startGesture(origin, kind: kind);
      for (var i = 1; i <= 30; i++) {
        await gesture
            .moveTo(origin + Offset(i * 3, i < 15 ? i * 2 : (30 - i) * 2));
      }
      await tester.pump();
      // Capture only the page's live paint layer: toolbar/scroll indicators
      // are unrelated and can animate while a stroke is saved.
      final paints = find.descendant(
          of: find.byType(AnnotationLayer), matching: find.byType(CustomPaint));
      Future<Uint8List> pixels(Finder paint) async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(find
            .ancestor(of: paint, matching: find.byType(RepaintBoundary))
            .first);
        return (await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData();
          image.dispose();
          return bytes!.buffer.asUint8List();
        }))!;
      }

      final livePixels = await pixels(paints.last);
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final records = await store.watchAnnotations('doc').first;
        final ann = Ann(records.single);
        expect(ann.isSmoothInk, isTrue);
        expect(ann.width, .006);
        expect(ann.color.toARGB32(), 0xFF8A2BE2);
        expect(ann.d.containsKey('pressures'), isFalse);
        expect(ann.d['smoothing'], smoothInkVersion);
        expect(ann.points.length, greaterThan(20));
      });
      await tester.pumpAndSettle();
      final savedPaints = find.descendant(
          of: find.byType(AnnotationLayer), matching: find.byType(CustomPaint));
      expect(await pixels(savedPaints.first), livePixels,
          reason: 'Saving must not change the curve or width');

      // Erase the painted stroke with the same pointer policy as production.
      await tester.tap(find.byTooltip('Eraser'));
      await tester.pump();
      final eraser =
          await tester.startGesture(origin + const Offset(30, 20), kind: kind);
      await eraser.up();
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        expect(await store.watchAnnotations('doc').first, isEmpty);
      });
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    });
  }
}

Uint8List _pdf() {
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] >>',
  ];
  final pdf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(pdf.length);
    pdf.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xref = pdf.length;
  pdf.write('xref\n0 ${offsets.length}\n0000000000 65535 f \n');
  for (final offset in offsets.skip(1)) {
    pdf.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  pdf.write('trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\n'
      'startxref\n$xref\n%%EOF');
  return Uint8List.fromList(ascii.encode(pdf.toString()));
}
