// ============================================================
// premium_status_test.dart — Test cho logic trạng thái Premium.
//
// Cover:
//   • hasActivePremium / isExpired / daysRemaining / isExpiringSoon.
//   • Tính nhất quán giữa CoupleData (nguồn sự thật) và PremiumStatus.
//   • PremiumStatus.fromCouple dùng chung đúng 1 logic.
//   • Lọc lịch sử đơn hàng theo user hiện tại.
// ============================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/models/couple_model.dart';
import 'package:mate_couple_app/models/premium_policy.dart';
import 'package:mate_couple_app/services/payment_service.dart';
import 'package:mate_couple_app/services/premium_service.dart';

/// Tạo `CoupleData` tối thiểu để test logic Premium.
CoupleData buildCouple({
  bool isPremium = false,
  DateTime? activatedAt,
  DateTime? expiresAt,
}) {
  return CoupleData(
    code: 'TEST01',
    startDate: DateTime(2026, 1, 1),
    user1: const UserInfo(name: 'A'),
    user2: const UserInfo(name: 'B'),
    pet: const PetState(),
    isPremium: isPremium,
    premiumActivatedAt: activatedAt,
    premiumExpiresAt: expiresAt,
  );
}

/// Tạo `OrderModel` giả cho test lịch sử thanh toán.
OrderModel buildOrder({
  required String orderId,
  required String userId,
  String coupleId = 'TEST01',
  int amount = 29000,
  String status = 'PAID',
  DateTime? createdAt,
  DateTime? paidAt,
  String? transactionId,
  int? paidAmount,
  String transferCode = 'CE123456',
}) {
  return OrderModel(
    orderId: orderId,
    userId: userId,
    coupleId: coupleId,
    type: 'premium',
    amount: amount,
    transferCode: transferCode,
    status: status,
    createdAt: createdAt ?? DateTime(2026, 12, 1),
    paidAt: paidAt,
    transactionId: transactionId,
    paidAmount: paidAmount,
  );
}

