import 'package:flutter/material.dart';

import '../models/premium_purchase_policy.dart';
import '../services/auth_service.dart';
import '../screens/tabs/account_screen.dart';
import 'premium_email_required_dialog.dart';

/// ============================================================
/// PremiumPurchaseGate — Cổng kiểm tra điều kiện mua Premium.
///
/// YÊU CẦU: "Một tài khoản mua Premium thì phải liên kết tài khoản email.
/// Nếu tài khoản chưa liên kết email thì hiển thị thông báo là tài khoản
/// chưa đăng ký email."
///
/// Mọi nơi mở luồng thanh toán Premium đều PHẢI gọi [ensureCanPurchase]
/// trước ⇒ không thể bỏ sót (paywall, màn hình quản lý Premium, và
/// cả lớp tạo đơn hàng trong Firestore).
///
/// [Dùng cho test] [emailResolver] cho phép override email để test
/// không cần Firebase.
/// ============================================================
class PremiumPurchaseGate {
  PremiumPurchaseGate._();

  /// Lấy email đã liên kết (mặc định đọc từ [AuthService]).
  static String? Function() defaultEmailResolver = () {
    final auth = AuthService.instance;
    if (auth.isGuest) return null;
    return auth.linkedEmail;
  };

  /// Kiểm tra + hiển thị dialog chặn nếu chưa liên kết email.
  ///
  /// Trả về `true` nếu user ĐƯỢC phép thanh toán (đã liên kết email).
  ///
  /// Nếu bị chặn ⇒ hiện dialog "Tài khoản chưa đăng ký email" với nút
  /// "Liên kết email ngay" điều hướng tới màn hình Tài khoản.
  static Future<bool> ensureCanPurchase(
    BuildContext context, {
    String? Function()? emailResolver,
  }) async {
    final resolve = emailResolver ?? defaultEmailResolver;
    final auth = AuthService.instance;

    final result = checkPurchaseAllowed(
      linkedEmail: resolve(),
      isGuest: auth.isGuest,
    );

    if (result.isAllowed) return true;

    if (!context.mounted) return false;

    await showPremiumEmailRequiredDialog(
      context,
      result: result,
      onLinkEmail: () => _openAccountScreen(context),
    );

    return false;
  }

  /// Điều hướng tới màn hình "Tài khoản" để user liên kết email.
  static void _openAccountScreen(BuildContext context) {
    // Đợi dialog đóng hẳn rồi mới push (tránh lỗi push route khi modal
    // đang mở).
    Future<void>.delayed(const Duration(milliseconds: 120), () {
      if (!context.mounted) return;
      final nav = Navigator.of(context, rootNavigator: true);
      nav.push(
        MaterialPageRoute(builder: (_) => const AccountScreen()),
      );
    });
  }
}
