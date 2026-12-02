import 'package:flutter/material.dart';
import 'sepay_payment_sheet.dart';

/// ============================================================
/// VietQRSheet — Wrapper tiện lợi mở SepayPaymentSheet.
///
/// File này được giữ lại để tương thích với các chỗ đang import
/// `vietqr_sheet.dart`. Toàn bộ logic thật đã chuyển sang
/// SepayPaymentSheet (tích hợp SePay + Firestore realtime).
///
/// [NGUỒN GIÁ] Số tiền mặc định lấy từ `PremiumPricing.monthlyVnd`
/// ⇒ khớp với giá hiển thị ở mọi màn hình khác.
///
/// Sử dụng:
///   VietQRSheet.show(context, coupleId: coupleId);
/// ============================================================

class VietQRSheet {
  VietQRSheet._();

  /// Mở bottom sheet thanh toán SePay VietQR.
  ///
  /// [amountVnd] — số tiền (VNĐ). Mặc định lấy theo [planId].
  /// [planId] — 'monthly' (29.000đ) | 'yearly' (299.000đ).
  /// [onPaid] được gọi khi thanh toán thành công (optional).
  static Future<bool?> show(
    BuildContext context, {
    required String coupleId,
    int? amountVnd,
    String planId = 'monthly',
    String productName = 'MATE Premium',
    VoidCallback? onPaid,
  }) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: true,
      enableDrag: true,
      builder: (_) => SepayPaymentSheet(
        coupleId: coupleId,
        amountVnd: amountVnd,
        planId: planId,
        productName: productName,
      ),
    );

    if (result == true) {
      onPaid?.call();
    }
    return result;
  }
}
