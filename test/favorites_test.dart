// Widget test cho FavoriteToggleButton + FavoritesScreen:
//   - Nút "Lưu yêu thích" đổi trạng thái thị giác khi bấm (in đậm,
//     icon filled, nền hồng) → đúng yêu cầu "in đậm focus".
//   - Bấm lần 2 sẽ bỏ lưu.
//   - Màn hình "Xem lưu yêu thích" hiển thị danh sách và cho xóa/sửa.
//
// Các test này chạy với Firestore bị chặn (không seed) nên service
// fallback sang SharedPreferences — đủ để kiểm chứng UI.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mate_couple_app/constants/mate_theme.dart';
import 'package:mate_couple_app/screens/utilities/favorites_screen.dart';
import 'package:mate_couple_app/services/favorites_service.dart';
import 'package:mate_couple_app/widgets/favorite_toggle_button.dart';

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: child),
      ),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FavoritesService.instance.resetForTest();
  });

  testWidgets('nút Lưu yêu thích đổi sang trạng thái active khi bấm',
      (tester) async {
    await tester.pumpWidget(_wrap(
      const FavoriteToggleButton(
        placeId: 'p_test_1',
        name: 'Quán Cà Phê Hạnh Phúc',
        address: '123 Nguyễn Huệ',
        categoryId: 'eat',
        coupleId: 'COUPLE_TEST',
      ),
    ));
    await tester.pump();

    // Trạng thái ban đầu: chưa lưu → nhãn "Lưu yêu thích".
    expect(find.text('Lưu yêu thích'), findsOneWidget);
    expect(find.text('Đã lưu yêu thích'), findsNothing);

    // Bấm → chuyển sang "Đã lưu yêu thích".
    await tester.tap(find.text('Lưu yêu thích'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Đã lưu yêu thích'), findsOneWidget);
    expect(find.text('Lưu yêu thích'), findsNothing);
  });

  testWidgets('nút active dùng icon filled + chữ in đậm w900',
      (tester) async {
    await tester.pumpWidget(_wrap(
      const FavoriteToggleButton(
        placeId: 'p_test_2',
        name: 'Suối Tiên Theme Park',
        coupleId: 'COUPLE_TEST',
      ),
    ));
    await tester.pump();

    // Chưa lưu → icon outline.
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsNothing);

    await tester.tap(find.text('Lưu yêu thích'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Đã lưu → icon filled.
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border_rounded), findsNothing);

    // Chữ in đậm hơn (w900) khi active.
    final text = tester.widget<Text>(find.text('Đã lưu yêu thích'));
    final style = text.style!;
    expect(style.fontWeight, FontWeight.w900);
  });

  testWidgets('bấm lần 2 sẽ bỏ lưu (toggle)', (tester) async {
    await tester.pumpWidget(_wrap(
      const FavoriteToggleButton(
        placeId: 'p_test_3',
        name: 'CGV Vincom',
        coupleId: 'COUPLE_TEST',
      ),
    ));
    await tester.pump();

    await tester.tap(find.text('Lưu yêu thích'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Đã lưu yêu thích'), findsOneWidget);

    await tester.tap(find.text('Đã lưu yêu thích'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Lưu yêu thích'), findsOneWidget);
    expect(find.text('Đã lưu yêu thích'), findsNothing);
  });

  testWidgets('bản compact hiển thị icon tròn', (tester) async {
    await tester.pumpWidget(_wrap(
      const Center(
        child: FavoriteToggleButton(
          placeId: 'p_test_4',
          name: 'Bảo tàng Mỹ thuật',
          coupleId: 'COUPLE_TEST',
          compact: true,
        ),
      ),
    ));
    await tester.pump();

    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.favorite_border_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
  });

  group('màn hình Xem lưu yêu thích', () {
    Future<void> pumpScreen(WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: FavoritesScreen(coupleId: 'COUPLE_TEST'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('hiện empty state khi chưa có yêu thích', (tester) async {
      await pumpScreen(tester);
      expect(find.text('Chưa có yêu thích nào'), findsOneWidget);
    });

    testWidgets('hiện danh sách sau khi lưu 1 địa điểm', (tester) async {
      await FavoritesService.instance.addFavorite(
        'COUPLE_TEST',
        FavoritePlace.fromRaw(
          placeId: 'p_list_1',
          name: 'Suối Tiên Theme Park',
          address: 'Quận 9, Hồ Chí Minh',
          categoryId: 'play',
        ),
      );

      await pumpScreen(tester);

      expect(find.text('Suối Tiên Theme Park'), findsOneWidget);
      expect(find.text('Quận 9, Hồ Chí Minh'), findsOneWidget);
      // Nhãn danh mục xuất hiện ở cả chip lọc và tag trên card.
      expect(find.text('Đi chơi'), findsWidgets);
      // Nút Sửa / Xóa luôn hiển thị.
      expect(find.text('Sửa'), findsOneWidget);
      expect(find.text('Xóa'), findsOneWidget);
    });

    testWidgets('bấm Xóa sẽ xoá khỏi danh sách', (tester) async {
      await FavoritesService.instance.addFavorite(
        'COUPLE_TEST',
        FavoritePlace.fromRaw(
          placeId: 'p_list_2',
          name: 'CGV Vincom',
          categoryId: 'movie',
        ),
      );
      await pumpScreen(tester);
      expect(find.text('CGV Vincom'), findsOneWidget);

      await tester.tap(find.text('Xóa'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Hộp thoại xác nhận.
      expect(find.text('Xóa yêu thích?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Xóa'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('CGV Vincom'), findsNothing);
      expect(find.text('Chưa có yêu thích nào'), findsOneWidget);
    });

    testWidgets('lọc theo danh mục', (tester) async {
      await FavoritesService.instance.addFavorite(
        'COUPLE_TEST',
        FavoritePlace.fromRaw(
          placeId: 'p_f_1',
          name: 'Quán Cà Phê',
          categoryId: 'eat',
        ),
      );
      await FavoritesService.instance.addFavorite(
        'COUPLE_TEST',
        FavoritePlace.fromRaw(
          placeId: 'p_f_2',
          name: 'Rạp phim',
          categoryId: 'movie',
        ),
      );
      await pumpScreen(tester);

      expect(find.text('Quán Cà Phê'), findsOneWidget);
      expect(find.text('Rạp phim'), findsOneWidget);

      // Bấm chip "Xem phim" → chỉ còn Rạp phim.
      await tester.tap(find.widgetWithText(GestureDetector, 'Xem phim').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Rạp phim'), findsOneWidget);
      expect(find.text('Quán Cà Phê'), findsNothing);
    });
  });
}
