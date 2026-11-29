import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:pdfsync/sync/api_client.dart';
import 'package:pdfsync/sync/local_store.dart';
import 'package:pdfsync/sync/platform/db_io.dart';
import 'package:pdfsync/sync/sync_engine.dart';
import 'package:pdfsync/sync/thumbnails.dart';
import 'package:pdfsync/ui/annotation_layer.dart';
import 'package:pdfsync/ui/app_theme.dart';
import 'package:pdfsync/ui/reader_page.dart';
import 'package:sembast/sembast_memory.dart';

import 'support/pdf_fixture.dart';
import 'sync_integration_test.dart' show MemBlobCache;

void main() {
  testWidgets(
      'file-backed reader resumes, measures mixed pages on demand, and recovers resources',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Directory root;
    late LocalStore store;
    late SyncEngine engine;
    await tester.runAsync(() async {
      await pdfrxInitialize();
      root = await Directory.systemTemp.createTemp('reader-loading-');
      store = await LocalStore.fromDatabase(
          await databaseFactoryMemory.openDatabase('reader-loading'));
      final cache = BlobCache(directoryPath: root.path);
      await cache.put('mixed', mixedSizePdf());
      final api = ApiClient('http://localhost:1');
      engine = SyncEngine(store, api,
          blobs: cache,
          thumbnails: ThumbnailService(store, api, cache,
              cache: MemBlobCache(), render: (_) async => null));
      await store.put('document', 'doc',
          {'title': 'Mixed pages', 'sha256': 'mixed', 'pageCount': 120});
      await store.put('readstate', 'doc', {'page': 85});
    });
    addTearDown(() async {
      engine.dispose();
      await tester.runAsync(() async {
        await store.close();
        await root.delete(recursive: true);
      });
    });
    final doc = await tester.runAsync(() => store.get('document', 'doc'));
    const capture = Key('reader-capture');
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(Brightness.light),
        home: RepaintBoundary(
            key: capture, child: ReaderPage(engine: engine, doc: doc!))));
    Future<void> waitFor(bool Function() ready) async {
      for (var i = 0; i < 300; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
        if (ready()) return;
      }
      final viewer = tester.widget<PdfViewer>(find.byType(PdfViewer));
      final c = viewer.controller!;
      fail('Reader did not reach the expected state: page=${c.pageNumber} '
          'loaded=${c.document.pages.where((p) => p.isLoaded).map((p) => p.pageNumber).toList()} '
          'visible=${c.visibleRect} last=${c.layout.pageLayouts.last}');
    }

    await waitFor(() =>
        find.byType(PdfViewer).evaluate().isNotEmpty &&
        tester.widget<PdfViewer>(find.byType(PdfViewer)).controller!.isReady);
    final viewer = tester.widget<PdfViewer>(find.byType(PdfViewer));
    expect(viewer.documentRef, isA<PdfDocumentRefFile>());
    expect(viewer.initialPageNumber, 85);
    final controller = viewer.controller!;
    await waitFor(() =>
        controller.pageNumber == 85 && controller.document.pages[84].isLoaded);
    expect(controller.document.pages.where((page) => page.isLoaded).length,
        lessThan(30));
    expect(controller.document.pages[84].width, 400);
    // The reader finishes its initial positioning after pdfrx's first layout.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(
        () => controller.goToPage(pageNumber: 120, duration: Duration.zero));
    await waitFor(() => controller.document.pages[119].isLoaded);
    expect(controller.visibleRect.overlaps(controller.layout.pageLayouts.last),
        isTrue);
    expect(controller.document.pages[119].width, 600);
    final text =
        await tester.runAsync(() => controller.document.pages[119].loadText());
    expect(text!.fullText, contains('Page 120 selection text'));
    expect(find.byType(AnnotationLayer), findsWidgets);
    Future<void> expectPagePainted() async {
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
        final page = find.byWidgetPredicate(
            (widget) => widget is AnnotationLayer && widget.pageNumber == 120);
        final center = tester.getCenter(page);
        final boundary =
            tester.renderObject<RenderRepaintBoundary>(find.byKey(capture));
        final pixel = await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes =
              await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          final index =
              (center.dy.floor() * image.width + center.dx.floor()) * 4;
          final pixel = bytes!.buffer.asUint8List().sublist(index, index + 4);
          image.dispose();
          return pixel;
        });
        if (pixel![0] == 204 &&
            pixel[1] >= 229 &&
            pixel[1] <= 230 &&
            pixel[2] == 255 &&
            pixel[3] == 255) {
          return;
        }
      }
      fail('The visible page remained blank instead of painting its blue fill');
    }

    await expectPagePainted();
    tester.binding.handleMemoryPressure();
    await tester.pump();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
    await tester.pump();
    expect(
        tester
            .widget<PdfViewer>(find.byType(PdfViewer))
            .params
            .imageCacheBudget!
            .retainedBytes,
        0);
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
    await tester.pump();
    expect(tester.widget<PdfViewer>(find.byType(PdfViewer)).params.isVisible,
        isTrue);
    await waitFor(() =>
        controller.visibleRect.overlaps(controller.layout.pageLayouts.last));
    await expectPagePainted();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    await tester.runAsync(() async {
      await store.setMeta('uploaded:mixed', true);
      await engine.removeCachedPdf('mixed');
      expect(await engine.blobs.has('mixed'), isFalse,
          reason: 'Closing the reader must release its cache lease');
    });
  });
}
