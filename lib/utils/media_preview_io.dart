// ============================================================
// media_preview_io.dart — Implementation cho NATIVE (Android/iOS/Desktop).
//
// Được chọn tự động qua conditional export trong media_preview.dart.
//
// Ở native, `XFile.path` là đường dẫn file thật trên filesystem nên
// có thể dùng trực tiếp FileImage / VideoPlayerController.file.
// ============================================================

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

/// Tạo [ImageProvider] để hiển thị ảnh local trên native.
ImageProvider buildLocalImageProvider(String path) => FileImage(File(path));

/// Tạo [VideoPlayerController] để phát video local trên native.
VideoPlayerController buildLocalVideoController(String path) =>
    VideoPlayerController.file(File(path));
