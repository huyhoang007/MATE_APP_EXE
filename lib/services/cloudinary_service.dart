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
import 'dart:io';
import 'package:crypto/crypto.dart' show sha1;
import 'package:http/http.dart' as http;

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
  /// [file]         : File cục bộ cần upload
  /// [coupleId]     : ID cặp đôi (dùng làm folder)
  /// [momentId]     : ID khoảnh khắc (dùng làm public_id)
  /// [isVideo]      : true = video, false = image
  /// [onProgress]   : callback progress (0.0 → 1.0), nullable
  ///
  /// Returns: secure_url trên Cloudinary
  Future<String> uploadMedia({
    required File file,
    required String coupleId,
    required String momentId,
    required bool isVideo,
    void Function(double progress)? onProgress,
  }) async {
    final resourceType = isVideo ? 'video' : 'image';
    final folder = 'mate/$coupleId/${isVideo ? 'videos' : 'images'}';

    // Tạo signature (SHA-1 của các params + secret)
    final timestamp = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final toSign = 'folder=$folder&public_id=$momentId&timestamp=$timestamp$_apiSecret';
    final signature = _sha1hex(toSign);

    // Build multipart request
    final uri = _uploadUri(resourceType);
    final request = http.MultipartRequest('POST', uri)
      ..fields['api_key'] = _apiKey
      ..fields['timestamp'] = timestamp
      ..fields['signature'] = signature
      ..fields['folder'] = folder
      ..fields['public_id'] = momentId;

    final fileBytes = await file.length();
    if (onProgress != null) {
      // Dùng ByteStream với tracking — đây là cách tốt nhất với package http
      final multipartFile = http.MultipartFile(
        'file',
        _trackingStream(file.openRead(), fileBytes, onProgress),
        fileBytes,
        filename: file.path.split('/').last.split('\\').last,
      );
      request.files.add(multipartFile);
    } else {
      request.files.add(await http.MultipartFile.fromPath('file', file.path));
    }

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
