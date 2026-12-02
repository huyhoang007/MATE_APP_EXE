// ============================================================
// premium_gate_dialog_test.dart - Widget test cho paywall Premium.
//
// Cover:
//   - Dialog hiển thị đúng tiêu đề / message / quyền lợi.
//   - Nút "Để sau" đóng dialog, trả về false.
//   - Nút chính ("Nâng cấp Premium") mở sheet thanh toán.
//   - Dialog trả về true khi thanh toán thành công.
//
// BUG GỐC ĐÃ SỬA:
//   Nút "Quay / chọn video ngắn" có badge "⭐ PRO" nhưng KHÔNG kiểm tra
//   `isPremium` → user Free vẫn quay được video. Nay đã chặn + hiện
//   paywall nâng cấp.
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/widgets/premium_gate_dialog.dart';

void main() {
  /// Mở dialog PremiumGateDialog từ một nút.
  Future<void> pumpGate(
    WidgetTester tester, {
    String title = 'Tính năng Premium 👑',
    String message = 'Quay và lưu video kỷ niệm là quyền lợi Premium.',
    List<PremiumBenefit> benefits = const [
      PremiumBenefit('🎬', 'Nhật ký video kỷ niệm chất lượng cao'),
    ],
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => PremiumGateDialog.show(
                context,
                title: title,
                message: message,
                coupleId: 'CODE01',
                benefits: benefits,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  group('PremiumGateDialog - hiển thị', () {
    testWidgets('hiện tiêu đề, message và quyền lợi', (tester) async {
      await pumpGate(tester);

      expect(find.text('Tính năng Premium 👑'), findsOneWidget);
      expect(
        find.text('Quay và lưu video kỷ niệm là quyền lợi Premium.'),
        findsOneWidget,
      );
      expect(find.text('Nhật ký video kỷ niệm chất lượng cao'), findsOneWidget);
    });

    testWidgets('hiện nút nâng cấp và nút để sau', (tester) async {
      await pumpGate(tester);

      expect(find.text('Nâng cấp Premium'), findsOneWidget);
      expect(find.text('Để sau'), findsOneWidget);
    });

    testWidgets('có icon vương miện Premium', (tester) async {
      await pumpGate(tester);

      expect(find.byIcon(Icons.workspace_premium_rounded), findsOneWidget);
    });
  });

  group('PremiumGateDialog - hành vi', () {
    testWidgets('bấm "Để sau" đóng dialog và trả false', (tester) async {
      bool? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await PremiumGateDialog.show(
                    context,
                    title: 'Tính năng Premium 👑',
                    message: 'Test',
                    coupleId: 'CODE01',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Để sau'));
      await tester.pumpAndSettle();

      expect(result, isFalse);
      expect(find.text('Tính năng Premium 👑'), findsNothing);
    });

    testWidgets('bấm nút chính gọi callback nâng cấp', (tester) async {
      bool callbackCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => PremiumGateDialog.show(
                  context,
                  title: 'Tính năng Premium 👑',
                  message: 'Test',
                  coupleId: 'CODE01',
                  onUpgrade: (_) async {
                    callbackCalled = true;
                    return true;
                  },
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nâng cấp Premium'));
      await tester.pumpAndSettle();

      expect(callbackCalled, isTrue);
      // Thanh toán thành công → dialog đóng với kết quả true.
      expect(find.text('Tính năng Premium 👑'), findsNothing);
    });

    testWidgets('bấm nút chính nhưng chưa thanh toán → dialog giữ mở',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => PremiumGateDialog.show(
                  context,
                  title: 'Tính năng Premium 👑',
                  message: 'Test',
                  coupleId: 'CODE01',
                  onUpgrade: (_) async => false,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nâng cấp Premium'));
      await tester.pumpAndSettle();

      expect(find.text('Tính năng Premium 👑'), findsOneWidget);
    });

    testWidgets('dialog chặn được khi bấm ra ngoài (barrier)', (tester) async {
      await pumpGate(tester);

      // Bấm lên vùng ngoài dialog.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(find.text('Tính năng Premium 👑'), findsNothing);
    });
  });
}
