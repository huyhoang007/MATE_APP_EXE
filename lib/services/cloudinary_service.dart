// ============================================================
// CloudinaryService — Upload ảnh / video lên Cloudinary
//
// Dùng Cloudinary REST API (unsigned / signed upload).
// Không cần SDK riêng — chỉ dùng package `http`.
//
// Credentials được nhúng trực tiếp (không dùng .env vì Flutter
// chạy trên mobile — không có file hệ thống .env runtime).
// Trong production: đưa API_SECRET lên Cloud Function / backend.
//
// Upload path:
//   Image → folder: mate/{coupleId}/images/{momentId}
//   Video → folder: mate/{coupleId}/videos/{momentId}
//
// Return: Cloudinary secure_url (https://res.cloudinary.com/...)
// ============================================================

import 'dart:convert';
import 'package:crypto/crypto.dart' show sha1;
import 'package:http/http.dart' as http;
import '../utils/media_file.dart';

class CloudinaryException implements Exception {
  final String message;
  const CloudinaryException(this.message);
  @override
  String toString() => 'CloudinaryException: $message';
}

class CloudinaryService {
  CloudinaryService._();
  static final CloudinaryService instance = CloudinaryService._();

  // ---- Credentials ----
  static const String _cloudName = 'lqn9cl9w';
  static const String _apiKey = '587981756757771';
  static const String _apiSecret = 'zl4irDxQ1xSJte20V1aiPk3GmBA';

  static const Duration _uploadTimeout = Duration(minutes: 5);

  // ---- Upload endpoint ----
  static Uri _uploadUri(String resourceType) => Uri.parse(
      'https://api.cloudinary.com/v1_1/$_cloudName/$resourceType/upload');

  /// Upload file (ảnh hoặc video) lên Cloudinary.
  ///
  /// [file]         : [MediaFile] cục bộ cần upload (đa nền tảng —
  ///                   native đọc disk, web đọc Blob)
  /// [coupleId]     : ID cặp đôi (dùng làm folder)
  /// [momentId]     : ID khoảnh khắc (dùng làm public_id)
  /// [isVideo]      : true = video, false = image
  /// [resourceType] : 'image' | 'video' | 'raw' (mặc định suy ra từ isVideo)
  /// [onProgress]   : callback progress (0.0 → 1.0), nullable
  /// [overwrite]    : true = ghi đè asset cùng `public_id` thay vì tạo
  ///                   file mới (`xxx`, `xxx1`, ...). Dùng cho avatar.
  /// [folderOverride]: ghi đè folder mặc định (VD: `mate/{code}/avatars`).
  ///
  /// Returns: secure_url trên Cloudinary
  Future<String> uploadMedia({
    required MediaFile file,
    required String coupleId,
    required String momentId,
    required bool isVideo,
    String? resourceType,
    void Function(double progress)? onProgress,
    bool overwrite = false,
    String? folderOverride,
  }) async {
    final rt = resourceType ?? (isVideo ? 'video' : 'image');
    final folder = folderOverride ??
        'mate/$coupleId/${rt == 'raw' ? 'audio' : (rt == 'video' ? 'videos' : 'images')}';

    // Tạo signature (SHA-1 của các params + secret)
    //
    // [LƯU Ý] `overwrite` phải được ký luôn nếu truyền đi, nếu không
    // Cloudinary sẽ từ chối với lỗi "signature mismatch". Vì vậy ta
    // xây chuỗi ký theo đúng thứ tự params sẽ gửi.
    final timestamp = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final toSign = overwrite
        ? 'folder=$folder&overwrite=true&public_id=$momentId&timestamp=$timestamp$_apiSecret'
        : 'folder=$folder&public_id=$momentId&timestamp=$timestamp$_apiSecret';
    final signature = _sha1hex(toSign);

    // Build multipart request
    final uri = _uploadUri(rt);
    final request = http.MultipartRequest('POST', uri)
      ..fields['api_key'] = _apiKey
      ..fields['timestamp'] = timestamp
      ..fields['signature'] = signature
      ..fields['folder'] = folder
      ..fields['public_id'] = momentId;

    // Chỉ thêm `overwrite` khi thực sự cần ghi đè asset cùng public_id.
    if (overwrite) {
      request.fields['overwrite'] = 'true';
    }

    // [FIX] Không dùng MultipartFile.fromPath vì hàm đó phụ thuộc
    // dart:io (chỉ có trên native). Dùng stream thuần để chạy được
    // trên cả web — web đọc nội dung qua Blob.
    final fileBytes = await file.length();
    final filename = _safeFileName(file.name, file.path);
    request.files.add(
      http.MultipartFile(
        'file',
        onProgress == null
            ? file.openRead()
            : _trackingStream(file.openRead(), fileBytes, onProgress),
        fileBytes,
        filename: filename,
      ),
    );

    // Send với timeout
    final streamedResponse = await request.send().timeout(_uploadTimeout);
    final response = await http.Response.fromStream(streamedResponse);

    if (response.statusCode != 200) {
      final body = _tryDecodeJson(response.body);
      final String errMsg;
      if (body is Map) {
        final errorObj = body['error'];
        errMsg = (errorObj is Map ? errorObj['message'] : null)?.toString() ??
            'HTTP ${response.statusCode}';
      } else {
        errMsg = 'HTTP ${response.statusCode}';
      }
      throw CloudinaryException('Upload thất bại: $errMsg');
    }

    final data = json.decode(response.body) as Map<String, dynamic>;
    final secureUrl = data['secure_url'] as String?;
    if (secureUrl == null || secureUrl.isEmpty) {
      throw const CloudinaryException('Cloudinary không trả về URL hợp lệ.');
    }
    return secureUrl;
  }

