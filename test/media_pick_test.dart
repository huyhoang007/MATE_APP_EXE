// Test cho luồng chọn ảnh/video đa nền tảng (tab Khoảnh khắc).
//
// BUG NGUYÊN NHÂN: "Không thể chọn ảnh: Unsupported operation: ...".
//
// Nguyên nhân: code dùng `dart:io`'s File (File(path).length(),
// Image.file, VideoPlayerController.file) trong khi app chạy trên web.
// Trên web, `XFile.path` là blob: URL chứ không phải đường dẫn file,
// và mọi lệnh gọi dart:io đều throw UnsupportedError.
//
// Cách test:
//   - `flutter test` (VM)         → chạy nhánh NATIVE (dart:io).
//   - `flutter test --platform chrome` → chạy nhánh WEB (js_interop).
//   Test assert cả 2 nhánh đều hoạt động.
//
// LƯU Ý: file này cố tình KHÔNG import dart:io để chạy được trên cả 2
// nền tảng. Test tương tác filesystem nằm ở media_pick_io_test.dart.

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:mate_couple_app/utils/media_file.dart';
import 'package:mate_couple_app/utils/media_preview.dart';

void main() {
  test('MediaFile đọc length và bytes từ XFile', () async {
    // Tạo XFile từ bytes để không phụ thuộc filesystem.
    final bytes = Uint8List.fromList(
      List<int>.generate(1024, (i) => i % 256),
    );
    final xFile = XFile.fromData(
      bytes,
      mimeType: 'image/png',
      name: 'test.png',
      length: bytes.length,
    );

    final media = MediaFile(xFile);

    expect(await media.length(), bytes.length);
    expect(await media.readAsBytes(), bytes);
    // Native XFile.fromData có thể trả name rỗng → fallback basename path.
    expect(media.name, isNotEmpty);
    expect(media.mimeType, 'image/png');

    // openRead() phải trả về đúng số byte — đây là thứ Cloudinary
    // multipart upload dùng để đẩy file lên.
    final streamed = <int>[];
    await for (final chunk in media.openRead()) {
      streamed.addAll(chunk);
    }
    expect(streamed.length, bytes.length);
  });

  test('buildLocalImageProvider trả về provider hợp lệ', () {
    final provider = buildLocalImageProvider('/tmp/foo.png');
    expect(provider, isNotNull);
    expect(provider, isA<ImageProvider>());
  });

  test('buildLocalVideoController tạo controller với dataSource', () async {
    final controller = buildLocalVideoController('/tmp/foo.mp4');
    expect(controller, isNotNull);
    // dataSource phải được điền đúng theo nền tảng:
    // native → file:///tmp/foo.mp4, web → giữ nguyên path.
    expect(controller.dataSource, isNotEmpty);
    await controller.dispose();
  });

  test('Nền tảng web dùng NetworkImage, native dùng FileImage', () {
    final provider = buildLocalImageProvider('/tmp/foo.png');
    if (kIsWeb) {
      // Web: blob URL / URL thường → NetworkImage.
      expect(provider, isA<NetworkImage>());
    } else {
      // Native: đường dẫn file thật → FileImage.
      expect(provider, isA<FileImage>());
    }
  });
}
