import 'package:flutter/material.dart';

import '../constants/mate_theme.dart';
import '../models/premium_purchase_policy.dart';

/// ============================================================
/// PremiumEmailRequiredDialog — Hộp thoại báo "chưa liên kết email".
///
/// Hiển thị khi user muốn mua Premium nhưng tài khoản chưa liên kết
/// email (xem [PremiumPurchasePolicy]).
///
/// 2 nút:
///   • "Liên kết email ngay" → điều hướng tới màn hình "Tài khoản"
///     (nơi user nâng cấp hồ sơ lên email).
///   • "Để sau" → đóng, không làm gì.
/// ============================================================
class PremiumEmailRequiredDialog extends StatelessWidget {
  final String title;
  final String message;

  /// Điều hướng tới màn hình liên kết email. Mặc định: đóng dialog.
  final VoidCallback? onLinkEmail;

  const PremiumEmailRequiredDialog({
    super.key,
    required this.title,
    required this.message,
    this.onLinkEmail,
  });

  /// Hiển thị dialog chặn mua Premium.
  ///
  /// Trả về `true` nếu user chọn "Liên kết email ngay".
  static Future<bool> show(
    BuildContext context, {
    String? title,
    String? message,
    VoidCallback? onLinkEmail,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => PremiumEmailRequiredDialog(
        title: title ?? 'Tài khoản chưa đăng ký email',
        message: message ??
            'Tài khoản chưa đăng ký email. Vui lòng liên kết email trước khi '
                'mua MATE Premium để chúng tôi có thể gửi hoá đơn và thông '
                'báo thanh toán cho bạn.',
        onLinkEmail: onLinkEmail,
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
      contentPadding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
      title: Row(
        children: [
          const Icon(Icons.mark_email_unread_rounded,
              color: MateColors.pinkDeep, size: 24),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: MateColors.plum,
                fontWeight: FontWeight.w800,
                fontSize: 16.5,
              ),
            ),
          ),
        ],
      ),
      content: Text(
        message,
        style: const TextStyle(
          color: MateColors.rose,
          fontSize: 13.5,
          height: 1.5,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          style: TextButton.styleFrom(foregroundColor: MateColors.rose),
          child: const Text(
            'Để sau',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
        ),
        ElevatedButton(
          onPressed: () {
            Navigator.of(context).pop(true);
            onLinkEmail?.call();
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: MateColors.pink,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MateRadius.pill),
            ),
            elevation: 0,
          ),
          child: const Text(
            'Liên kết email ngay',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
        ),
      ],
    );
  }
}

/// Hiển thị dialog chặn mua Premium theo kết quả [PurchaseCheckResult].
///
/// Trả về `true` nếu user chọn "Liên kết email ngay".
Future<bool> showPremiumEmailRequiredDialog(
  BuildContext context, {
  required PurchaseCheckResult result,
  VoidCallback? onLinkEmail,
}) {
  return PremiumEmailRequiredDialog.show(
    context,
    title: result.title,
    message: result.message,
    onLinkEmail: onLinkEmail,
  );
}
