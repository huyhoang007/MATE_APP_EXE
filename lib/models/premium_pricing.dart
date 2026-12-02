// ============================================================
// premium_pricing.dart — GIÁ GÓI Premium: nguồn sự thật DUY NHẤT.
//
// [VÌ SAO CẦN FILE NÀY]
// --------------------
// Trước đây giá Premium nằm rải rác ở nhiều nơi, dẫn tới mâu thuẫn:
//
//   • `PaymentService.premiumAmountVnd = 29000`  → QR thanh toán 29.000đ
//   • `utilities_screens.dart` (PremiumScreen)     → 49.000đ/tháng
//                                                  399.000đ/năm
//   • `premium_gate_dialog.dart`, `vietqr_sheet.dart` → hardcode 29000
//
// ⇒ Người dùng thấy giá 49.000đ ở màn hình gói nhưng quét QR lại bị trừ
//    29.000đ ⇒ nhập tiền sai số tiền.
//
// FILE NÀY gom giá về 1 chỗ:
//   • `PremiumPricing.monthlyVnd` — 29.000đ/tháng
//   • `PremiumPricing.yearlyVnd`  — 299.000đ/năm
//   • `PremiumPricing.formatVnd()` — format "29.000đ" dùng chung
//   • `PremiumPricing.planFor()` — gói theo tháng / theo năm
//
// MỌI nơi hiển thị giá hoặc tạo QR đều lấy từ đây ⇒ không thể lệch.
//
// [ĐƠN VỊ] Tất cả số tiền tính bằng VNĐ (số nguyên, không có phần thập phân).
// ============================================================

/// Giá & gói Premium — nguồn sự thật duy nhất.
class PremiumPricing {
  PremiumPricing._();

  // ── Gói theo tháng ──────────────────────────────────────
  /// 29.000đ/tháng.
  static const int monthlyVnd = 29000;

  /// Số tháng của gói theo tháng.
  static const int monthlyMonths = 1;

  // ── Gói theo năm ───────────────────────────────────────
  /// 299.000đ/năm.
  static const int yearlyVnd = 299000;

  /// Số tháng của gói theo năm (12 tháng).
  static const int yearlyMonths = 12;

  // ── Tiết kiệm ───────────────────────────────────────────
  /// Phần trăm tiết kiệm khi mua theo năm (làm tròn xuống).
  ///
  /// 299.000 vs 12 × 29.000 = 348.000 ⇒ tiết kiệm ~14%.
  static int get yearlySavingPercent {
    final monthlyTotal = monthlyVnd * 12;
    if (monthlyTotal <= yearlyVnd) return 0;
    final saved = ((monthlyTotal - yearlyVnd) / monthlyTotal * 100).floor();
    return saved;
  }

  /// Số tiền tiết kiệm khi mua theo năm (đ).
  static int get yearlySavingVnd => monthlyVnd * 12 - yearlyVnd;

  // ── Format ──────────────────────────────────────────────
  /// Format số tiền kiểu Việt Nam: 29000 → "29.000đ".
  ///
  /// Dùng chung để mọi nơi hiển thị giá giống hệt nhau.
  static String formatVnd(int vnd) {
    final s = vnd.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return '${buf.toString()}đ';
  }

  // ── Gói ─────────────────────────────────────────────────
  /// Danh sách gói Premium (để hiển thị chọn gói).
  static List<PremiumPlan> get plans => const [
        PremiumPlan(
          id: 'monthly',
          label: 'Theo tháng',
          amountVnd: monthlyVnd,
          months: monthlyMonths,
        ),
        PremiumPlan(
          id: 'yearly',
          label: 'Theo năm',
          amountVnd: yearlyVnd,
          months: yearlyMonths,
        ),
      ];

  /// Gói theo [planId] ('monthly' | 'yearly').
  ///
  /// Trả về gói theo tháng nếu id không hợp lệ ⇒ không bao giờ crash.
  static PremiumPlan planFor(String planId) {
    for (final plan in plans) {
      if (plan.id == planId) return plan;
    }
    return plans.first;
  }

  /// Số tháng mà gói [planId] kéo dài.
  static int monthsFor(String planId) => planFor(planId).months;
}

/// Một gói Premium (tháng / năm).
class PremiumPlan {
  /// Mã gói: 'monthly' | 'yearly'.
  final String id;

  /// Tên hiển thị: "Theo tháng" / "Theo năm".
  final String label;

  /// Số tiền (VNĐ).
  final int amountVnd;

  /// Gói này kéo dài bao nhiêu tháng (1 = tháng, 12 = năm).
  final int months;

  const PremiumPlan({
    required this.id,
    required this.label,
    required this.amountVnd,
    required this.months,
  });

  /// Giá hiển thị: "29.000đ".
  String get priceLabel => PremiumPricing.formatVnd(amountVnd);

  /// Đơn vị thời gian: "/ tháng" hoặc "/ năm".
  String get periodLabel => months >= 12 ? '/ năm' : '/ tháng';

  /// Nhãn đầy đủ: "29.000đ/tháng".
  String get fullLabel => '$priceLabel$periodLabel';

  /// Phần trăm tiết kiệm (chỉ gói năm mới có).
  int get savingPercent => PremiumPricing.yearlySavingPercent;

  /// Số tiền tiết kiệm (chỉ gói năm mới có).
  int get savingVnd => PremiumPricing.yearlySavingVnd;
}
