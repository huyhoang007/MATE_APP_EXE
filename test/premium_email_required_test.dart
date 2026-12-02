// ============================================================
// premium_email_required_test.dart — Widget test cho luồng chặn mua
// Premium khi tài khoản CHƯA liên kết email.
//
// YÊU CẦU: "Một tài khoản mua Premium thì phải liên kết tài khoản email.
// Nếu tài khoản chưa liên kết email thì hiển thị thông báo là tài khoản
// chưa đăng ký email."
//
// Test:
//   1. Chưa liên kết email → bấm "Thanh toán Premium" → hiện dialog
//      "Tài khoản chưa đăng ký email", KHÔNG mở sheet QR.
//   2. Đã liên kết email → bấm "Thanh toán Premium" → KHÔNG hiện dialog
//      chặn (đi tiếp vào luồng QR).
//
// Test KHÔNG cần Firebase: dùng seam `emailResolver` của
// [PremiumPurchaseGate].
// ============================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/screens/settings/premium_management_screen.dart';
import 'package:mate_couple_app/services/premium_service.dart';
import 'package:mate_couple_app/widgets/premium_purchase_gate.dart';

/// Override email resolver của gate trong suốt test.
class _EmailOverride {
  static String? email;

  static void reset() => email = null;
}

void main() {
  setUp(() {
    _EmailOverride.reset();
    // Mặc định: KHÔNG có email ⇒ bị chặn.
    PremiumPurchaseGate.defaultEmailResolver = () => _EmailOverride.email;
  });

  tearDown(() {
    _EmailOverride.reset();
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PremiumManagementScreen(
          coupleId: 'TEST01',
          statusLoader: (_) async => const PremiumStatus(isPremium: false),
          statusWatcher: (_) => const Stream<PremiumStatus>.empty(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Bấm nút "Thanh toán Premium" (nằm cuối màn hình ⇒ phải scroll tới).
  Future<void> tapPayButton(WidgetTester tester) async {
    final button = find.text('💳 Thanh toán Premium');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  group('Chưa liên kết email → bị chặn', () {
    testWidgets('bấm "Thanh toán Premium" → hiện thông báo chưa đăng ký email',
        (tester) async {
      _EmailOverride.email = null;
      await pumpScreen(tester);

      expect(find.text('💳 Thanh toán Premium'), findsOneWidget);

      await tapPayButton(tester);

      // Hiện dialog thông báo.
      expect(find.text('Tài khoản chưa đăng ký email'), findsOneWidget);
      expect(find.textContaining('chưa đăng ký email'), findsWidgets);
      // Có nút liên kết email.
      expect(find.text('Liên kết email ngay'), findsOneWidget);
      expect(find.text('Để sau'), findsOneWidget);
    });

    testWidgets('KHÔNG mở sheet thanh toán QR khi bị chặn', (tester) async {
      _EmailOverride.email = null;
      await pumpScreen(tester);

      await tapPayButton(tester);

      // Sheet QR chưa mở (không có mã đơn / nút trả tiền của SePay).
      expect(find.text('Đang tạo mã thanh toán...'), findsNothing);
      expect(find.text('Mã GD:'), findsNothing);
    });

    testWidgets('bấm "Để sau" → đóng dialog, vẫn ở màn hình mua',
        (tester) async {
      _EmailOverride.email = null;
      await pumpScreen(tester);

      await tapPayButton(tester);
      expect(find.text('Tài khoản chưa đăng ký email'), findsOneWidget);

      await tester.tap(find.text('Để sau'));
      await tester.pumpAndSettle();

      expect(find.text('Tài khoản chưa đăng ký email'), findsNothing);
      expect(find.text('💳 Thanh toán Premium'), findsOneWidget);
    });
  });

  group('Đã liên kết email → KHÔNG bị chặn', () {
    testWidgets('bấm "Thanh toán Premium" → không hiện dialog chặn',
        (tester) async {
      _EmailOverride.email = 'me@example.com';
      await pumpScreen(tester);

      await tapPayButton(tester);

      // KHÔNG hiện dialog chặn.
      expect(find.text('Tài khoản chưa đăng ký email'), findsNothing);
      expect(find.text('Liên kết email ngay'), findsNothing);
    });
  });
}
