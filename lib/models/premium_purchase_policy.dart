/// ============================================================
/// PremiumPurchasePolicy — Quy tắc validate khi mua Premium.
///
/// YÊU CẦU NGHIỆM THU:
///   "Một tài khoản mua Premium thì phải liên kết tài khoản email.
///    Nếu tài khoản chưa liên kết email thì hiển thị thông báo là
///    tài khoản chưa đăng ký email."
///
/// Vì sao cần:
///   • Giao dịch SePay cần email để gửi hoá đơn / biên nhận.
///   • Tài khoản ẩn danh (anonymous) không có email ⇒ không gửi được
///     hoá đơn ⇒ không nên cho thanh toán.
///
/// [THIẾT KẾ] Logic thuần (pure function) để test được không cần
/// Firebase. UI chỉ gọi [checkPurchaseAllowed] rồi hiển thị theo
/// [PurchaseCheck.message].
library;

/// Kết quả kiểm tra điều kiện mua Premium.
enum PurchaseCheck {
  /// Được phép mua (đã liên kết email).
  allowed,

  /// Chưa liên kết email → chặn, hiện thông báo cho user.
  emailRequired,
}

/// Chi tiết kết quả kiểm tra.
class PurchaseCheckResult {
  final PurchaseCheck check;

  /// Thông điệp hiển thị cho user (null khi [check] == allowed).
  final String? message;

  /// Tiêu đề thông báo (null khi [check] == allowed).
  final String? title;

  const PurchaseCheckResult._(this.check, {this.title, this.message});

  const PurchaseCheckResult.allowed()
      : this._(PurchaseCheck.allowed);

  const PurchaseCheckResult.emailRequired()
      : this._(
          PurchaseCheck.emailRequired,
          title: 'Tài khoản chưa đăng ký email',
          message: 'Tài khoản chưa đăng ký email. Vui lòng liên kết email '
              'trước khi mua MATE Premium để chúng tôi có thể gửi hoá đơn '
              'và thông báo thanh toán cho bạn.',
        );

  bool get isAllowed => check == PurchaseCheck.allowed;
  bool get isBlocked => check == PurchaseCheck.emailRequired;
}

/// Kiểm tra điều kiện mua Premium.
///
/// [linkedEmail] — email đã liên kết với tài khoản (null/rỗng = chưa
/// liên kết).
///
/// [isGuest] — chế độ khách offline: cũng coi như chưa liên kết email.
PurchaseCheckResult checkPurchaseAllowed({
  String? linkedEmail,
  bool isGuest = false,
}) {
  final email = linkedEmail?.trim() ?? '';

  // Guest mode (offline) không có tài khoản thật ⇒ không mua được.
  if (isGuest) {
    return const PurchaseCheckResult.emailRequired();
  }

  if (email.isEmpty) {
    return const PurchaseCheckResult.emailRequired();
  }

  return const PurchaseCheckResult.allowed();
}
