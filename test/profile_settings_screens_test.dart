// ============================================================
// profile_settings_screens_test.dart — Widget test cho 3 màn hình
// Settings mới (Thông tin cá nhân / Thông tin cặp đôi / Quản lý kết nối).
//
// Cover:
//   • Mỗi màn hình có nút back + tiêu đề đúng.
//   • Thông tin cá nhân: hiện field, validate tên rỗng.
//   • Thông tin cặp đôi: hiện tên 2 người, ngày bắt đầu, số ngày.
//   • Quản lý kết nối: chưa ghép đôi → hiện ô nhập mã + nút tạo mã.
//   • Quản lý kết nối: đã ghép đôi → hiện nút huỷ kết nối.
//
// LƯU Ý: Các màn hình này đọc Firestore qua StreamBuilder ở một số chỗ,
// nhưng 3 màn hình này nhận `coupleData` / `member` qua constructor
// ⇒ không cần Firebase trong test.
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/models/couple_model.dart';
import 'package:mate_couple_app/screens/settings/couple_information_screen.dart';
import 'package:mate_couple_app/screens/settings/personal_information_screen.dart';
import 'package:mate_couple_app/screens/settings/connection_management_screen.dart';

/// Dựng `CoupleData` từ map — không cần Firestore.
///
/// [LÝ DO] `DocumentSnapshot` là sealed class ⇒ không implement được
/// trong test. Ta dựng trực tiếp từ map giống shape Firestore.
CoupleData buildCouple({bool paired = true}) {
  final members = <String, UserInfo>{
    'uidA': const UserInfo(
      name: 'Minh Anh',
      uid: 'uidA',
      status: 'Hạnh phúc',
    ),
    'uidB': const UserInfo(name: 'Bảo Châu', uid: 'uidB'),
  };

  return CoupleData(
    code: 'CODE01',
    startDate: DateTime(2023, 3, 22),
    user1: members['uidA']!,
    user2: members['uidB']!,
    pet: const PetState(),
    members: members,
    currentUid: 'uidA',
    coupleNote: 'Ghi chú chung',
    connectedAt: DateTime(2023, 3, 22),
    status: paired ? 'paired' : 'waiting',
  );
}

