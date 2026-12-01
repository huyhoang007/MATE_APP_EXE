// Blob reader — trien khai stub cho native (khong dung blob URL).
//
// Khong bao gio duoc goi tren native — native doc file truc tiep.

import 'dart:typed_data';

/// Doc noi dung tu blob URL — khong ho tro tren native.
Future<Uint8List> readBlobBytes(String url) async {
  throw UnsupportedError('readBlobBytes chi ho tro tren web.');
}
