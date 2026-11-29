import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfsync/sync/api_client.dart';
import 'package:pdfsync/sync/local_store.dart';
import 'package:pdfsync/sync/platform/db_io.dart';
import 'package:pdfsync/sync/sync_engine.dart';
import 'package:pdfsync/sync/thumbnails.dart';
import 'package:sembast/sembast_memory.dart';

import 'sync_integration_test.dart' show MemBlobCache;

class FileOnlyCache extends BlobCache {
  FileOnlyCache(String root) : super(directoryPath: root);
  @override
  Future<Uint8List?> get(String sha) =>
      throw StateError('The native reader must not read the whole PDF');
}

void main() {
  late Directory directory;
  late LocalStore store;
  late HttpServer server;
  late SyncEngine engine;
  late BlobCache cache;
  var requests = 0;
  var sequence = 0;
  var missingResponse = true;
  final gate = <Completer<void>>[];
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('pdf-loading-');
    store = await LocalStore.fromDatabase(
        await databaseFactoryMemory.openDatabase('pdf-loading-${sequence++}'));
    cache = FileOnlyCache(directory.path);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests = 0;
    missingResponse = true;
    final api =
        ApiClient('http://127.0.0.1:${server.port}', token: 'test-token');
    engine = SyncEngine(store, api,
        blobs: cache,
        thumbnails: ThumbnailService(store, api, cache,
            cache: MemBlobCache(), render: (_) async => null));
    store.onLocalChange = null;
    server.listen((request) async {
      if (request.uri.path.startsWith('/api/blobs/')) requests++;
      expect(request.headers.value(HttpHeaders.authorizationHeader),
          'Bearer test-token');
      if (request.uri.path.endsWith('/missing') && missingResponse) {
        request.response.statusCode = 404;
      } else if (request.uri.path.endsWith('/truncated')) {
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.write('HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\n');
        socket.add([1, 2]);
        await socket.flush();
        socket.destroy();
        return;
      } else {
        if (gate.isNotEmpty) await gate.removeAt(0).future;
        request.response.contentLength = 6;
        request.response.add([1, 2, 3]);
        await request.response.flush();
        request.response.add([4, 5, 6]);
      }
      await request.response.close();
    });
  });
  tearDown(() async {
    engine.dispose();
    await server.close(force: true);
    await store.close();
    await directory.delete(recursive: true);
  });

  test('cached native opens use paths, protect active files, and release once',
      () async {
    await cache.put('cached', Uint8List.fromList([1, 2, 3]));
    await store.setMeta('uploaded:cached', true);
    final first = await engine.openPdf('cached');
    final second = await engine.openPdf('cached');
    expect(first.bytes, isNull);
    expect(await File(first.path!).readAsBytes(), [1, 2, 3]);
    expect(requests, 0);
    await expectLater(engine.removeCachedPdf('cached'), throwsStateError);
    first.release();
    first.release();
    await expectLater(engine.removeCachedPdf('cached'), throwsStateError);
    second.release();
    await engine.removeCachedPdf('cached');
    expect(await cache.has('cached'), isFalse);
  });

  test('concurrent native opens share an authenticated streaming download',
      () async {
    final progress = <double>[];
    final barrier = Completer<void>();
    gate.add(barrier);
    final first = engine.openPdf('remote', onProgress: progress.add);
    final second = engine.openPdf('remote');
    barrier.complete();
    final sources = await Future.wait([first, second]);
    expect(requests, 1);
    expect(sources.map((source) => source.path).toSet().length, 1);
    expect(await File(sources.first.path!).readAsBytes(), [1, 2, 3, 4, 5, 6]);
    expect(sources.every((source) => source.bytes == null), isTrue);
    expect(progress.last, 1);
    expect(await store.getMeta<bool>('uploaded:remote'), isTrue);
    for (final source in sources) {
      source.release();
    }
  });

  test('failed and truncated downloads leave no cached PDF and can retry',
      () async {
    for (final sha in ['missing', 'truncated']) {
      await expectLater(
          engine.openPdf(sha), throwsA(isA<PdfDownloadException>()));
      expect(await cache.has(sha), isFalse);
      expect(await store.getMeta<bool>('uploaded:$sha'), isNull);
    }
    missingResponse = false;
    final source = await engine.openPdf('missing');
    expect(source.path, isNotNull);
    source.release();
    final entries = await Directory('${directory.path}/blobs').list().toList();
    expect(entries.every((entry) => entry is File), isTrue);
  });

  test('an interrupted stream preserves the previous atomic cache entry',
      () async {
    await cache.put('saved', Uint8List.fromList([7, 8]));
    Stream<List<int>> interrupted() async* {
      yield [1, 2, 3];
      throw StateError('connection lost');
    }

    await expectLater(
        cache.putStream('saved', interrupted()), throwsStateError);
    expect(
        await File((await cache.getFilePath('saved'))!).readAsBytes(), [7, 8]);
    final entries = await Directory('${directory.path}/blobs').list().toList();
    expect(entries.length, 1);
  });
}