void main() {
  final now = DateTime.now();
  final future = now.add(const Duration(days: 30));
  final past = now.subtract(const Duration(days: 30));

  group('CoupleData.hasActivePremium — nguồn sự thật duy nhất', () {
    test('chưa bật Premium => false', () {
      expect(buildCouple(isPremium: false).hasActivePremium, isFalse);
    });

    test('đã bật + còn hạn => true', () {
      final couple = buildCouple(
        isPremium: true,
        activatedAt: now,
        expiresAt: future,
      );
      expect(couple.hasActivePremium, isTrue);
    });

    test('đã bật + không có ngày hết hạn (bật thủ công) => true', () {
      final couple = buildCouple(isPremium: true, activatedAt: now);
      expect(couple.hasActivePremium, isTrue);
    });

    test('đã bật + đã hết hạn => false', () {
      final couple = buildCouple(
        isPremium: true,
        activatedAt: past,
        expiresAt: past,
      );
      expect(couple.hasActivePremium, isFalse);
    });

    test('ngày hết hạn đúng bằng hiện tại => đã hết hạn', () {
      final couple = buildCouple(
        isPremium: true,
        activatedAt: past,
        expiresAt: now,
      );
      expect(couple.hasActivePremium, isFalse);
      expect(couple.isPremiumExpired, isTrue);
    });
  });

  group('CoupleData — isPremiumExpired / daysRemaining / expiringSoon', () {
    test('chưa bật thì không coi là hết hạn', () {
      final couple = buildCouple(isPremium: false, expiresAt: past);
      expect(couple.isPremiumExpired, isFalse);
    });

    test('đã bật và hết hạn => isPremiumExpired true', () {
      final couple = buildCouple(isPremium: true, expiresAt: past);
      expect(couple.isPremiumExpired, isTrue);
    });

    test('daysRemaining = 0 khi đã hết hạn', () {
      final couple = buildCouple(isPremium: true, expiresAt: past);
      expect(couple.premiumDaysRemaining, 0);
    });

    test('daysRemaining = null khi không có ngày hết hạn', () {
      final couple = buildCouple(isPremium: true);
      expect(couple.premiumDaysRemaining, isNull);
    });

    test('daysRemaining xấp xỉ số ngày còn lại', () {
      final couple = buildCouple(
        isPremium: true,
        expiresAt: now.add(const Duration(days: 30)),
      );
      expect(couple.premiumDaysRemaining, 29);
    });

    test('sắp hết hạn khi còn <= 7 ngày', () {
      final couple = buildCouple(
        isPremium: true,
        expiresAt: now.add(const Duration(days: 3)),
      );
      expect(couple.isPremiumExpiringSoon, isTrue);
    });

    test('không sắp hết hạn khi còn nhiều ngày', () {
      final couple = buildCouple(
        isPremium: true,
        expiresAt: now.add(const Duration(days: 30)),
      );
      expect(couple.isPremiumExpiringSoon, isFalse);
    });

    test('không sắp hết hạn khi chưa bật', () {
      final couple = buildCouple(isPremium: false, expiresAt: past);
      expect(couple.isPremiumExpiringSoon, isFalse);
    });
  });

  group('PremiumStatus — delegate đúng logic của CoupleData', () {
    test('hasActivePremium khớp CoupleData (còn hạn)', () {
      final couple = buildCouple(
        isPremium: true,
        activatedAt: now,
        expiresAt: future,
      );
      final status = PremiumStatus.fromCouple(couple);
      expect(status.hasActivePremium, couple.hasActivePremium);
      expect(status.hasActivePremium, isTrue);
    });

    test('hasActivePremium khớp CoupleData (hết hạn)', () {
      final couple = buildCouple(
        isPremium: true,
        activatedAt: past,
        expiresAt: past,
      );
      final status = PremiumStatus.fromCouple(couple);
      expect(status.hasActivePremium, couple.hasActivePremium);
      expect(status.hasActivePremium, isFalse);
      expect(status.isExpired, isTrue);
    });

    test('hasActivePremium khớp CoupleData (bật thủ công)', () {
      final couple = buildCouple(isPremium: true);
      final status = PremiumStatus.fromCouple(couple);
      expect(status.hasActivePremium, isTrue);
      expect(status.isExpired, isFalse);
      expect(status.daysRemaining, isNull);
    });

    test('daysRemaining + isExpiringSoon khớp CoupleData', () {
      final couple = buildCouple(
        isPremium: true,
        expiresAt: now.add(const Duration(days: 2)),
      );
      final status = PremiumStatus.fromCouple(couple);
      expect(status.daysRemaining, couple.premiumDaysRemaining);
      expect(status.isExpiringSoon, couple.isPremiumExpiringSoon);
      expect(status.isExpiringSoon, isTrue);
    });

    test('fromCouple giữ nguyên field ngày tháng', () {
      final activated = DateTime(2026, 12, 2, 10, 30);
      final expires = DateTime(2027, 1, 1, 10, 30);
      final status = PremiumStatus.fromCouple(
        buildCouple(
          isPremium: true,
          activatedAt: activated,
          expiresAt: expires,
        ),
      );
      expect(status.isPremium, isTrue);
      expect(status.activatedAt, activated);
      expect(status.expiresAt, expires);
    });

    test('fromCouple giữ danh sách đơn hàng', () {
      final orders = [
        buildOrder(orderId: 'o1', userId: 'uid-me'),
      ];
      final status = PremiumStatus.fromCouple(
        buildCouple(isPremium: true),
        orders: orders,
      );
      expect(status.orders.length, 1);
      expect(status.paidOrders.length, 1);
    });
  });

  group('PremiumPolicy — policy dùng chung', () {
    test('hasActivePremium: chưa bật => false', () {
      expect(PremiumPolicy.hasActivePremium(false, future), isFalse);
    });

    test('hasActivePremium: bật + còn hạn => true', () {
      expect(PremiumPolicy.hasActivePremium(true, future), isTrue);
    });

    test('hasActivePremium: bật + không hạn => true', () {
      expect(PremiumPolicy.hasActivePremium(true, null), isTrue);
    });

    test('hasActivePremium: bật + hết hạn => false', () {
      expect(PremiumPolicy.hasActivePremium(true, past), isFalse);
    });

    test('isExpired: chưa bật => false', () {
      expect(PremiumPolicy.isExpired(false, past), isFalse);
    });

    test('isExpired: bật + hết hạn => true', () {
      expect(PremiumPolicy.isExpired(true, past), isTrue);
    });

    test('isExpired: bật + không hạn => false', () {
      expect(PremiumPolicy.isExpired(true, null), isFalse);
    });

    test('daysRemaining: null khi không hạn', () {
      expect(PremiumPolicy.daysRemaining(null), isNull);
    });

    test('daysRemaining: 0 khi hết hạn', () {
      expect(PremiumPolicy.daysRemaining(past), 0);
    });

    test('isExpiringSoon: ngưỡng 7 ngày', () {
      // 9 ngày → còn 8 ngày (inDays làm tròn xuống) ⇒ chưa sắp hết hạn.
      expect(
        PremiumPolicy.isExpiringSoon(
            true, now.add(const Duration(days: 9))),
        isFalse,
      );
      // 8 ngày → còn 7 ngày ⇒ sắp hết hạn.
      expect(
        PremiumPolicy.isExpiringSoon(
            true, now.add(const Duration(days: 8))),
        isTrue,
      );
    });

    test('isExpiringSoon: chưa bật => false', () {
      expect(
        PremiumPolicy.isExpiringSoon(false, now.add(const Duration(days: 1))),
        isFalse,
      );
    });

    test('CoupleData và PremiumStatus dùng CHUNG policy', () {
      // Cùng 1 bộ input ⇒ cùng 1 kết quả, không thể lệch.
      final cases = <List<DateTime?>>[
        [null],
        [future],
        [past],
      ];
      for (final c in cases) {
        final couple = buildCouple(isPremium: true, expiresAt: c.first);
        final status = PremiumStatus.fromCouple(couple);
        expect(status.hasActivePremium, couple.hasActivePremium);
        expect(status.isExpired, couple.isPremiumExpired);
        expect(status.daysRemaining, couple.premiumDaysRemaining);
        expect(status.isExpiringSoon, couple.isPremiumExpiringSoon);
      }
    });
  });

  group('PremiumStatus.copyWith', () {
    test('giữ nguyên field không bị override', () {
      final status = PremiumStatus(
        isPremium: true,
        activatedAt: now,
        expiresAt: future,
        orders: [buildOrder(orderId: 'o1', userId: 'uid-me')],
      );
      final copy = status.copyWith(isPremium: false);
      expect(copy.isPremium, isFalse);
      expect(copy.activatedAt, now);
      expect(copy.expiresAt, future);
      expect(copy.orders.length, 1);
    });

    test('clearError xóa lỗi', () {
      const status = PremiumStatus(error: 'lỗi mạng');
      expect(status.error, isNotNull);
      expect(status.copyWith(clearError: true).error, isNull);
    });
  });

  group('PremiumStatus — phân loại đơn hàng', () {
    test('paidOrders chỉ gồm đơn PAID', () {
      final status = PremiumStatus(
        orders: [
          buildOrder(orderId: 'o1', userId: 'u', status: 'PAID'),
          buildOrder(orderId: 'o2', userId: 'u', status: 'PENDING'),
          buildOrder(orderId: 'o3', userId: 'u', status: 'CANCELLED'),
        ],
      );
      expect(status.paidOrders.length, 1);
      expect(status.paidOrders.first.orderId, 'o1');
      expect(status.pendingOrders.length, 1);
      expect(status.pendingOrders.first.orderId, 'o2');
    });
  });

  group('PaymentService.onlyOwnedBy — chỉ hiện giao dịch của chính mình', () {
    test('loại bỏ đơn của user khác', () {
      final orders = [
        buildOrder(orderId: 'o1', userId: 'uid-me'),
        buildOrder(orderId: 'o2', userId: 'uid-khac'),
        buildOrder(orderId: 'o3', userId: 'uid-me'),
      ];
      final filtered = PaymentService.onlyOwnedBy(orders, 'uid-me');
      expect(filtered.length, 2);
      expect(
        filtered.every((o) => o.userId == 'uid-me'),
        isTrue,
      );
    });

    test('uid null => không hiện đơn nào', () {
      final orders = [buildOrder(orderId: 'o1', userId: 'uid-me')];
      expect(PaymentService.onlyOwnedBy(orders, null), isEmpty);
    });

    test('uid rỗng => không hiện đơn nào', () {
      final orders = [buildOrder(orderId: 'o1', userId: 'uid-me')];
      expect(PaymentService.onlyOwnedBy(orders, ''), isEmpty);
    });

    test('không có đơn nào thuộc user => rỗng', () {
      final orders = [buildOrder(orderId: 'o1', userId: 'uid-khac')];
      expect(PaymentService.onlyOwnedBy(orders, 'uid-me'), isEmpty);
    });
  });
}
