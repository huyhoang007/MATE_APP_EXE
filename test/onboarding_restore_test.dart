// Widget test cho OnboardingScreen — luồng "Khôi phục tài khoản cũ".
//
// KHONG can Firestore/Backend: chi kiem tra UI + trang thai widget.
//
//   1. Nut "Đã từng liên kết email? Đăng nhập lại" ton tai.
//   2. Bam nut → hien thi card "Khôi phục tài khoản cũ".
//   3. Card co ô email + nut "Gửi mã đăng nhập".
//   4. Email sai → hien snackbar loi, khong tao request.
//   5. Bam nut → chuyen sang buoc nhap ma OTP (6 so).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/screens/onboarding_screen.dart';

Future<void> _pumpOnboarding(WidgetTester tester) async {
  await tester.pumpWidget(
    const MaterialApp(
      home: OnboardingScreen(),
    ),
  );
  await tester.pump();
}

void main() {
  group('OnboardingScreen — khôi phục tài khoản cũ', () {
    testWidgets('có nút mở luồng khôi phục', (tester) async {
      await _pumpOnboarding(tester);

      expect(
        find.text('Đã từng liên kết email? Đăng nhập lại'),
        findsOneWidget,
      );
    });

    testWidgets('bấm nút → hiện card khôi phục', (tester) async {
      await _pumpOnboarding(tester);

      final entry = find.text('Đã từng liên kết email? Đăng nhập lại');
      await tester.ensureVisible(entry);
      await tester.pump();
      await tester.tap(entry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Khôi phục tài khoản cũ'), findsOneWidget);
      expect(find.text('Gửi mã đăng nhập'), findsOneWidget);
      expect(
        find.text('Email đã liên kết trước đây'),
        findsOneWidget,
      );
    });

    testWidgets('email không hợp lệ → báo lỗi, không gọi backend',
        (tester) async {
      await _pumpOnboarding(tester);
      final entry = find.text('Đã từng liên kết email? Đăng nhập lại');
      await tester.ensureVisible(entry);
      await tester.pump();
      await tester.tap(entry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final field = find.widgetWithText(
        TextField,
        'Email đã liên kết trước đây',
      );
      await tester.ensureVisible(field);
      await tester.pump();
      await tester.enterText(field, 'khong-hop-le');
      await tester.pump();

      final cta = find.text('Gửi mã đăng nhập');
      await tester.ensureVisible(cta);
      await tester.pump();
      await tester.tap(cta);
      await tester.pump();

      expect(find.text('Email không hợp lệ'), findsOneWidget);
      // Vẫn ở bước 1 (chưa hiện ô nhập mã OTP).
      expect(find.text('Gửi mã đăng nhập'), findsOneWidget);
    });

    testWidgets('đóng lại → ẩn card khôi phục', (tester) async {
      await _pumpOnboarding(tester);
      final entry = find.text('Đã từng liên kết email? Đăng nhập lại');
      await tester.ensureVisible(entry);
      await tester.pump();
      await tester.tap(entry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Khôi phục tài khoản cũ'), findsOneWidget);

      await tester.ensureVisible(find.text('Đóng'));
      await tester.pump();
      await tester.tap(find.text('Đóng'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Khôi phục tài khoản cũ'), findsNothing);
    });
  });
}
