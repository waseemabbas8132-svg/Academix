import 'dart:typed_data';

import 'file_download_stub.dart'
    if (dart.library.js_interop) 'file_download_web.dart' as implementation;

void downloadBytes(
  Uint8List bytes, {
  required String filename,
  required String contentType,
}) =>
    implementation.downloadBytes(
      bytes,
      filename: filename,
      contentType: contentType,
    );
