import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:pdfsync/sync/api_client.dart';
import 'package:pdfsync/sync/local_store.dart';
import 'package:pdfsync/sync/sync_engine.dart';
import 'package:pdfsync/sync/thumbnails.dart';
import 'package:pdfsync/ui/annotation_layer.dart';
import 'package:pdfsync/ui/app_theme.dart';
import 'package:pdfsync/ui/reader_page.dart';
import 'package:sembast/sembast_memory.dart';

import 'sync_integration_test.dart' show MemBlobCache;

void main() {
  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets('new note keeps keyboard focus after $kind tap completes',
        (tester) async {
      late LocalStore store;
      late SyncEngine engine;
      await tester.runAsync(() async {
        await pdfrxInitialize();
        store = await LocalStore.fromDatabase(await databaseFactoryMemory
            .openDatabase('note-focus-${kind.name}'));
        final blobs = MemBlobCache();
        await blobs.put('test-pdf', _pdf());
        final thumbnails = ThumbnailService(
            store, ApiClient('http://localhost:1'), blobs,
            cache: MemBlobCache(), render: (_) async => null);
        engine = SyncEngine(store, ApiClient('http://localhost:1'),
            blobs: blobs, thumbnails: thumbnails);
        await store.put('document', 'doc', {
          'title': 'Focus regression',
          'sha256': 'test-pdf',
          'pageCount': 1,
        });
      });
      addTearDown(() async {
        engine.dispose();
        await tester.runAsync(store.close);
      });
      final doc = await tester.runAsync(() => store.get('document', 'doc'));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(Brightness.dark),
        home: ReaderPage(engine: engine, doc: doc!),
      ));
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byType(AnnotationLayer).evaluate().isNotEmpty) break;
      }
      expect(find.byType(AnnotationLayer), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byTooltip('Note – tap'));
      await tester.pump();
      final viewer = tester.widget<PdfViewer>(find.byType(PdfViewer));
      expect(
          tester
              .widget<AnnotationLayer>(find.byType(AnnotationLayer))
              .tool
              .name,
          'note');
      final gesture = await tester
          .startGesture(tester.getCenter(find.byType(PdfViewer)), kind: kind);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('New note'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();

      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.focusNode.hasFocus, isTrue,
          reason: 'The PDF tap must not steal focus from the note dialog');
      expect(tester.testTextInput.hasAnyClients, isTrue);
      tester.testTextInput.enterText('Type immediately without clicking again');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final annotations = await store.watchAnnotations('doc').first;
        expect(annotations.single.data['text'],
            'Type immediately without clicking again');
      });
      expect(viewer.controller!.focusNode!.canRequestFocus, isTrue,
          reason: 'Reader keyboard navigation must work again after saving');
      // Editing must autofocus too; cancelling restores reader focus and
      // keeps the original saved text.
      final layer =
          tester.widget<AnnotationLayer>(find.byType(AnnotationLayer));
      layer.onNoteTap(layer.annotations.value[1]!.single);
      await tester.pumpAndSettle();
      final editor = tester.widget<EditableText>(find.byType(EditableText));
      expect(editor.focusNode.hasFocus, isTrue);
      viewer.controller!.requestFocus();
      await tester.pump();
      expect(editor.focusNode.hasFocus, isTrue);
      tester.testTextInput.enterText('Discard this edit');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      viewer.controller!.requestFocus();
      await tester.pump();
      expect(viewer.controller!.focusNode!.hasFocus, isTrue);
      await tester.runAsync(() async {
        final annotations = await store.watchAnnotations('doc').first;
        expect(annotations.single.data['text'],
            'Type immediately without clicking again');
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
