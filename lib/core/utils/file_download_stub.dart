import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

class FileDownloadHelper {
  static Future<String> saveAndShareBytes({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
  }) async {
    if (mimeType == 'application/pdf') {
      await Printing.sharePdf(bytes: bytes, filename: filename);
      return 'Shared $filename';
    }
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }
}
