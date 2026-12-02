// ============================================================
// premium_policy.dart — NGUỒN SỰ THẬT DUY NHẤT cho logic Premium.
//
// [VÌ SAO TÁCH RA]
// -----------------
// Trạng thái Premium có 2 nơi đọc:
//   • Profile tab (`_PremiumBanner`)
//   • Màn hình "Quản lý Premium" (`PremiumStatus`)
//
// Nếu 2 nơi tự viết điều kiện "còn hạn" riêng thì rất dễ lệch (đây chính
// là bug gốc: Profile hiện banner xanh nhưng màn hình quản lý vẫn hiện QR).
//
// File này gom TOÀN BỘ logic Premium vào 1 chỗ:
//   • `hasActivePremium(isPremium, expiresAt)`  — điều kiện DUY NHẤT.
//   • `isExpired`, `daysRemaining`, `isExpiringSoon` — dựa trên cùng điều kiện.
//
// `CoupleData` và `PremiumStatus` cùng gọi vào đây ⇒ không thể lệch.
//
// [NGUỒN DỮ LIỆU — không đổi tên field]
//   • `couples/{code}.isPremium`          — backend bật (bool)
//   • `couples/{code}.premiumActivatedAt` — ngày kích hoạt
//   • `couples/{code}.premiumExpiresAt`   — ngày hết hạn (null = không hạn)
// ============================================================

/// Policy dùng chung cho trạng thái Premium.
class PremiumPolicy {
  PremiumPolicy._();

  /// Số ngày trước khi hết hạn thì coi là "sắp hết hạn" (hiện cảnh báo).
  static const int expiringSoonThresholdDays = 7;

  /// Premium đang có hiệu lực (đã bật VÀ chưa hết hạn).
  ///
  /// [isPremium] — `couples/{code}.isPremium` (backend đã bật hay chưa).
  /// [expiresAt] — `couples/{code}.premiumExpiresAt`.
  ///
  /// - `isPremium == false` ⇒ không có Premium.
  /// - `expiresAt == null` ⇒ bật thủ công, không có hạn ⇒ coi như vĩnh viễn.
  /// - `expiresAt > now` ⇒ còn hạn.
  static bool hasActivePremium(bool isPremium, DateTime? expiresAt) {
    if (!isPremium) return false;
    if (expiresAt == null) return true;
    return expiresAt.isAfter(DateTime.now());
  }

  /// Đã bật nhưng ĐÃ HẾT HẠN ⇒ cần gia hạn / mua lại.
  ///
  /// Trả về false khi chưa bật hoặc bật không hạn dùng.
  static bool isExpired(bool isPremium, DateTime? expiresAt) {
    if (!isPremium) return false;
    if (expiresAt == null) return false;
    return !expiresAt.isAfter(DateTime.now());
  }

  /// Số ngày còn lại (0 nếu đã hết hạn, null nếu không có hạn dùng).
  static int? daysRemaining(DateTime? expiresAt) {
    if (expiresAt == null) return null;
    final days = expiresAt.difference(DateTime.now()).inDays;
    return days < 0 ? 0 : days;
  }

  /// Còn ≤ [expiringSoonThresholdDays] ngày nữa hết hạn ⇒ cảnh báo gia hạn.
  static bool isExpiringSoon(bool isPremium, DateTime? expiresAt) {
    if (!hasActivePremium(isPremium, expiresAt)) return false;
    final days = daysRemaining(expiresAt);
    if (days == null) return false;
    return days <= expiringSoonThresholdDays;
  }
}
