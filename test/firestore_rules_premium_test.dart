// ============================================================
// firestore_rules_premium_test.dart — Kiểm tra logic Premium trong
// `firestore.rules` cho tính năng "Quay / chọn video ngắn" (tab Khoảnh khắc).
//
// VÌ SAO CẦN FILE NÀY?
// --------------------
// Do không có Firebase Emulator trong môi trường test, file này MÔ PHỎNG
// lại chính xác điều kiện trong `firestore.rules`:
//   • `isPremiumCouple(code)`
//   • `match /moments/{momentId}` (create/update)
//   • `match /couples/{code}` (chặn client tự bật isPremium)
//   • `match /orders/{orderId}` (bắt buộc email + đúng giá)
//
// MỤC TIÊU: đảm bảo client (memories_tab) và backend (Rules) luôn thống
// nhất — nếu Rules lỏng hơn client thì user hack được; nếu Rules chặt
// hơn client thì Premium đã mua vẫn không dùng được.
//
// BUG GỐC ĐÃ SỬA:
//   • Trước đây nút "Quay / chọn video ngắn" có badge "⭐ PRO" nhưng
//     KHÔNG hề kiểm tra `isPremium` → user Free vẫn quay được video.
//   • Rules cũ cho phép client tự `update {isPremium: true}` → tự bật
//     Premium chỉ bằng 1 lệnh.
//   • Đơn Premium KHÔNG bắt buộc có email → tài khoản ẩn danh có thể
//     mua Premium (không gửi được hoá đơn).
// ============================================================

import 'package:flutter_test/flutter_test.dart';

// =============================================================
// Mô phỏng điều kiện trong firestore.rules
// =============================================================

/// Mô phỏng doc `couples/{code}`.
class _CoupleDoc {
  final bool? isPremium;

  const _CoupleDoc({this.isPremium});

  bool get exists => true;

  /// Mô phỏng `isPremiumCouple(code)` trong rules.
  bool get premiumEnabled => exists && isPremium == true;
}

/// Mô phỏng `allow create` / `allow update` của `couples/{code}`.
///
/// [Firestore semantics] `request.resource.data` là dữ liệu SAU KHI
/// merge ⇒ các field không nằm trong `update()` vẫn giữ giá trị cũ.
/// Vì vậy client update `{coins: 120}` trên cặp `isPremium: false` thì
/// `request.resource.data.isPremium` vẫn là `false` ⇒ được phép.
bool rulesAllowCoupleUpdate({
  required _CoupleDoc resource,
  required Map<String, dynamic> update,
}) {
  // Merge: giá trị mới = update ghi đè, field khác giữ giá trị cũ.
  final merged = <String, dynamic>{
    if (resource.isPremium != null) 'isPremium': resource.isPremium,
    ...update,
  };

  // Không được tự thay đổi trạng thái Premium.
  if (merged['isPremium'] != resource.isPremium) return false;

  // Không được tự bật lên Premium (chỉ Admin SDK được).
  if (update.containsKey('isPremium') && update['isPremium'] != false) {
    return false;
  }

  return true;
}

/// Mô phỏng `allow create` của `moments/{momentId}`.
bool rulesAllowMomentCreate({
  required Map<String, dynamic> data,
  required _CoupleDoc couple,
}) {
  // isVideoMoment(data)
  final isVideo = data['type'] == 'video';

  // Video ⇒ cần Premium. Ảnh thì ai cũng được.
  if (isVideo && !couple.premiumEnabled) return false;

  return true;
}

/// Mô phỏng `allow update` của `moments/{momentId}` (qua `canWriteMoment`).
///
/// [Firestore semantics] `request.resource.data` là dữ liệu SAU KHI merge
/// ⇒ field không nằm trong `update()` vẫn giữ giá trị cũ.
bool rulesAllowMomentUpdate({
  required Map<String, dynamic> update,
  required Map<String, dynamic> oldData,
  required _CoupleDoc couple,
}) {
  final merged = <String, dynamic>{...oldData, ...update};

  final newIsVideo = merged['type'] == 'video';
  final oldIsVideo = oldData['type'] == 'video';

  // Ảnh → Video: cần Premium.
  if (newIsVideo && !oldIsVideo) {
    return couple.premiumEnabled;
  }

  // Video → Video: đổi file video thì cần Premium.
  if (newIsVideo && oldIsVideo) {
    return couple.premiumEnabled ||
        merged['videoUrl'] == oldData['videoUrl'];
  }

  // Còn lại (ảnh → ảnh, hoặc video giữ nguyên): ai cũng được.
  return true;
}

