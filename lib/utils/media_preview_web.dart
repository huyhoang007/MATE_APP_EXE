// ============================================================
// media_preview_web.dart — Implementation cho WEB (Chrome/Edge).
//
// Được chọn tự động qua conditional export trong media_preview.dart.
//
// Ở web, `XFile.path` là blob: URL (không phải đường dẫn filesystem):
//   blob:http://localhost:61659/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
//
// Vì vậy:
//   - Ảnh  → Image.network(blobUrl). Flutter web decode ảnh qua XHR
//            (responseType arraybuffer) nên blob: URL hoạt động bình thường.
//   - Video → VideoPlayerController.networkUrl(blobUrl).
//            video_player_web hỗ trợ blob URL trong nhánh
//            DataSourceType.network ("it can be a Blob").
//
// TUYỆT ĐỐI KHÔNG dùng dart:io ở file này — sẽ throw
// "Unsupported operation" khi chạy trên web.
// ============================================================

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

/// Tạo [ImageProvider] để hiển thị ảnh local trên web.
ImageProvider buildLocalImageProvider(String path) => NetworkImage(path);

/// Tạo [VideoPlayerController] để phát video local trên web.
VideoPlayerController buildLocalVideoController(String path) =>
    VideoPlayerController.networkUrl(Uri.parse(path));
