// ChatMediaService
//
// Tien ich cho tin nhan thoai: ghi am, upload, tao duong danh.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:record/record.dart';

import 'blob_reader.dart';
import 'cloudinary_service.dart';

/// Wrapper quanh [AudioRecorder] de ghi am va upload len Cloudinary.
class ChatMediaService {
  ChatMediaService._();
  static final ChatMediaService instance = ChatMediaService._();

  final AudioRecorder _recorder = AudioRecorder();

  bool _recording = false;
  final Stopwatch _watch = Stopwatch();

  /// Dang ghi am hay khong.
  bool get isRecording => _recording;

  /// Thoi luong toi da (ms) — do bang Stopwatch vi [RecordState]
  /// khong cung cap duration.
  int get elapsedMs => _watch.elapsedMilliseconds;

  /// Bat dau ghi am.
  Future<bool> startRecording() async {
    if (_recording) return true;

    // Quyen ghi am co the nem loi tren browser (khong co device).
    bool granted = false;
    try {
      granted = await _recorder.hasPermission();
    } catch (_) {
      granted = false;
    }
    if (!granted) return false;

    final path = await _targetPath();
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 44100,
        numChannels: 1,
      ),
      path: path,
    );
    _watch
      ..reset()
      ..start();
    _recording = true;
    return true;
  }

  /// Dung ghi am va tra ve du lieu ghi am + thoi luong (ms).
  ///
  /// Tren native: doc tu file. Tren web: doc tu blob URL.
  Future<RecordedAudio?> stopRecording() async {
    if (!_recording) return null;

    String? path;
    try {
      path = await _recorder.stop();
    } catch (_) {
      path = null;
    }

    final ms = _watch.elapsedMilliseconds;
    _watch.stop();
    _recording = false;
    if (path == null) return null;

    try {
      final bytes = kIsWeb
          ? await _readBlob(path)
          : await File(path).readAsBytes();
      return RecordedAudio(bytes: bytes, durationMs: ms);
    } catch (_) {
      // Doc that bai — tra ve null de caller bo qua.
      return null;
    }
  }

  /// Huy ghi am (khong tao file).
  Future<void> cancelRecording() async {
    if (!_recording) return;
    await _recorder.cancel();
    _watch.stop();
    _recording = false;
  }

  /// Upload file ghi am len Cloudinary va tra ve secure_url.
  Future<String> uploadAudio({
    required Uint8List bytes,
    required String coupleId,
    void Function(double progress)? onProgress,
  }) async {
    final momentId = 'voice_${DateTime.now().millisecondsSinceEpoch}';
    return CloudinaryService.instance.uploadBytes(
      bytes: bytes,
      filename: '$momentId.wav',
      coupleId: coupleId,
      momentId: momentId,
      resourceType: 'raw',
      onProgress: onProgress,
    );
  }

  /// Upload anh len Cloudinary va tra ve secure_url.
  Future<String> uploadImage({
    required Uint8List bytes,
    required String filename,
    required String coupleId,
    void Function(double progress)? onProgress,
  }) async {
    final momentId = 'chat_${DateTime.now().millisecondsSinceEpoch}';
    return CloudinaryService.instance.uploadBytes(
      bytes: bytes,
      filename: filename,
      coupleId: coupleId,
      momentId: momentId,
      resourceType: 'image',
      onProgress: onProgress,
    );
  }

  /// Duong dan file ghi tam trong thu muc tam cua he dieu hanh.
  ///
  /// Tren web, `record` khong dung path thuc — chi can chuoi ten hop le.
  Future<String> _targetPath() async {
    final name = 'mate_voice_${DateTime.now().millisecondsSinceEpoch}.wav';
    if (kIsWeb) return name;
    final dir = Directory.systemTemp;
    return '${dir.path}/$name';
  }

  /// Doc blob tren web (record_web tra ve blob: URL).
  Future<Uint8List> _readBlob(String url) => readBlobBytes(url);
}

/// Ket qua ghi am.
class RecordedAudio {
  final Uint8List bytes;
  final int durationMs;

  const RecordedAudio({required this.bytes, required this.durationMs});
}