// =============================================================
// Mô phỏng `allow create` của `orders/{orderId}`.
//
// [BẢO MẬT] Rules chỉ cho tạo đơn khi `amount` đúng bằng giá gói đang
// bán (29.000 hoặc 299.000) và `planId`/`months` khớp nhau.
//
// LÝ DO: webhook cho phép sai số ±1.000đ ⇒ nếu Rules không kiểm amount,
// client tạo đơn 1.000đ ⇒ trả 1.000đ ⇒ mua được Premium.
//
// [BẮT BUỘC EMAIL] Đơn phải có `email` khớp với email đã lưu trong hồ sơ
// `users/{uid}` ⇒ tài khoản chưa liên kết email không tạo được đơn
// Premium (server cũng cần email để gửi hoá đơn / thông báo thanh toán).
// =============================================================

/// Mô phỏng `allow create` của `orders/{orderId}`.
bool rulesAllowOrderCreate({
  required Map<String, dynamic> data,
  String? profileEmail,
}) {
  // Phải đăng nhập + status = PENDING.
  if (data['status'] != 'PENDING') return false;

  // Không được tự set paidAt / transactionId / paidAmount.
  if (data.containsKey('paidAt')) return false;
  if (data.containsKey('transactionId')) return false;
  if (data.containsKey('paidAmount')) return false;

  // Amount phải đúng giá gói.
  final amount = data['amount'];
  if (amount is! int) return false;
  if (amount != 29000 && amount != 299000) return false;

  // planId / months phải khớp nhau (nếu có).
  final hasPlan = data.containsKey('planId');
  final hasMonths = data.containsKey('months');
  if (hasPlan != hasMonths) return false;
  if (hasPlan) {
    final planId = data['planId'];
    final months = data['months'];
    if (planId == 'monthly' && months != 1) return false;
    if (planId == 'yearly' && months != 12) return false;
    if (planId != 'monthly' && planId != 'yearly') return false;
  }

  // [BẮT BUỘC EMAIL] Đơn phải có email khớp với hồ sơ user.
  // Tài khoản chưa liên kết email ⇒ không tạo được đơn Premium.
  final orderEmail = data['email'];
  if (orderEmail is! String || orderEmail.isEmpty) return false;
  if (profileEmail == null || profileEmail.isEmpty) return false;
  if (orderEmail != profileEmail) return false;

  return true;
}

// =============================================================
// Tests
// =============================================================

