import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:sembast/sembast_io.dart';

Future<Database> openDb(String name) async {
  final dir = await getApplicationSupportDirectory();
  return databaseFactoryIo.openDatabase('${dir.path}/$name');
}

/// Content-addressed PDF cache on disk: `support/blobs/SHA256.pdf`
class BlobCache {
  BlobCache({this.namespace = 'blobs', this.extension = 'pdf', this.directoryPath});
  final String namespace;
  final String extension;
  /// Optional storage root for isolated tests and benchmarks.
  final String? directoryPath;
  Directory? _dir;

  Future<Directory> _root() async {
    if (_dir != null) return _dir!;
    final base = directoryPath == null
        ? await getApplicationSupportDirectory()
        : Directory(directoryPath!);
    _dir = await Directory('${base.path}/$namespace').create(recursive: true);
    return _dir!;
  }

  Future<File> _file(String sha) async => File('${(await _root()).path}/$sha.$extension');

  Future<bool> has(String sha) async => (await _file(sha)).exists();

  /// Allows PDFium to read cached files without a full Dart byte buffer.
  Future<String?> getFilePath(String sha) async {
    final file = await _file(sha);
    return await file.exists() ? file.path : null;
  }

  Future<Uint8List?> get(String sha) async {
    final f = await _file(sha);
    return await f.exists() ? f.readAsBytes() : null;
  }

  Future<void> put(String sha, Uint8List bytes) =>
      putStream(sha, Stream.value(bytes));

  /// Commit only complete downloads, keeping the previous file on failure.
  Future<void> putStream(String sha, Stream<List<int>> chunks) async {
    final f = await _file(sha);
    final temporary = await f.parent.createTemp('.download-');
    final tmp = File('${temporary.path}/blob');
    final sink = tmp.openWrite();
    var closed = false;
    try {
      await sink.addStream(chunks);
      await sink.flush();
      await sink.close();
      closed = true;
      await tmp.rename(f.path);
    } finally {
      // A failed addStream can already have closed the sink. Preserve that
      // original error and always remove partial downloads.
      if (!closed) {
        try {
          await sink.close();
        } catch (_) {}
      }
      await temporary.delete(recursive: true);
    }
  }

  Future<void> remove(String sha) async {
    final f = await _file(sha);
    if (await f.exists()) await f.delete();
  }
}
