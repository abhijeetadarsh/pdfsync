import 'dart:typed_data';

/// One reader's lease on a cached PDF. Native readers use [path]; web and
/// in-memory stores use [bytes]. Release after removing the viewer.
class PdfSource {
  PdfSource({this.path, this.bytes, required void Function() onRelease})
      : assert((path == null) != (bytes == null)),
        _onRelease = onRelease;

  final String? path;
  final Uint8List? bytes;
  void Function()? _onRelease;

  void release() {
    final callback = _onRelease;
    _onRelease = null;
    callback?.call();
  }
}
