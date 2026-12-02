// ============================================================
// premium_purchase_policy_test.dart — Kiểm tra điều kiện mua Premium.
//
// YÊU CẦU: "Một tài khoản mua Premium thì phải liên kết tài khoản email.
// Nếu tài khoản chưa liên kết email thì hiển thị thông báo là tài khoản
// chưa đăng ký email."
//
// ============================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/models/premium_purchase_policy.dart';

void main() {
  group('checkPurchaseAllowed — chưa liên kết email thì bị chặn', () {
    test('email null → bị chặn', () {
      final result = checkPurchaseAllowed(linkedEmail: null);

      expect(result.check, PurchaseCheck.emailRequired);
      expect(result.isBlocked, isTrue);
      expect(result.isAllowed, isFalse);
    });

    test('email rỗng → bị chặn', () {
      final result = checkPurchaseAllowed(linkedEmail: '');

      expect(result.check, PurchaseCheck.emailRequired);
      expect(result.isBlocked, isTrue);
    });

    test('email chỉ khoảng trắng → bị chặn', () {
      final result = checkPurchaseAllowed(linkedEmail: '   ');

      expect(result.check, PurchaseCheck.emailRequired);
      expect(result.isBlocked, isTrue);
    });

    test('guest mode (offline) → bị chặn dù có email', () {
      final result = checkPurchaseAllowed(
        linkedEmail: 'me@example.com',
        isGuest: true,
      );

      expect(result.check, PurchaseCheck.emailRequired);
      expect(result.isBlocked, isTrue);
    });

    test('thông báo phải nói rõ "tài khoản chưa đăng ký email"', () {
      final result = checkPurchaseAllowed(linkedEmail: null);

      expect(result.title, 'Tài khoản chưa đăng ký email');
      expect(result.message, isNotNull);
      expect(result.message!.toLowerCase(), contains('chưa đăng ký email'));
    });
  });

  group('checkPurchaseAllowed — đã liên kết email thì được phép', () {
    test('email hợp lệ → được phép mua', () {
      final result = checkPurchaseAllowed(linkedEmail: 'me@example.com');

      expect(result.check, PurchaseCheck.allowed);
      expect(result.isAllowed, isTrue);
      expect(result.isBlocked, isFalse);
      expect(result.message, isNull);
    });

    test('email có khoảng trắng thừa vẫn hợp lệ', () {
      final result = checkPurchaseAllowed(linkedEmail: '  me@example.com  ');

      expect(result.isAllowed, isTrue);
    });
  });
}
