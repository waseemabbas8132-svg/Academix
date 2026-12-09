import 'dart:typed_data';

void downloadBytes(
  Uint8List bytes, {
  required String filename,
  required String contentType,
}) {
  throw UnsupportedError('File downloads are only supported in the web app.');
}
