import 'package:flutter/material.dart';
import 'sepay_payment_sheet.dart';

/// ============================================================
/// VietQRSheet — Wrapper tiện lợi mở SepayPaymentSheet.
///
/// File này được giữ lại để tương thích với các chỗ đang import
/// `vietqr_sheet.dart`. Toàn bộ logic thật đã chuyển sang
/// SepayPaymentSheet (tích hợp SePay + Firestore realtime).
///
/// Sử dụng:
///   VietQRSheet.show(context, coupleId: coupleId);
/// ============================================================

class VietQRSheet {
  VietQRSheet._();

  /// Mở bottom sheet thanh toán SePay VietQR.
  /// [onPaid] được gọi khi thanh toán thành công (optional).
  static Future<bool?> show(
    BuildContext context, {
    required String coupleId,
    int amountVnd = 29000,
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
        productName: productName,
      ),
    );

    if (result == true) {
      onPaid?.call();
    }
    return result;
  }
}
