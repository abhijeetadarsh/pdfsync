// Native profile benchmark. See docs/performance.md for invocation and limits.
import 'dart:async';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:pdfsync/sync/api_client.dart';
import 'package:pdfsync/sync/local_store.dart';
import 'package:pdfsync/sync/record.dart';
import 'package:pdfsync/sync/sync_engine.dart';
import 'package:pdfsync/ui/app_theme.dart';
import 'package:pdfsync/ui/reader_page.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  final path = arguments.isEmpty
      ? const String.fromEnvironment('PDFSYNC_BENCH_PDF')
      : arguments.first;
  if (path.isEmpty) throw ArgumentError('Set PDFSYNC_BENCH_PDF to a local PDF');
  final support = await getApplicationSupportDirectory();
  final directory =
      await Directory('${support.path}/blobs').create(recursive: true);
  await File(path).copy('${directory.path}/benchmark.pdf');
  // Avoid an optional cover repair competing with the reader benchmark.
  final thumbnails =
      await Directory('${support.path}/thumbnails').create(recursive: true);
  await File('${thumbnails.path}/benchmark.png').writeAsBytes([0]);
  final store = await LocalStore.open('reader_benchmark');
  await store.put('readstate', 'benchmark', {'page': 1});
  final engine = SyncEngine(store, ApiClient('http://127.0.0.1:1'));
  await pdfrxInitialize();
  final clock = Stopwatch()..start();
  final build = <double>[];
  final raster = <double>[];
  var janky = 0;
  var stage = 'open';
  SchedulerBinding.instance.addTimingsCallback((frames) {
    for (final frame in frames) {
      final b = frame.buildDuration.inMicroseconds / 1000;
      final r = frame.rasterDuration.inMicroseconds / 1000;
      build.add(b);
      raster.add(r);
      if (b > 16.67 || r > 16.67) janky++;
    }
  });
  void report() {
    double p90(List<double> values) {
      if (values.isEmpty) return 0;
      final sorted = [...values]..sort();
      return sorted[((sorted.length - 1) * .9).round()];
    }

    stdout.writeln('BENCH stage=$stage ms=${clock.elapsedMilliseconds} '
        'rssMiB=${(ProcessInfo.currentRss / 1048576).toStringAsFixed(1)} '
        'peakRssMiB=${(ProcessInfo.maxRss / 1048576).toStringAsFixed(1)} '
        'frames=${build.length} buildP90=${p90(build).toStringAsFixed(2)} '
        'rasterP90=${p90(raster).toStringAsFixed(2)} janky=$janky');
    build.clear();
    raster.clear();
    janky = 0;
  }

  runApp(MaterialApp(
      theme: AppTheme.build(Brightness.light),
      home: ReaderPage(
        engine: engine,
        doc: SyncRecord(kind: 'document', id: 'benchmark', hlc: '', data: {
          'title': 'Reader benchmark',
          'sha256': 'benchmark',
          'pageCount': 1
        }),
      )));
  PdfViewerController? controller;
  void findViewer(Element element) {
    final widget = element.widget;
    if (widget is PdfViewer && widget.controller?.isReady == true) {
      controller = widget.controller;
    }
    element.visitChildren(findViewer);
  }

  for (var i = 0; i < 600; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    WidgetsBinding.instance.rootElement?.visitChildren(findViewer);
    if (controller != null) break;
  }
  final viewer = controller;
  if (viewer == null) throw StateError('Reader did not become ready');
  report();
  await Future<void>.delayed(const Duration(seconds: 3));
  stage = 'settled';
  report();
  for (var pass = 0; pass < 2; pass++) {
    stage = pass == 0 ? 'scroll-forward' : 'scroll-back';
    for (var i = 0; i < 120; i++) {
      final matrix = viewer.value.clone();
      matrix.setEntry(1, 3, matrix.storage[13] + (pass == 0 ? -100 : 100));
      await viewer.goTo(viewer.makeMatrixInSafeRange(matrix),
          duration: Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
    report();
  }
  stage = 'zoom';
  await viewer.setZoom(viewer.centerPosition, viewer.currentZoom * 2,
      duration: Duration.zero);
  await Future<void>.delayed(const Duration(seconds: 2));
  report();
  stage = 'closed';
  runApp(const SizedBox());
  await Future<void>.delayed(const Duration(seconds: 2));
  report();
  engine.dispose();
  await store.close();
  exit(0);
}
