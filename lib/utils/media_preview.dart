// ============================================================
// media_preview.dart — Hiển thị preview ảnh / video đa nền tảng.
//
// VÌ SAO CẦN FILE NÀY?
// --------------------
// image_picker trả về XFile, nhưng ý nghĩa của `XFile.path` khác
// nhau giữa các nền tảng:
//   - Native (Android/iOS/Desktop): path là đường dẫn file thật
//     trên filesystem (vd: /data/user/0/.../IMG_1234.jpg).
//   - Web: path là blob: URL (vd: blob:http://localhost:61659/abc-123),
//     vì trình duyệt không cho app truy cập filesystem.
//
// Hậu quả nếu dùng code không phân biệt nền tảng:
//   - Image.file(File(path))              → web không load được ảnh.
//   - VideoPlayerController.file(File())  → video_player_web ném lỗi
//     "web implementation of video_player cannot play local files".
//   - File(path).length() / .openRead()  → ném UnsupportedError
//     (Unsupported operation) — đây chính là lỗi người dùng thấy.
//
// CÁCH XỬ LÝ
// ----------
// Conditional export: chọn implementation theo nền tảng.
//   - Native → dùng dart:io File.
//   - Web    → dùng trực tiếp blob: URL (Image.network /
//              VideoPlayerController.networkUrl).
//
// Lưu ý: `dart.library.js_interop` là true cho mọi target web
// (dart2js / dartdevc / dartwasm) và false cho native.
// ============================================================

export 'media_preview_io.dart'
    if (dart.library.js_interop) 'media_preview_web.dart';
