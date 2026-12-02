// ============================================================
// premium_expiry_math_test.dart — Test phép tính ngày hết hạn.
//
// MÔ PHỎNG ĐÚNG LOGIC trong `backend/sepay_webhook.js`:
//   • Gói tháng (1 tháng) và gói năm (12 tháng).
//   • Gia hạn: cộng dồn vào mốc hết hạn cũ nếu còn hạn.
//   • [QUAN TRỌNG] Ngày cuối tháng không được tràn sang tháng sau.
//
// Mục đích: backend là Node.js (không chạy được trong `flutter test`)
// ⇒ mô phỏng lại bằng Dart để chắc chắn logic ngày tháng đúng.
// ============================================================

import 'package:flutter_test/flutter_test.dart';

/// Hàm cộng `months` tháng vào [base], clamp ngày hợp lệ.
///
/// (Bản Dart của logic trong sepay_webhook.js)
DateTime addMonthsClamped(DateTime base, int months) {
  final targetMonth = base.month - 1 + months;
  final lastDayOfTarget = DateTime(base.year, targetMonth + 2, 0).day;
  final day = base.day < lastDayOfTarget ? base.day : lastDayOfTarget;
  return DateTime(
    base.year,
    targetMonth + 1,
    day,
    base.hour,
    base.minute,
    base.second,
  );
}

/// Mô phỏng đầy đủ: tính `premiumExpiresAt` khi webhook bật/gia hạn.
///
/// [currentExpiresAt] — mốc hết hạn hiện tại (null = chưa có Premium).
DateTime computeExpiry({
  required DateTime now,
  required int months,
  DateTime? currentExpiresAt,
}) {
  final base = (currentExpiresAt != null && currentExpiresAt.isAfter(now))
      ? currentExpiresAt
      : now;
  return addMonthsClamped(base, months);
}

void main() {
  group('Gói theo tháng (1 tháng)', () {
    test('từ 15/12 → 15/01', () {
      final r = computeExpiry(
        now: DateTime(2026, 12, 15),
        months: 1,
      );
      expect(r, DateTime(2027, 1, 15));
    });

    test('giữ đúng giờ/phút/giây', () {
      final now = DateTime(2026, 12, 15, 10, 30, 45);
      final r = computeExpiry(now: now, months: 1);
      expect(r.hour, 10);
      expect(r.minute, 30);
      expect(r.second, 45);
    });
  });

  group('Gói theo năm (12 tháng)', () {
    test('từ 02/12/2026 → 02/12/2027', () {
      final r = computeExpiry(
        now: DateTime(2026, 12, 2),
        months: 12,
      );
      expect(r, DateTime(2027, 12, 2));
    });
  });

  group('Ngày cuối tháng — KHÔNG được tràn sang tháng sau', () {
    test('31/01 + 1 tháng → 28/02 (năm thường)', () {
      final r = computeExpiry(
        now: DateTime(2027, 1, 31),
        months: 1,
      );
      expect(r.month, 2);
      expect(r.day, 28);
    });

    test('31/01 + 1 tháng → 29/02 (năm nhuận)', () {
      final r = computeExpiry(
        now: DateTime(2028, 1, 31),
        months: 1,
      );
      expect(r.month, 2);
      expect(r.day, 29);
    });

    test('30/04 + 1 tháng → 30/05', () {
      final r = computeExpiry(
        now: DateTime(2027, 4, 30),
        months: 1,
      );
      expect(r.month, 5);
      expect(r.day, 30);
    });

    test('31/12 + 1 tháng → 31/01 năm sau', () {
      final r = computeExpiry(
        now: DateTime(2026, 12, 31),
        months: 1,
      );
      expect(r.month, 1);
      expect(r.year, 2027);
      expect(r.day, 31);
    });
  });

  group('Gia hạn — cộng dồn vào mốc cũ', () {
    test('còn hạn → cộng thêm vào mốc hết hạn cũ', () {
      final now = DateTime(2026, 12, 2);
      final current = DateTime(2027, 1, 1); // còn 30 ngày
      final r = computeExpiry(
        now: now,
        months: 1,
        currentExpiresAt: current,
      );
      // 01/01/2027 + 1 tháng = 01/02/2027 (KHÔNG phải 02/01/2027).
      expect(r, DateTime(2027, 2, 1));
    });

    test('đã hết hạn → tính lại từ hôm nay', () {
      final now = DateTime(2026, 12, 2);
      final current = DateTime(2026, 11, 1); // đã hết hạn
      final r = computeExpiry(
        now: now,
        months: 1,
        currentExpiresAt: current,
      );
      expect(r, DateTime(2027, 1, 2));
    });

    test('gia hạn gói năm → cộng 12 tháng', () {
      final now = DateTime(2026, 12, 2);
      final current = DateTime(2027, 12, 2);
      final r = computeExpiry(
        now: now,
        months: 12,
        currentExpiresAt: current,
      );
      expect(r, DateTime(2028, 12, 2));
    });
  });

  group('Thời hạn luôn ở tương lai', () {
    test('gói tháng → hết hạn sau hôm nay', () {
      final now = DateTime(2026, 12, 2);
      final r = computeExpiry(now: now, months: 1);
      expect(r.isAfter(now), isTrue);
    });

    test('gói năm → hết hạn sau hôm nay', () {
      final now = DateTime(2026, 12, 2);
      final r = computeExpiry(now: now, months: 12);
      expect(r.isAfter(now), isTrue);
    });
  });
}
