// ============================================================
// cloudinary_signature_test.dart — Kiểm tra chuỗi signature Cloudinary.
//
// VÌ SAO CẦN FILE NÀY?
// --------------------
// Cloudinary TỪ CHỐI request với lỗi "Invalid Signature" (401) nếu
// các tham số trong chuỗi signature KHÔNG được sắp xếp theo thứ tự
// alphabet (ASCII).
//
// [BUG ĐÃ SỬA] Khi thêm tham số `overwrite=true` (để ghi đè avatar cũ
// thay vì tạo file mới `avatar_uid`, `avatar_uid1`...), chuỗi signature
// đã bị sai thứ tự:
//   SAI: folder=...&public_id=...&timestamp=...&overwrite=true&secret
//   ĐÚNG: folder=...&overwrite=true&public_id=...&timestamp=...&secret
//
// File này mô phỏng lại logic signature để chặn regression.
// ============================================================

import 'package:flutter_test/flutter_test.dart';

/// Dựng chuỗi signature giống hệt logic trong `CloudinaryService`.
///
/// [LƯU Ý] Giữ nguyên thứ tự tham số như code thật để test có ý nghĩa.
String buildSignature({
  required String folder,
  required String publicId,
  required String timestamp,
  required String apiSecret,
  bool overwrite = false,
}) {
  final toSign = 'folder=$folder'
      '${overwrite ? '&overwrite=true' : ''}'
      '&public_id=$publicId'
      '&timestamp=$timestamp'
      '$apiSecret';
  return toSign;
}

void main() {
  group('Cloudinary signature — thứ tự tham số', () {
    test('không overwrite: folder → public_id → timestamp', () {
      final sig = buildSignature(
        folder: 'mate/CODE01/images',
        publicId: 'avatar_uidA',
        timestamp: '1700000000',
        apiSecret: 'SECRET',
      );

      expect(
        sig,
        'folder=mate/CODE01/images&public_id=avatar_uidA'
        '&timestamp=1700000000SECRET',
      );
    });

    test('có overwrite: folder → overwrite → public_id → timestamp', () {
      final sig = buildSignature(
        folder: 'mate/CODE01/avatars',
        publicId: 'avatar_uidA',
        timestamp: '1700000000',
        apiSecret: 'SECRET',
        overwrite: true,
      );

      expect(
        sig,
        'folder=mate/CODE01/avatars&overwrite=true&public_id=avatar_uidA'
        '&timestamp=1700000000SECRET',
      );
    });

    test('thứ tự tham số luôn tăng dần theo alphabet', () {
      for (final overwrite in [true, false]) {
        final sig = buildSignature(
          folder: 'mate/CODE01/avatars',
          publicId: 'avatar_uidA',
          timestamp: '1700000000',
          apiSecret: 'SECRET',
          overwrite: overwrite,
        );

        final keys = sig
            .split('&')
            .take(3)
            .map((p) => p.split('=').first)
            .toList();

        final sorted = List<String>.from(keys)..sort();
        expect(keys, sorted,
            reason: 'overwrite=$overwrite: tham số phải alphabet để '
                'Cloudinary không báo "Invalid Signature".');
      }
    });

    test('"overwrite" nằm trước "public_id"', () {
      final sig = buildSignature(
        folder: 'f',
        publicId: 'p',
        timestamp: 't',
        apiSecret: 'S',
        overwrite: true,
      );

      expect(sig.indexOf('overwrite'), lessThan(sig.indexOf('public_id')));
    });

    test('"folder" luôn nằm đầu tiên', () {
      final sig = buildSignature(
        folder: 'f',
        publicId: 'p',
        timestamp: 't',
        apiSecret: 'S',
        overwrite: true,
      );

      expect(sig.startsWith('folder='), isTrue);
    });

    test('secret luôn nối cuối cùng (không có dấu &)', () {
      final sig = buildSignature(
        folder: 'f',
        publicId: 'p',
        timestamp: 't',
        apiSecret: 'MY_SECRET',
        overwrite: true,
      );

      expect(sig.endsWith('MY_SECRET'), isTrue);
    });
  });
}
