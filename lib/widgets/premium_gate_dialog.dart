// ============================================================
// PremiumGateDialog - Hộp thoại "paywall" cho tính năng Premium.
//
// Dùng khi user (chưa có Premium) bấm vào một tính năng bị khóa.
// Hiển thị:
//   • Lý do bị khóa.
//   • Danh sách quyền lợi Premium.
//   • Nút "Nâng cấp ngay" → mở VietQRSheet (thanh toán SePay).
//   • Nút "Để sau" → đóng, không làm gì.
//
// [QUAN TRỌNG] Dialog này CHỈ chặn ở tầng UI. Lớp bảo vệ thật sự
// nằm ở Firestore Rules (xem `firestore.rules` → `moments`): client
// không tạo được moment có `type = 'video'` khi cặp chưa bật Premium.
// ============================================================

import 'package:flutter/material.dart';

import '../constants/mate_theme.dart';
import '../models/premium_pricing.dart';
import 'premium_purchase_gate.dart';
import 'vietqr_sheet.dart';

/// Một quyền lợi Premium hiển thị trong dialog.
class PremiumBenefit {
  final String emoji;
  final String text;

  const PremiumBenefit(this.emoji, this.text);
}

class PremiumGateDialog extends StatelessWidget {
  /// Tiêu đề, ví dụ: 'Tính năng Premium'.
  final String title;

  /// Mô tả ngắn vì sao bị khóa.
  final String message;

  /// Quyền lợi Premium (tùy chọn).
  final List<PremiumBenefit> benefits;

  /// coupleId — dùng để tạo đơn thanh toán.
  final String coupleId;

  /// Số tiền (VNĐ).
  final int amountVnd;

  /// Label của nút chính.
  final String ctaLabel;

  /// Hành động khi bấm nút chính.
  ///
  /// Mặc định: mở sheet thanh toán VietQR và đóng dialog với kết quả
  /// (true = đã thanh toán thành công).
  ///
  /// [Dùng cho test] truyền callback riêng để không cần Firebase.
  final Future<bool?> Function(BuildContext context)? onUpgrade;

  const PremiumGateDialog({
    super.key,
    required this.title,
    required this.message,
    required this.coupleId,
    this.benefits = const [
      PremiumBenefit('🎬', 'Nhật ký video kỷ niệm chất lượng cao'),
      PremiumBenefit('📍', 'Theo dõi vị trí & trạng thái nâng cao'),
      PremiumBenefit('✨', 'VIP Daily Box: 15–25 xu/ngày'),
      PremiumBenefit('🎁', 'Vật phẩm Pet hiếm & phụ kiện độc quyền'),
    ],
    this.amountVnd = PremiumPricing.monthlyVnd,
    this.ctaLabel = 'Nâng cấp Premium',
    this.onUpgrade,
  });

  /// Mở dialog. Trả về `true` nếu user đã thanh toán thành công.
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    required String coupleId,
    List<PremiumBenefit> benefits = const [
      PremiumBenefit('🎬', 'Nhật ký video kỷ niệm chất lượng cao'),
      PremiumBenefit('📍', 'Theo dõi vị trí & trạng thái nâng cao'),
      PremiumBenefit('✨', 'VIP Daily Box: 15–25 xu/ngày'),
      PremiumBenefit('🎁', 'Vật phẩm Pet hiếm & phụ kiện độc quyền'),
    ],
    int amountVnd = PremiumPricing.monthlyVnd,
    String ctaLabel = 'Nâng cấp Premium',
    Future<bool?> Function(BuildContext context)? onUpgrade,
  }) async {
    final paid = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => PremiumGateDialog(
        title: title,
        message: message,
        coupleId: coupleId,
        benefits: benefits,
        amountVnd: amountVnd,
        ctaLabel: ctaLabel,
        onUpgrade: onUpgrade,
      ),
    );
    return paid ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 380),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: MateShadows.soft,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ---- Header gradient ----
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFFF3B69), Color(0xFFFFB1CB)],
                  ),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(51),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.workspace_premium_rounded,
                        size: 34,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withAlpha(230),
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),

              // ---- Danh sách quyền lợi ----
              if (benefits.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final b in benefits)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(b.emoji, style: const TextStyle(fontSize: 15)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  b.text,
                                  style: const TextStyle(
                                    color: MateColors.plum,
                                    fontSize: 13,
                                    height: 1.35,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),

              // ---- Buttons ----
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () => _goToPayment(context),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: MateColors.pinkDeep,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: Text(
                          ctaLabel,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: const BorderSide(color: MateColors.border),
                        ),
                      ),
                      child: const Text(
                        'Để sau',
                        style: TextStyle(
                          color: MateColors.rose,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Mở sheet thanh toán. Đóng dialog với kết quả (đã trả tiền hay chưa).
  Future<void> _goToPayment(BuildContext context) async {
    // Callback tùy chỉnh (test) — nếu có thì dùng, không mở sheet.
    if (onUpgrade != null) {
      final paid = await onUpgrade!(context);
      if (!context.mounted) return;
      if (paid == true) {
        Navigator.of(context).pop(true);
      }
      return;
    }

    // [KIỂM TRA] Tài khoản chưa liên kết email ⇒ không cho mua Premium,
    // hiện thông báo "Tài khoản chưa đăng ký email".
    //
    // Dialog paywall đang mở ⇒ dùng navigator gốc để hiện dialog con.
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    final allowed = await PremiumPurchaseGate.ensureCanPurchase(rootContext);
    if (!allowed || !context.mounted) return;

    final paid = await VietQRSheet.show(
      context,
      coupleId: coupleId,
      amountVnd: amountVnd,
    );
    if (!context.mounted) return;
    if (paid == true) {
      Navigator.of(context).pop(true);
    }
  }
}
