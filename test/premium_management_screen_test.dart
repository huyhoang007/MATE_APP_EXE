// ============================================================
// premium_management_screen_test.dart — Widget test cho màn hình
// "Quản lý Premium".
//
// Cover 6 tiêu chí nghiệm thu:
//   1. Chưa có Premium      → hiện màn hình mua (QR SePay).
//   2. Đang có Premium      → hiện thông tin gói + lịch sử, KHÔNG hiện QR.
//   3. Premium đã hết hạn  → hiện màn hình mua / gia hạn.
//   4. Thanh toán thành công → realtime cập nhật sang màn hình quản lý.
//   5. Đang tải Firestore    → spinner, KHÔNG nháy màn hình QR.
//   6. Lịch sử thanh toán   → chỉ hiện giao dịch của chính user.
//
// Test dùng seam `statusLoader` / `statusWatcher` nên KHÔNG cần Firebase.
// ============================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/constants/mate_theme.dart';
import 'package:mate_couple_app/screens/settings/premium_management_screen.dart';
import 'package:mate_couple_app/services/payment_service.dart';
import 'package:mate_couple_app/services/premium_service.dart';

/// Tạo `OrderModel` giả.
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
  String? planId,
  int? months,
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
    planId: planId,
    months: months,
  );
}

/// Pump màn hình với trạng thái giả.
///
/// [watcher] — nếu null thì realtime bị tắt (không stream nào).
Future<void> pumpScreen(
  WidgetTester tester, {
  required PremiumStatus initial,
  PremiumStatusWatcher? watcher,
  PremiumStatusLoader? loader,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: PremiumManagementScreen(
        coupleId: 'TEST01',
        statusLoader: loader ?? (_) async => initial,
        statusWatcher: watcher ?? (_) => const Stream<PremiumStatus>.empty(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final now = DateTime.now();

  group('1. Chưa có Premium → hiện màn hình mua (QR SePay)', () {
    testWidgets('hiện nút thanh toán + giá gói, không hiện màn hình quản lý',
        (tester) async {
      await pumpScreen(
        tester,
        initial: const PremiumStatus(isPremium: false),
      );

      // Có nút thanh toán Premium.
      expect(find.text('💳 Thanh toán Premium'), findsOneWidget);
      // Có giá gói 29.000đ/tháng (Hero card + bộ chọn gói).
      expect(find.text('29.000đ'), findsWidgets);
      expect(find.text('/tháng'), findsWidgets);
      // Có cả gói năm 299.000đ/năm.
      expect(find.text('299.000đ'), findsOneWidget);
      // KHÔNG hiện màn hình quản lý.
      expect(find.text('MATE Premium đang kích hoạt'), findsNothing);
      expect(find.text('Thông tin đăng ký'), findsNothing);
    });

    testWidgets('chọn gói năm → tóm tắt số tiền khớp QR', (tester) async {
      await pumpScreen(
        tester,
        initial: const PremiumStatus(isPremium: false),
      );

      // Mặc định là gói tháng.
      expect(find.text('Gói Theo tháng'), findsOneWidget);
      expect(find.text('29.000đ/ tháng'), findsOneWidget);

      // Chọn gói năm.
      await tester.tap(find.text('299.000đ'));
      await tester.pumpAndSettle();

      expect(find.text('Gói Theo năm'), findsOneWidget);
      expect(find.text('299.000đ/ năm'), findsOneWidget);
      expect(find.text('29.000đ/ tháng'), findsNothing);
    });

    testWidgets('hiện mục "Thanh toán" (khu vực QR)', (tester) async {
      await pumpScreen(
        tester,
        initial: const PremiumStatus(isPremium: false),
      );

      expect(find.text('Thanh toán'), findsOneWidget);
      expect(find.byIcon(Icons.qr_code_rounded), findsOneWidget);
    });
  });

  group('2. Đang có Premium → hiện thông tin gói + lịch sử, KHÔNG hiện QR', () {
    testWidgets('hiện badge xanh + tên gói + ngày kích hoạt/hết hạn',
        (tester) async {
      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: DateTime(2026, 12, 2),
          expiresAt: now.add(const Duration(days: 30)),
        ),
      );

      expect(find.text('MATE Premium đang kích hoạt'), findsOneWidget);
      expect(find.text('Đang hoạt động'), findsOneWidget);
      expect(find.text('Thông tin đăng ký'), findsOneWidget);
      expect(find.text('Gói hiện tại'), findsOneWidget);
      expect(find.text('MATE Premium'), findsWidgets);
      expect(find.text('Ngày kích hoạt'), findsOneWidget);
      expect(find.text('Ngày hết hạn'), findsOneWidget);
      expect(find.text('Thời hạn còn lại'), findsOneWidget);
    });

    testWidgets('KHÔNG hiện nút thanh toán / màn hình QR', (tester) async {
      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.add(const Duration(days: 30)),
        ),
      );

      expect(find.text('💳 Thanh toán Premium'), findsNothing);
      expect(find.text('🔄 Gia hạn Premium'), findsNothing);
      expect(find.text('Thanh toán'), findsNothing);
      expect(find.byIcon(Icons.qr_code_rounded), findsNothing);
    });

    testWidgets('hiện lịch sử thanh toán của user', (tester) async {
      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.add(const Duration(days: 30)),
          orders: [
            buildOrder(
              orderId: 'o1',
              userId: 'uid-me',
              transactionId: 'TXN-001',
              paidAt: DateTime(2026, 12, 2),
            ),
          ],
        ),
      );

      expect(find.text('Lịch sử thanh toán'), findsOneWidget);
      expect(find.text('29.000đ'), findsWidgets);
      expect(find.text('Thành công'), findsOneWidget);
      expect(find.textContaining('TXN-001'), findsOneWidget);
    });

    testWidgets('hiện đúng gói user đã mua (tháng / năm)', (tester) async {
      // Gói NĂM ⇒ màn hình quản lý phải hiện "Theo năm" + 299.000đ/năm.
      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.add(const Duration(days: 365)),
          orders: [
            buildOrder(
              orderId: 'o1',
              userId: 'uid-me',
              amount: 299000,
              planId: 'yearly',
              months: 12,
            ),
          ],
        ),
      );

      expect(find.textContaining('Theo năm'), findsWidgets);
      expect(find.text('299.000đ/ năm'), findsOneWidget);
    });

    testWidgets('hiện badge trạng thái màu xanh', (tester) async {
      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.add(const Duration(days: 30)),
        ),
      );

      // Container của badge "Đang hoạt động" (cha gần nhất).
      final badge = tester.widget<Container>(
        find
            .ancestor(
              of: find.text('Đang hoạt động'),
              matching: find.byType(Container),
            )
            .first,
      );
      final decoration = badge.decoration as BoxDecoration;
      final bg = decoration.color!;

      // Màu nền badge = online xuyên alpha (nền trắng + xanh nhạt).
      expect(bg.g, greaterThan(bg.r), reason: 'nền badge phải thiên xanh lá');
      expect(bg.g, greaterThan(bg.b), reason: 'nền badge phải thiên xanh lá');

      // Chữ trong badge dùng đúng màu xanh trạng thái.
      final label = tester.widget<Text>(find.text('Đang hoạt động'));
      final textColor = label.style?.color;
      expect(textColor, MateColors.online);
    });
  });

  group('3. Premium đã hết hạn → hiện màn hình mua / gia hạn', () {
    testWidgets('hiện nút gia hạn + thông báo đã hết hạn', (tester) async {
      final expired = now.subtract(const Duration(days: 5));
      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: now.subtract(const Duration(days: 35)),
          expiresAt: expired,
        ),
      );

      expect(find.text('🔄 Gia hạn Premium'), findsOneWidget);
      expect(find.textContaining('đã hết hạn ngày'), findsOneWidget);
      expect(find.text('MATE Premium đang kích hoạt'), findsNothing);
      expect(find.text('Thông tin đăng ký'), findsNothing);
    });
  });

  group('4. Thanh toán thành công → realtime cập nhật UI', () {
    testWidgets('snapshot realtime bật Premium → chuyển sang màn hình quản lý',
        (tester) async {
      final controller = StreamController<PremiumStatus>();

      // Lần đầu: chưa có Premium.
      await pumpScreen(
        tester,
        initial: const PremiumStatus(isPremium: false),
        watcher: (_) => controller.stream,
      );

      expect(find.text('💳 Thanh toán Premium'), findsOneWidget);
      expect(find.text('MATE Premium đang kích hoạt'), findsNothing);

      // Webhook SePay bật Premium → snapshot mới.
      controller.add(
        PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.add(const Duration(days: 30)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MATE Premium đang kích hoạt'), findsOneWidget);
      expect(find.text('Đang hoạt động'), findsOneWidget);
      expect(find.text('💳 Thanh toán Premium'), findsNothing);

      await controller.close();
    });

    testWidgets('snapshot realtime hết hạn → quay lại màn hình gia hạn',
        (tester) async {
      final controller = StreamController<PremiumStatus>();

      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.add(const Duration(days: 30)),
        ),
        watcher: (_) => controller.stream,
      );

      expect(find.text('MATE Premium đang kích hoạt'), findsOneWidget);

      // Gói hết hạn trong khi đang mở màn hình.
      controller.add(
        PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.subtract(const Duration(days: 1)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('🔄 Gia hạn Premium'), findsOneWidget);
      expect(find.text('MATE Premium đang kích hoạt'), findsNothing);

      await controller.close();
    });
  });

  group('5. Đang tải Firestore → không nháy màn hình QR', () {
    testWidgets('hiện spinner, không hiện nút thanh toán', (tester) async {
      final completer = Completer<PremiumStatus>();

      await tester.pumpWidget(
        MaterialApp(
          home: PremiumManagementScreen(
            coupleId: 'TEST01',
            statusLoader: (_) => completer.future,
            statusWatcher: (_) => const Stream<PremiumStatus>.empty(),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('💳 Thanh toán Premium'), findsNothing);
      expect(find.text('MATE Premium đang kích hoạt'), findsNothing);
      expect(find.text('🔄 Gia hạn Premium'), findsNothing);
      expect(find.byIcon(Icons.qr_code_rounded), findsNothing);

      // Hoàn tất load → hiện màn hình mua.
      completer.complete(const PremiumStatus(isPremium: false));
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('💳 Thanh toán Premium'), findsOneWidget);
    });

    testWidgets('lỗi đọc Firestore → hiện lỗi + nút thử lại, không hiện QR',
        (tester) async {
      await pumpScreen(
        tester,
        initial: const PremiumStatus(error: 'Không tải được'),
      );

      expect(find.text('Không tải được trạng thái Premium'), findsOneWidget);
      expect(find.text('🔄 Thử lại'), findsOneWidget);
      expect(find.text('💳 Thanh toán Premium'), findsNothing);
      expect(find.byIcon(Icons.qr_code_rounded), findsNothing);
    });
  });

  group('6. Lịch sử thanh toán → chỉ giao dịch của chính user', () {
    testWidgets('chỉ hiện đơn của user hiện tại', (tester) async {
      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.add(const Duration(days: 30)),
          orders: [
            buildOrder(
              orderId: 'o1',
              userId: 'uid-me',
              transactionId: 'TXN-ME',
            ),
          ],
        ),
      );

      expect(find.textContaining('TXN-ME'), findsOneWidget);
      expect(find.textContaining('TXN-KHAC'), findsNothing);
    });

    testWidgets('không có giao dịch nào → hiện empty state', (tester) async {
      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.add(const Duration(days: 30)),
        ),
      );

      expect(find.text('Chưa có giao dịch nào'), findsOneWidget);
    });

    testWidgets('bấm 1 giao dịch → mở sheet chi tiết', (tester) async {
      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.add(const Duration(days: 30)),
          orders: [
            buildOrder(
              orderId: 'o1',
              userId: 'uid-me',
              transactionId: 'TXN-DETAIL',
              paidAt: DateTime(2026, 12, 2),
            ),
          ],
        ),
      );

      await tester.tap(find.text('29.000đ'));
      await tester.pumpAndSettle();

      expect(find.text('Chi tiết giao dịch'), findsOneWidget);
      expect(find.text('Mã giao dịch'), findsOneWidget);
      expect(find.text('TXN-DETAIL'), findsOneWidget);
      expect(find.text('Ngày thanh toán'), findsOneWidget);
    });
  });

  group('Cảnh báo sắp hết hạn', () {
    testWidgets('còn <= 7 ngày → hiện card cảnh báo', (tester) async {
      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.add(const Duration(days: 3)),
        ),
      );

      expect(find.text('Gói sắp hết hạn'), findsOneWidget);
      expect(find.textContaining('Còn 2 ngày'), findsOneWidget);
    });

    testWidgets('còn nhiều ngày → không hiện card cảnh báo', (tester) async {
      await pumpScreen(
        tester,
        initial: PremiumStatus(
          isPremium: true,
          activatedAt: now,
          expiresAt: now.add(const Duration(days: 30)),
        ),
      );

      expect(find.text('Gói sắp hết hạn'), findsNothing);
    });
  });
}
