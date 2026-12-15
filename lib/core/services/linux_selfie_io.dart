import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

class LinuxCameraPreview {
  Process? _process;
  final _frames = StreamController<Uint8List>.broadcast();
  Stream<Uint8List> get frames => _frames.stream;

  Future<void> start() async {
    final process = await Process.start('gst-launch-1.0', [
      '-q',
      'v4l2src',
      'device=/dev/video0',
      '!',
      'videoconvert',
      '!',
      'videorate',
      '!',
      'video/x-raw,framerate=10/1',
      '!',
      'jpegenc',
      '!',
      'fdsink',
      'fd=1',
    ]);
    _process = process;
    process.stderr.drain<void>();
    final buffer = <int>[];
    process.stdout.listen((chunk) {
      buffer.addAll(chunk);
      while (buffer.length >= 4) {
        var start = -1;
        for (var i = 0; i < buffer.length - 1; i++) {
          if (buffer[i] == 255 && buffer[i + 1] == 216) {
            start = i;
            break;
          }
        }
        if (start < 0) {
          buffer.removeRange(0, buffer.length - 1);
          break;
        }
        if (start > 0) buffer.removeRange(0, start);
        var end = -1;
        for (var i = 2; i < buffer.length - 1; i++) {
          if (buffer[i] == 255 && buffer[i + 1] == 217) {
            end = i + 2;
            break;
          }
        }
        if (end < 0) {
          if (buffer.length > 10000000) buffer.clear();
          break;
        }
        if (!_frames.isClosed) {
          _frames.add(Uint8List.fromList(buffer.sublist(0, end)));
        }
        buffer.removeRange(0, end);
      }
    });
    unawaited(
      process.exitCode.then((code) {
        if (code != 0 && !_frames.isClosed) {
          _frames.addError(
            StateError(
              'Camera unavailable. Check permissions or close other camera apps.',
            ),
          );
        }
      }),
    );
  }

  Future<void> dispose() async {
    _process?.kill();
    await _frames.close();
  }
}