  /// Upload bytes thang (dung cho web — record_web tra ve blob URL).
  Future<String> uploadBytes({
    required List<int> bytes,
    required String filename,
    required String coupleId,
    required String momentId,
    String resourceType = 'raw',
    void Function(double progress)? onProgress,
  }) async {
    final folder = 'mate/$coupleId/${resourceType == 'raw' ? 'audio' : 'images'}';

    final timestamp = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final toSign = 'folder=$folder&public_id=$momentId&timestamp=$timestamp$_apiSecret';
    final signature = _sha1hex(toSign);

    final request = http.MultipartRequest('POST', _uploadUri(resourceType))
      ..fields['api_key'] = _apiKey
      ..fields['timestamp'] = timestamp
      ..fields['signature'] = signature
      ..fields['folder'] = folder
      ..fields['public_id'] = momentId;

    final total = bytes.length;
    if (onProgress != null) {
      request.files.add(
        http.MultipartFile(
          'file',
          _trackingStream(Stream.value(bytes), total, onProgress),
          total,
          filename: filename,
        ),
      );
    } else {
      request.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: filename),
      );
    }

    final streamed = await request.send().timeout(_uploadTimeout);
    final response = await http.Response.fromStream(streamed);
    return _parseUploadResponse(response);
  }

  /// Parse response upload -> secure_url.
  String _parseUploadResponse(http.Response response) {
    if (response.statusCode != 200) {
      final body = _tryDecodeJson(response.body);
      final String errMsg;
      if (body is Map) {
        final errorObj = body['error'];
        errMsg = (errorObj is Map ? errorObj['message'] : null)?.toString() ??
            'HTTP ${response.statusCode}';
      } else {
        errMsg = 'HTTP ${response.statusCode}';
      }
      throw CloudinaryException('Upload thất bại: $errMsg');
    }

    final data = json.decode(response.body) as Map<String, dynamic>;
    final secureUrl = data['secure_url'] as String?;
    if (secureUrl == null || secureUrl.isEmpty) {
      throw const CloudinaryException('Cloudinary không trả về URL hợp lệ.');
    }
    return secureUrl;
  }

  /// Xóa asset khỏi Cloudinary (cleanup khi moment bị xóa).
  /// publicId dạng: "mate/{coupleId}/images/{momentId}"
  Future<void> deleteAsset({
    required String publicId,
    required bool isVideo,
  }) async {
    final resourceType = isVideo ? 'video' : 'image';
    final timestamp = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final toSign = 'public_id=$publicId&timestamp=$timestamp$_apiSecret';
    final signature = _sha1hex(toSign);

    final uri = Uri.parse(
        'https://api.cloudinary.com/v1_1/$_cloudName/$resourceType/destroy');
    await http.post(uri, body: {
      'public_id': publicId,
      'api_key': _apiKey,
      'timestamp': timestamp,
      'signature': signature,
    }).timeout(const Duration(seconds: 15));
    // Lỗi xóa không throw — orphaned asset vẫn chấp nhận được
  }

  // ---- Helpers ----

  /// Lấy tên file an toàn để gửi lên Cloudinary.
  ///
  /// - Native: `XFile.name` là basename của path thật.
  /// - Web:    `XFile.name` là tên file gốc do trình duyệt cung cấp,
  ///           nhưng có thể rỗng → fallback sang basename của blob URL.
  ///
  /// Luôn trả về chuỗi không rỗng và không chứa ký tự lạ để
  /// header multipart không bị hỏng.
  static String _safeFileName(String name, String path) {
    var candidate = name.trim();
    if (candidate.isEmpty) {
      // Fallback: lấy phần cuối của path (native) hoặc blob URL (web).
      final segments = path.split(RegExp(r'[/\\]'));
      candidate = segments.isNotEmpty ? segments.last : '';
    }
    if (candidate.isEmpty) return 'upload.bin';

    // Chỉ giữ ký tự an toàn cho header HTTP.
    candidate = candidate.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return candidate.isEmpty ? 'upload.bin' : candidate;
  }

  static String _sha1hex(String input) {
    final bytes = utf8.encode(input);
    final digest = sha1.convert(bytes);
    return digest.toString();
  }

  static Stream<List<int>> _trackingStream(
    Stream<List<int>> source,
    int total,
    void Function(double) onProgress,
  ) async* {
    int sent = 0;
    await for (final chunk in source) {
      sent += chunk.length;
      onProgress(total > 0 ? sent / total : 0.0);
      yield chunk;
    }
  }

  static dynamic _tryDecodeJson(String body) {
    try {
      return json.decode(body);
    } catch (_) {
      return null;
    }
  }
}
