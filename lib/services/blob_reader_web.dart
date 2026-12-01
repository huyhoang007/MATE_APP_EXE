// Blob reader — trien khai web (doc blob: URL bang fetch).
//
// Chi duoc import tren web. Xem `blob_reader_stub.dart` cho native.

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Doc noi dung tu blob URL (record_web tra ve blob: URL).
Future<Uint8List> readBlobBytes(String url) async {
  final response = await web.window.fetch(url.toJS).toDart;
  final blob = await response.blob().toDart;
  final buffer = await blob.arrayBuffer().toDart;
  return buffer.toDart.asUint8List();
}