/// Pump màn hình với viewport CAO để toàn bộ nội dung trong ListView
/// hiển thị được (tránh phải scroll trong từng test).
Future<void> pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(430, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    MaterialApp(
      home: screen,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('PersonalInformationScreen', () {
    testWidgets('hiện tiêu đề + nút back + các field', (tester) async {
      await pump(
        tester,
        const PersonalInformationScreen(
          coupleId: 'CODE01',
          currentUserId: 'uidA',
        ),
      );

      expect(find.text('Thông tin cá nhân'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsOneWidget);
      expect(find.text('Tên hiển thị'), findsOneWidget);
      expect(find.text('Trạng thái'), findsOneWidget);
      expect(find.text('Giới thiệu bản thân'), findsOneWidget);
      expect(find.text('Lưu thay đổi'), findsOneWidget);
      expect(find.text('Huỷ'), findsOneWidget);
    });

    testWidgets('hiện giá trị hiện tại của user', (tester) async {
      final member = const UserInfo(
        name: 'Minh Anh',
        uid: 'uidA',
        status: 'Đang hạnh phúc',
        bio: 'Yêu em',
      );
      await pump(
        tester,
        PersonalInformationScreen(
          coupleId: 'CODE01',
          currentUserId: 'uidA',
          member: member,
        ),
      );

      expect(find.text('Minh Anh'), findsWidgets);
      expect(find.text('Đang hạnh phúc'), findsOneWidget);
      expect(find.text('Yêu em'), findsOneWidget);
    });

    testWidgets('validate — tên rỗng bị chặn khi bấm Lưu', (tester) async {
      await pump(
        tester,
        const PersonalInformationScreen(
          coupleId: 'CODE01',
          currentUserId: 'uidA',
        ),
      );

      // Xoá tên.
      await tester.enterText(find.byType(TextFormField).first, '');
      await tester.tap(find.text('Lưu thay đổi'));
      await tester.pumpAndSettle();

      expect(
        find.text('Tên hiển thị không được để trống'),
        findsOneWidget,
      );
    });
  });

  group('CoupleInformationScreen', () {
    testWidgets('đã ghép đôi: hiện tên 2 người + ngày + số ngày',
        (tester) async {
      await pump(
        tester,
        CoupleInformationScreen(
          coupleId: 'CODE01',
          currentUserId: 'uidA',
          coupleData: buildCouple(),
        ),
      );

      expect(find.text('Thông tin cặp đôi'), findsOneWidget);
      expect(find.text('Minh Anh'), findsWidgets);
      expect(find.text('Bảo Châu'), findsWidgets);
      // Ngày bắt đầu + ngày tạo cặp đôi đều là 22/03/2023.
      expect(find.text('22/03/2023'), findsNWidgets(2));
      // "Thời gian bên nhau" + "Số ngày bên nhau" đều hiện số ngày.
      expect(find.textContaining('ngày'), findsWidgets);
    });

    testWidgets('hiện ghi chú chung của cặp đôi', (tester) async {
      await pump(
        tester,
        CoupleInformationScreen(
          coupleId: 'CODE01',
          currentUserId: 'uidA',
          coupleData: buildCouple(),
        ),
      );

      // Tiêu đề section + nội dung ghi chú đều chứa "Ghi chú chung".
      expect(find.text('Ghi chú chung'), findsWidgets);
      expect(find.text('Ghi chú chung'), findsNWidgets(2));
      // Nội dung ghi chú hiển thị đúng.
      expect(find.textContaining('Ghi chú chung'), findsWidgets);
    });

    testWidgets('chưa ghép đôi: hiện empty state + nút quản lý kết nối',
        (tester) async {
      await pump(
        tester,
        CoupleInformationScreen(
          coupleId: 'CODE01',
          currentUserId: 'uidA',
          coupleData: buildCouple(paired: false),
        ),
      );

      expect(find.text('Chưa có thông tin cặp đôi'), findsOneWidget);
      expect(find.text('Quản lý kết nối'), findsOneWidget);
    });

    testWidgets('không có coupleData: hiện empty state', (tester) async {
      await pump(
        tester,
        const CoupleInformationScreen(
          coupleId: 'CODE01',
          currentUserId: 'uidA',
        ),
      );

      expect(find.text('Chưa có thông tin cặp đôi'), findsOneWidget);
    });
  });

  group('ConnectionManagementScreen', () {
    testWidgets('chưa ghép đôi: hiện ô nhập mã + nút tạo mã',
        (tester) async {
      await pump(
        tester,
        ConnectionManagementScreen(
          coupleId: 'CODE01',
          currentUserId: 'uidA',
          coupleData: buildCouple(paired: false),
        ),
      );

      expect(find.text('Quản lý kết nối'), findsOneWidget);
      expect(find.text('Mã ghép đôi của người yêu'), findsOneWidget);
      expect(find.text('Ghép đôi ngay'), findsOneWidget);
      expect(find.text('Tạo mã ghép đôi mới'), findsOneWidget);
    });

    testWidgets('đã ghép đôi: hiện trạng thái + nút huỷ kết nối',
        (tester) async {
      await pump(
        tester,
        ConnectionManagementScreen(
          coupleId: 'CODE01',
          currentUserId: 'uidA',
          coupleData: buildCouple(),
        ),
      );

      expect(find.text('Đã kết nối'), findsOneWidget);
      expect(find.text('Huỷ kết nối'), findsOneWidget);
      expect(find.text('Ngày kết nối'), findsOneWidget);
      expect(find.text('Sao chép'), findsOneWidget);
      expect(find.text('Chia sẻ'), findsOneWidget);
    });

    testWidgets('bấm "Huỷ kết nối" hiện dialog xác nhận', (tester) async {
      await pump(
        tester,
        ConnectionManagementScreen(
          coupleId: 'CODE01',
          currentUserId: 'uidA',
          coupleData: buildCouple(),
        ),
      );

      await tester.tap(find.text('Huỷ kết nối'));
      await tester.pumpAndSettle();

      expect(find.text('Huỷ kết nối?'), findsOneWidget);
      expect(find.text('Giữ kết nối'), findsOneWidget);
    });

    testWidgets('validate mã sai hiện lỗi, không ghép đôi', (tester) async {
      await pump(
        tester,
        ConnectionManagementScreen(
          coupleId: 'CODE01',
          currentUserId: 'uidA',
          coupleData: buildCouple(paired: false),
        ),
      );

      await tester.enterText(find.byType(TextFormField).first, 'AB');
      await tester.tap(find.text('Ghép đôi ngay'));
      await tester.pumpAndSettle();

      // SnackBar lỗi validate.
      expect(find.textContaining('ký tự'), findsWidgets);
    });
  });
}