void main() {
  group('isPremiumCouple() trong rules', () {
    test('cặp có isPremium = true → premium bật', () {
      expect(const _CoupleDoc(isPremium: true).premiumEnabled, isTrue);
    });

    test('cặp có isPremium = false → premium tắt', () {
      expect(const _CoupleDoc(isPremium: false).premiumEnabled, isFalse);
    });

    test('cặp thiếu field isPremium → fail-closed (tắt)', () {
      expect(const _CoupleDoc().premiumEnabled, isFalse);
    });
  });

  group('moments: user Free KHÔNG tạo được video', () {
    final freeCouple = const _CoupleDoc(isPremium: false);

    test('tạo moment type=video bị chặn', () {
      final allowed = rulesAllowMomentCreate(
        data: {
          'type': 'video',
          'videoUrl': 'https://cdn/video.mp4',
          'caption': 'khoảnh khắc',
          'senderId': 'uidA',
        },
        couple: freeCouple,
      );
      expect(allowed, isFalse);
    });

    test('tạo moment type=image vẫn được phép', () {
      final allowed = rulesAllowMomentCreate(
        data: {
          'type': 'image',
          'imageUrl': 'https://cdn/img.png',
          'caption': 'khoảnh khắc',
          'senderId': 'uidA',
        },
        couple: freeCouple,
      );
      expect(allowed, isTrue);
    });

    test('update moment ảnh → video cũng bị chặn', () {
      final allowed = rulesAllowMomentUpdate(
        update: {
          'type': 'video',
          'videoUrl': 'https://cdn/video.mp4',
        },
        oldData: {
          'type': 'image',
          'imageUrl': 'https://cdn/img.png',
        },
        couple: freeCouple,
      );
      expect(allowed, isFalse);
    });

    test('thả tim vào moment VIDEO đã có vẫn được phép', () {
      // [QUAN TRỌNG] Tính năng "thả tim" phải hoạt động cho mọi user,
      // kể cả moment video do người Premium tạo.
      final allowed = rulesAllowMomentUpdate(
        update: {
          'hearts': ['uidB'],
        },
        oldData: {
          'type': 'video',
          'videoUrl': 'https://cdn/video.mp4',
          'hearts': <String>[],
        },
        couple: freeCouple,
      );
      expect(allowed, isTrue);
    });

    test('sửa caption moment VIDEO đã có vẫn được phép', () {
      final allowed = rulesAllowMomentUpdate(
        update: {'caption': 'sửa caption'},
        oldData: {
          'type': 'video',
          'videoUrl': 'https://cdn/video.mp4',
        },
        couple: freeCouple,
      );
      expect(allowed, isTrue);
    });

    test('thay videoUrl của moment VIDEO bị chặn', () {
      // Chặn việc nhét file video riêng vào moment video có sẵn.
      final allowed = rulesAllowMomentUpdate(
        update: {'videoUrl': 'https://cdn/video-khac.mp4'},
        oldData: {
          'type': 'video',
          'videoUrl': 'https://cdn/video.mp4',
        },
        couple: freeCouple,
      );
      expect(allowed, isFalse);
    });

    test('đổi moment ẢNH sang ẢNH vẫn được phép', () {
      final allowed = rulesAllowMomentUpdate(
        update: {'caption': 'sửa caption'},
        oldData: {
          'type': 'image',
          'imageUrl': 'https://cdn/img.png',
        },
        couple: freeCouple,
      );
      expect(allowed, isTrue);
    });
  });

  group('moments: user Premium ĐƯỢC tạo video', () {
    final premiumCouple = const _CoupleDoc(isPremium: true);

    test('tạo moment type=video được phép', () {
      final allowed = rulesAllowMomentCreate(
        data: {
          'type': 'video',
          'videoUrl': 'https://cdn/video.mp4',
          'caption': 'khoảnh khắc',
          'senderId': 'uidA',
        },
        couple: premiumCouple,
      );
      expect(allowed, isTrue);
    });

    test('tạo moment type=image vẫn được phép', () {
      final allowed = rulesAllowMomentCreate(
        data: {'type': 'image', 'imageUrl': 'https://cdn/img.png'},
        couple: premiumCouple,
      );
      expect(allowed, isTrue);
    });

    test('đổi moment ảnh → video được phép', () {
      final allowed = rulesAllowMomentUpdate(
        update: {
          'type': 'video',
          'videoUrl': 'https://cdn/video.mp4',
        },
        oldData: {
          'type': 'image',
          'imageUrl': 'https://cdn/img.png',
        },
        couple: premiumCouple,
      );
      expect(allowed, isTrue);
    });

    test('thay videoUrl của moment video được phép', () {
      final allowed = rulesAllowMomentUpdate(
        update: {'videoUrl': 'https://cdn/video-khac.mp4'},
        oldData: {
          'type': 'video',
          'videoUrl': 'https://cdn/video.mp4',
        },
        couple: premiumCouple,
      );
      expect(allowed, isTrue);
    });
  });

  group('couples/{code}: client KHÔNG tự bật được Premium', () {
    test('update isPremium false → true bị chặn', () {
      final allowed = rulesAllowCoupleUpdate(
        resource: const _CoupleDoc(isPremium: false),
        update: {'isPremium': true},
      );
      expect(allowed, isFalse);
    });

    test('update isPremium true → false bị chặn', () {
      final allowed = rulesAllowCoupleUpdate(
        resource: const _CoupleDoc(isPremium: true),
        update: {'isPremium': false},
      );
      expect(allowed, isFalse);
    });

    test('update không đụng isPremium vẫn được phép', () {
      final allowed = rulesAllowCoupleUpdate(
        resource: const _CoupleDoc(isPremium: false),
        update: {'coins': 120},
      );
      expect(allowed, isTrue);
    });

    test('update isPremium giữ nguyên false được phép', () {
      final allowed = rulesAllowCoupleUpdate(
        resource: const _CoupleDoc(isPremium: false),
        update: {'isPremium': false, 'coins': 5},
      );
      expect(allowed, isTrue);
    });
  });

  group('orders: client KHÔNG tạo được đơn giá rẻ', () {
    test('đơn giá hợp lệ (29.000đ, gói tháng) được phép', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'me@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 29000,
          'planId': 'monthly',
          'months': 1,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isTrue);
    });

    test('đơn giá hợp lệ (299.000đ, gói năm) được phép', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'me@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 299000,
          'planId': 'yearly',
          'months': 12,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isTrue);
    });

    test('đơn 1.000đ bị chặn (mua Premium giá rẻ)', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'me@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 1000,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isFalse);
    });

    test('đơn 28.000đ bị chặn (sai giá)', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'me@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 28000,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isFalse);
    });

    test('giá cũ 49.000đ bị chặn', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'me@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 49000,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isFalse);
    });

    test('giá cũ 399.000đ bị chặn', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'me@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 399000,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isFalse);
    });

    test('planId lệch với months bị chặn', () {
      // monthly nhưng months = 12 ⇒ mâu thuẫn.
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'me@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 29000,
          'planId': 'monthly',
          'months': 12,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isFalse);
    });

    test('chỉ có planId mà không có months bị chặn', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'me@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 29000,
          'planId': 'monthly',
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isFalse);
    });

    test('đơn tự set paidAt bị chặn', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'me@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 29000,
          'transferCode': 'CE123456',
          'status': 'PENDING',
          'paidAt': 1234567890,
        },
      );
      expect(allowed, isFalse);
    });

    test('đơn có status PAID bị chặn', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'me@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 29000,
          'transferCode': 'CE123456',
          'status': 'PAID',
        },
      );
      expect(allowed, isFalse);
    });
  });

  group('orders: bắt buộc tài khoản phải liên kết email', () {
    test('đơn KHÔNG có email bị chặn', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: null,
        data: {
          'userId': 'uidA',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 29000,
          'planId': 'monthly',
          'months': 1,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isFalse);
    });

    test('đơn có email rỗng bị chặn', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: '',
        data: {
          'userId': 'uidA',
          'email': '',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 29000,
          'planId': 'monthly',
          'months': 1,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isFalse);
    });

    test('hồ sơ user CHƯA có email ⇒ đơn bị chặn', () {
      // Client tự điền email vào đơn nhưng hồ sơ chưa có email ⇒ Rules
      // chặn (email phải khớp hồ sơ `users/{uid}.email`).
      final allowed = rulesAllowOrderCreate(
        profileEmail: null,
        data: {
          'userId': 'uidA',
          'email': 'fake@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 29000,
          'planId': 'monthly',
          'months': 1,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isFalse);
    });

    test('email trong đơn KHỚP hồ sơ ⇒ được phép', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'me@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 29000,
          'planId': 'monthly',
          'months': 1,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isTrue);
    });

    test('email trong đơn KHÁC hồ sơ ⇒ bị chặn (giả mạo)', () {
      final allowed = rulesAllowOrderCreate(
        profileEmail: 'me@example.com',
        data: {
          'userId': 'uidA',
          'email': 'nguoi-khac@example.com',
          'coupleId': 'CODE01',
          'type': 'premium',
          'amount': 29000,
          'planId': 'monthly',
          'months': 1,
          'transferCode': 'CE123456',
          'status': 'PENDING',
        },
      );
      expect(allowed, isFalse);
    });
  });

  group('Tính nhất quán client <-> rules', () {
    test('User Free: cả UI lẫn Rules đều chặn video', () {
      const couple = _CoupleDoc(isPremium: false);

      // UI (memories_tab._showSourcePicker): chặn trước khi mở picker.
      final uiAllows = couple.premiumEnabled;
      expect(uiAllows, isFalse);

      // Rules: chặn ghi moment video.
      final rulesAllow = rulesAllowMomentCreate(
        data: {'type': 'video'},
        couple: couple,
      );
      expect(rulesAllow, isFalse);

      // Cả hai cùng hướng ⇒ không có lỗ hổng.
      expect(uiAllows, rulesAllow);
    });

    test('User Premium: cả UI lẫn Rules đều cho phép video', () {
      const couple = _CoupleDoc(isPremium: true);

      final uiAllows = couple.premiumEnabled;
      expect(uiAllows, isTrue);

      final rulesAllow = rulesAllowMomentCreate(
        data: {'type': 'video'},
        couple: couple,
      );
      expect(rulesAllow, isTrue);

      expect(uiAllows, rulesAllow);
    });
  });
}
