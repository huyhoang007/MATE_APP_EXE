// ============================================================
// media_file.dart — Đọc dữ liệu file media đa nền tảng.
//
// VÌ SAO CẦN FILE NÀY?
// --------------------
// image_picker trả về XFile (từ package cross_file) — abstraction
// đa nền tảng của File:
//   - Native: XFile.path là đường dẫn filesystem thật.
//   - Web:    XFile.path là blob: URL.
//
// Nhưng XFile có hạn chế quan trọng:
//   - `openRead()` trên web KHÔNG cần thiết (và tốn bộ nhớ).
//   - `length()` trên web đọc Blob (OK) nhưng trên native đọc disk.
//   - Để upload multipart lên Cloudinary, ta cần một Stream<byte>.
//
// VÌ VẬY: dùng XFile.openRead() — cross_file đã implement sẵn cho cả
// hai nền tảng (io.dart: _file.openRead(), html.dart: blob.slice()).
// Không cần dart:io ở đây.
//
// Lưu ý quan trọng: trên web, `XFile.openRead()` cần Blob còn sống.
// image_picker_for_web tạo blob URL qua URL.createObjectURL và KHÔNG
// revoke trước khi ta dùng → an toàn trong vòng đời của moment.
// ============================================================

import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';

  /// Bọc [XFile] với các helper đọc dữ liệu an toàn trên mọi nền tảng.
class MediaFile {
  final XFile xFile;

  const MediaFile(this.xFile);

  /// Đường dẫn (native) hoặc blob: URL (web).
  String get path => xFile.path;

  /// Tên file để hiển thị / gửi lên server.
  ///
  /// Lưu ý: `XFile.name` chỉ được implement đầy đủ trên web.
  /// Trên native, XFile có thể trả về chuỗi rỗng (vd: khi dựng từ bytes)
  /// → fallback sang basename của path.
  String get name {
    final raw = xFile.name.trim();
    if (raw.isNotEmpty) return raw;

    // Fallback: lấy phần cuối của path.
    final segments = path.split(RegExp(r'[/\\]'));
    final last = segments.isNotEmpty ? segments.last.trim() : '';
    return last.isEmpty ? 'upload.bin' : last;
  }

  /// MIME type nếu có (web luôn có; native thường null).
  String? get mimeType => xFile.mimeType;

  /// Kích thước file (bytes).
  Future<int> length() => xFile.length();

  /// Đọc toàn bộ nội dung file.
  Future<Uint8List> readAsBytes() => xFile.readAsBytes();

  /// Stream nội dung file — dùng cho multipart upload.
  ///
  /// Hoạt động trên cả native (đọc disk) và web (đọc Blob).
  Stream<List<int>> openRead() => xFile.openRead();
}
