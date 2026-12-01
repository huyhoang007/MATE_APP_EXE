// Blob reader — chon implementation theo nen tang.
//
// Web  -> blob_reader_web.dart (fetch blob: URL)
// Native -> blob_reader_stub.dart (khong ho tro)

export 'blob_reader_stub.dart'
    if (dart.library.js_interop) 'blob_reader_web.dart';
