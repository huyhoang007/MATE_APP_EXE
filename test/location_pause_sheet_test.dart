// ============================================================
// location_pause_sheet_test.dart - Widget test cho UI tam dung
// chia se vi tri.
//
// Cover:
//   - Bottom sheet hien 3 lua chon: 15 phut / 1 gio / Den khi bat lai.
//   - Chon 1 lua chon -> tra ve PauseOption tuong ung.
//   - Bam "Huy" -> tra ve null.
//   - formatDuration format dung tieng Viet.
//   - Countdown banner khi dang tam dung.
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/widgets/location_pause_sheet.dart';

void main() {
  // Pump 1 widget sheet trong MaterialApp.
  Future<void> pumpSheet(
    WidgetTester tester, {
    bool isPaused = false,
    Duration? remaining,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => LocationPauseSheet.show(
                context,
                isPaused: isPaused,
                remaining: remaining,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
  }


  /// Cuon mot widget vao vung nhin truoc khi tap (trong sheet co scroll).
  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
  }

  group('LocationPauseSheet - hien thi', () {
    testWidgets('hien du 3 lua chon tam dung', (tester) async {
      await pumpSheet(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Tạm dừng chia sẻ vị trí'), findsOneWidget);
      expect(find.text('15 phút'), findsOneWidget);
      expect(find.text('1 giờ'), findsOneWidget);

      // Lựa chọn thứ 3 nằm dưới cùng → cần cuộn.
      await scrollTo(tester, find.text('Đến khi bật lại'));
      expect(find.text('Đến khi bật lại'), findsOneWidget);
    });

    testWidgets('mo ta lua chon co mo ta', (tester) async {
      await pumpSheet(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(
        find.text('Tạm dừng trong 15 phút, sau đó tự động bật lại.'),
        findsOneWidget,
      );

      await scrollTo(
        tester,
        find.text('Tạm dừng cho tới khi bạn chủ động bật lại chia sẻ.'),
      );
      expect(
        find.text('Tạm dừng cho tới khi bạn chủ động bật lại chia sẻ.'),
        findsOneWidget,
      );
    });

    testWidgets('co nut Huy', (tester) async {
      await pumpSheet(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Huỷ'), findsOneWidget);
    });
  });

  group('LocationPauseSheet - chon lua chon', () {
    testWidgets('chon 15 phút tra ve duration 15 phut', (tester) async {
      PauseOption? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await LocationPauseSheet.show(context);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('15 phút'));
      await tester.tap(find.text('15 phút'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.duration, const Duration(minutes: 15));
      expect(result!.label, '15 phút');
    });

    testWidgets('chon 1 gio tra ve duration 1 gio', (tester) async {
      PauseOption? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await LocationPauseSheet.show(context);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('1 giờ'));
      await tester.tap(find.text('1 giờ'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.duration, const Duration(hours: 1));
    });

    testWidgets('chon "Den khi bat lai" tra ve duration null', (tester) async {
      PauseOption? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await LocationPauseSheet.show(context);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Đến khi bật lại'));
      await tester.tap(find.text('Đến khi bật lại'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      // null = tam dung cho toi khi nguoi dung bat lai thu cong.
      expect(result!.duration, isNull);
    });

    testWidgets('bam Huy tra ve null', (tester) async {
      PauseOption? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await LocationPauseSheet.show(context);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();

      expect(result, isNull);
    });
  });

  group('LocationPauseSheet - dem nguoc', () {
    testWidgets('hien countdown khi dang tam dung co han', (tester) async {
      await pumpSheet(
        tester,
        isPaused: true,
        remaining: const Duration(minutes: 14, seconds: 30),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Đang tạm dừng — còn'), findsOneWidget);
    });

    testWidgets('khong hien countdown khi khong tam dung', (tester) async {
      await pumpSheet(tester);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Đang tạm dừng — còn'), findsNothing);
    });
  });

  group('formatDuration', () {
    test('format phut', () {
      expect(formatDuration(const Duration(minutes: 15)), '15 phút');
    });

    test('format gio', () {
      expect(formatDuration(const Duration(hours: 1)), '1 giờ');
    });

    test('format gio + phut', () {
      expect(
        formatDuration(const Duration(hours: 1, minutes: 30)),
        '1 giờ 30 phút',
      );
    });

    test('format phut + giay', () {
      expect(
        formatDuration(const Duration(minutes: 2, seconds: 5)),
        '2 phút 5 giây',
      );
    });

    test('format chi giay', () {
      expect(formatDuration(const Duration(seconds: 42)), '42 giây');
    });

    test('format 0 -> 0 giay', () {
      expect(formatDuration(Duration.zero), '0 giây');
    });
  });
}
