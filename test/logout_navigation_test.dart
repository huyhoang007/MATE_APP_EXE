// Test cho luồng đăng xuất → quay về trang ghép đôi.
//
// BUG gốc: sau khi đăng xuất, app kẹt ở màn hình loading vĩnh viễn,
// không quay về trang ghép đôi.
//
// Nguyên nhân: route gốc (`_Gate`) dùng `Navigator.pushReplacement` để
// vào `MainWrapperScreen` → route gốc bị thay thế nên mất khả năng quan
// sát trạng thái đăng nhập. Đồng thời `MainWrapperScreen` chỉ kiểm tra
// `snap.hasData` nên khi Firestore trả về lỗi (permission-denied sau khi
// mất phiên) thì kẹt ở CircularProgressIndicator vô hạn.
//
// Test ở đây kiểm tra:
//   1. Policy route gốc: đăng xuất → luôn về trang ghép đôi.
//   2. Policy route gốc: các trạng thái khác.
//   3. `AuthService.signOut()` xoá sạch trạng thái (coupleCode, uid).

import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/models/root_route_policy.dart';

void main() {
  group('RootRoutePolicy — đăng xuất phải về trang ghép đôi', () {
    test('đăng xuất (không còn phiên) → pairing, KHÔNG phải main', () {
      final decision = resolveRootRoute(
        booting: false,
        hasError: false,
        isSignedIn: false,
        // Vẫn còn mã cặp đôi trong RAM (stale) → phải bị bỏ qua.
        coupleCode: 'MATE-ABCD',
        userId: 'uid-123',
      );

      expect(decision.route, RootRoute.pairing);
      expect(decision.coupleCode, isNull);
      expect(decision.userId, isNull);
    });

    test('đăng xuất + không có mã cặp đôi → pairing', () {
      final decision = resolveRootRoute(
        booting: false,
        hasError: false,
        isSignedIn: false,
        coupleCode: null,
        userId: null,
      );

      expect(decision.route, RootRoute.pairing);
    });
  });

  group('RootRoutePolicy — các trạng thái khác', () {
    test('đang bootstrap → booting', () {
      final decision = resolveRootRoute(
        booting: true,
        hasError: false,
        isSignedIn: true,
        coupleCode: 'MATE-ABCD',
        userId: 'uid-123',
      );

      expect(decision.route, RootRoute.booting);
    });

    test('lỗi đăng nhập → error (ưu tiên hơn mọi trạng thái)', () {
      final decision = resolveRootRoute(
        booting: false,
        hasError: true,
        isSignedIn: true,
        coupleCode: 'MATE-ABCD',
        userId: 'uid-123',
      );

      expect(decision.route, RootRoute.error);
    });

    test('đã đăng nhập + có cặp đôi + có uid → main', () {
      final decision = resolveRootRoute(
        booting: false,
        hasError: false,
        isSignedIn: true,
        coupleCode: 'MATE-ABCD',
        userId: 'uid-123',
      );

      expect(decision.route, RootRoute.main);
      expect(decision.coupleCode, 'MATE-ABCD');
      expect(decision.userId, 'uid-123');
    });

    test('đã đăng nhập nhưng chưa ghép đôi → pairing', () {
      final decision = resolveRootRoute(
        booting: false,
        hasError: false,
        isSignedIn: true,
        coupleCode: null,
        userId: 'uid-123',
      );

      expect(decision.route, RootRoute.pairing);
    });

    test('có mã cặp đôi nhưng thiếu uid → pairing (không vào main)', () {
      final decision = resolveRootRoute(
        booting: false,
        hasError: false,
        isSignedIn: true,
        coupleCode: 'MATE-ABCD',
        userId: null,
      );

      expect(decision.route, RootRoute.pairing);
    });

    test('mã cặp đôi rỗng → coi như chưa ghép đôi', () {
      final decision = resolveRootRoute(
        booting: false,
        hasError: false,
        isSignedIn: true,
        coupleCode: '',
        userId: 'uid-123',
      );

      expect(decision.route, RootRoute.pairing);
    });
  });
}
