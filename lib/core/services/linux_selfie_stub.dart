import 'dart:typed_data';

class LinuxCameraPreview {
  Stream<Uint8List> get frames => const Stream.empty();
  Future<void> start() => Future.error(UnsupportedError('Camera unavailable'));
  Future<void> dispose() async {}
}
