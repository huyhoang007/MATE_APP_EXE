/// ============================================================
/// RootRoutePolicy - Quyết định app hiển thị màn hình nào ở route gốc.
///
/// Được tách ra khỏi widget để test được (pure function, không cần
/// Firebase / Firestore).
///
/// Bối cảnh: trước đây luồng điều hướng nằm trong `_Gate` (main.dart)
/// và dùng `Navigator.pushReplacement` để vào `MainWrapperScreen`.
/// Hệ quả: route gốc bị thay thế → mất khả năng quan sát trạng thái
/// đăng nhập → khi user đăng xuất, app kẹt ở màn hình loading của
/// `MainWrapperScreen` thay vì quay về trang ghép đôi.
///
/// Giải pháp: route gốc (`AppRootScreen`) luôn tồn tại và chỉ QUAN
/// SÁT trạng thái auth. Hàm thuần [resolve] định nghĩa duy nhất app
/// nên hiển thị gì cho từng trạng thái.
/// ============================================================

/// Loại màn hình mà route gốc hiển thị.
enum RootRoute {
  /// Đang khởi tạo session (đăng nhập + đọc hồ sơ) → hiện loader.
  booting,

  /// Không đăng nhập/kết nối được → hiện màn lỗi (có nút thử lại).
  error,

  /// Chưa ghép đôi → trang ghép đôi (Onboarding).
  pairing,

  /// Đã có cặp đôi → màn hình chính (MainWrapperScreen).
  main,
}

/// Kết quả quyết định route gốc.
class RootRouteDecision {
  final RootRoute route;

  /// Mã cặp đôi (chỉ có khi [route] == [RootRoute.main]).
  final String? coupleCode;

  /// UID user hiện tại (chỉ có khi [route] == [RootRoute.main]).
  final String? userId;

  const RootRouteDecision._(this.route, {this.coupleCode, this.userId});

  const RootRouteDecision.booting() : this._(RootRoute.booting);
  const RootRouteDecision.error() : this._(RootRoute.error);
  const RootRouteDecision.pairing() : this._(RootRoute.pairing);
  const RootRouteDecision.main(String code, String uid)
      : this._(RootRoute.main, coupleCode: code, userId: uid);
}

/// Quy tắc thuần quyết định route gốc.
///
/// [booting]  — đang khởi tạo session.
/// [hasError] — lỗi đăng nhập/kết nối.
/// [isSignedIn] — user còn phiên đăng nhập hay không.
/// [coupleCode] — mã cặp đôi trong hồ sơ (null/rỗng = chưa ghép đôi).
/// [userId]   — UID hiện tại.
RootRouteDecision resolveRootRoute({
  required bool booting,
  required bool hasError,
  required bool isSignedIn,
  required String? coupleCode,
  required String? userId,
}) {
  if (booting) return const RootRouteDecision.booting();
  if (hasError) return const RootRouteDecision.error();

  final code = (coupleCode != null && coupleCode.isNotEmpty) ? coupleCode : null;
  final uid = (userId != null && userId.isNotEmpty) ? userId : null;

  // Đăng xuất (hoặc chưa đăng nhập) → LUÔN về trang ghép đôi.
  if (!isSignedIn) return const RootRouteDecision.pairing();

  // Đã đăng nhập + có cặp đôi + có uid → vào màn hình chính.
  if (code != null && uid != null) {
    return RootRouteDecision.main(code, uid);
  }

  // Đã đăng nhập nhưng chưa ghép đôi → trang ghép đôi.
  return const RootRouteDecision.pairing();
}
