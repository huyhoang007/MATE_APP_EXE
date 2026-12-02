import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../constants/mate_theme.dart';
import '../../models/premium_pricing.dart';
import '../../services/payment_service.dart';
import '../../services/couple_service.dart';

/// ============================================================
/// SepayPaymentSheet — ModalBottomSheet thanh toán VietQR thật
///
/// Thay thế VietQRSheet (demo) bằng quy trình thanh toán thật:
///   1. Tạo đơn hàng trong Firestore (status: PENDING)
///   2. Hiển thị QR từ SePay + thông tin chuyển khoản
///   3. Lắng nghe realtime — khi PAID tự động hiển thị success
///
/// Sử dụng:
///   showModalBottomSheet(
///     context: context,
///     isScrollControlled: true,
///     builder: (_) => SepayPaymentSheet(coupleId: coupleId),
///   );
/// ============================================================

class SepayPaymentSheet extends StatefulWidget {
  final String coupleId;

  /// Số tiền thanh toán (VNĐ).
  ///
  /// Mặc định lấy theo [planId] từ `PremiumPricing` ⇒ khớp với giá hiển
  /// thị trên màn hình chọn gói.
  final int? amountVnd;

  /// Mã gói: 'monthly' (29.000đ) | 'yearly' (299.000đ).
  final String planId;

  final String productName;

  const SepayPaymentSheet({
    super.key,
    required this.coupleId,
    this.amountVnd,
    this.planId = 'monthly',
    this.productName = 'MATE Premium',
  });

  /// Số tiền thực sự dùng (đã resolve theo planId).
  int get resolvedAmount =>
      amountVnd ?? PremiumPricing.planFor(planId).amountVnd;

  @override
  State<SepayPaymentSheet> createState() => _SepayPaymentSheetState();
}

class _SepayPaymentSheetState extends State<SepayPaymentSheet> {
  // ── State ─────────────────────────────────────────────────
  _PageState _pageState = _PageState.creating;
  OrderModel? _order;
  String? _errorMsg;
  StreamSubscription<OrderModel>? _orderSub;

  /// Backend đã bật `isPremium` cho cặp đôi chưa?
  bool _premiumActivated = false;

  // ── Giây đếm ngược QR (10 phút) ──────────────────────────
  static const int _qrTimeoutSeconds = 600;
  int _secondsLeft = _qrTimeoutSeconds;
  Timer? _countdownTimer;

  @override
  void initState() {
    super.initState();
    _createOrder();
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  /// Xác nhận backend đã bật `isPremium` cho cặp đôi.
  ///
  /// Đơn hàng có thể ở trạng thái PAID trước khi webhook xử lý xong
  /// ⇒ vài giây sau, `isPremium` mới được bật. Method này poll nhẹ cho
  /// tới khi có Premium (hoặc hết timeout) để báo đúng cho UI.
  ///
  /// [NHẤT QUÁN] Dùng `hasActivePremium` (cùng policy với Profile tab và
  /// màn hình "Quản lý Premium") thay vì bool `isPremium` thô.
  Future<void> _verifyPremiumActivated() async {
    for (var attempt = 0; attempt < 10; attempt++) {
      if (!mounted) return;
      try {
        final couple = await CoupleService.instance.getOnce(widget.coupleId);
        if (couple != null && couple.hasActivePremium) {
          if (mounted) setState(() => _premiumActivated = true);
          return;
        }
      } catch (_) {
        // Bỏ qua — thử lại ở vòng sau.
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    // Hết timeout: đơn đã PAID nhưng webhook có thể lỗi ⇒ báo riêng.
    if (mounted) setState(() => _premiumActivated = false);
  }

  // ── Tạo đơn hàng ─────────────────────────────────────────
  Future<void> _createOrder() async {
    setState(() {
      _pageState = _PageState.creating;
      _errorMsg = null;
    });
    try {
      final order = await PaymentService.instance.createPremiumOrder(
        coupleId: widget.coupleId,
        planId: widget.planId,
        amount: widget.resolvedAmount,
      );
      if (!mounted) return;
      setState(() {
        _order = order;
        _pageState = _PageState.waiting;
      });
      _startListening(order.orderId);
      _startCountdown();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pageState = _PageState.error;
        _errorMsg = e.toString();
      });
    }
  }

  // ── Lắng nghe realtime ───────────────────────────────────
  void _startListening(String orderId) {
    _orderSub?.cancel();
    _orderSub = PaymentService.instance.watchOrder(orderId).listen(
      (order) {
        if (!mounted) return;
        if (order.isPaid) {
          _countdownTimer?.cancel();
          setState(() {
            _order = order;
            _pageState = _PageState.paid;
          });
          HapticFeedback.heavyImpact();
          // Xác nhận backend đã bật Premium thật (webhook Admin SDK).
          _verifyPremiumActivated();
        }
      },
      onError: (e) {
        if (mounted) {
          setState(() {
            _errorMsg = 'Lỗi kết nối: $e';
          });
        }
      },
    );
  }

  // ── Đếm ngược ────────────────────────────────────────────
  void _startCountdown() {
    _secondsLeft = _qrTimeoutSeconds;
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        t.cancel();
        if (mounted && _pageState == _PageState.waiting) {
          setState(() => _pageState = _PageState.expired);
        }
        return;
      }
      setState(() => _secondsLeft--);
    });
  }

  // ── Copy tiện ích ─────────────────────────────────────────
  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Đã sao chép $label'),
      duration: const Duration(seconds: 1),
    ));
  }

  // ── Build ─────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(
        left: 20, right: 20, top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40, height: 4,
                decoration: BoxDecoration(
                  color: MateColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Header
            const Text(
              '💕 Nâng cấp Premium',
              style: TextStyle(
                color: MateColors.plum,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.productName,
              style: const TextStyle(color: MateColors.rose, fontSize: 14),
            ),
            const SizedBox(height: 20),

            // Nội dung theo state
            _buildBody(),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    switch (_pageState) {
      case _PageState.creating:
        return _BuildCreating();
      case _PageState.waiting:
        return _order != null
            ? _BuildWaiting(
                order: _order!,
                secondsLeft: _secondsLeft,
                onCopy: _copy,
              )
            : _BuildCreating();
      case _PageState.paid:
        return _BuildPaid(
          order: _order!,
          onDone: () => Navigator.of(context).pop(true),
          premiumActivated: _premiumActivated,
        );
      case _PageState.expired:
        return _BuildExpired(onRetry: _createOrder);
      case _PageState.error:
        return _BuildError(message: _errorMsg ?? 'Lỗi không xác định', onRetry: _createOrder);
    }
  }
}

// ── Page state enum ───────────────────────────────────────────
enum _PageState { creating, waiting, paid, expired, error }

// ── Sub-widgets ───────────────────────────────────────────────

class _BuildCreating extends StatelessWidget {
  const _BuildCreating();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          CircularProgressIndicator(color: MateColors.pink),
          SizedBox(height: 16),
          Text(
            'Đang tạo mã thanh toán...',
            style: TextStyle(color: MateColors.plum, fontSize: 15),
          ),
        ],
      ),
    );
  }
}

class _BuildWaiting extends StatelessWidget {
  final OrderModel order;
  final int secondsLeft;
  final void Function(String text, String label) onCopy;

  const _BuildWaiting({
    required this.order,
    required this.secondsLeft,
    required this.onCopy,
  });

  String get _qrUrl => PaymentService.buildQrUrl(
        amount: order.amount,
        transferCode: order.transferCode,
      );

  String get _countdownText {
    final m = secondsLeft ~/ 60;
    final s = secondsLeft % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Price tag
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: BoxDecoration(
            gradient: MateColors.heroGradient,
            borderRadius: BorderRadius.circular(MateRadius.card),
            boxShadow: MateShadows.hero,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _formatVnd(order.amount),
                style: const TextStyle(
                  color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 6),
              // Đơn vị theo GÓI THỰC SỰ đã chọn (tháng / năm).
              Text(
                order.effectiveMonths >= 12 ? '/năm' : '/tháng',
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // QR Code từ SePay
        Container(
          width: 220,
          height: 220,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: MateColors.border),
            boxShadow: MateShadows.soft,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.network(
              _qrUrl,
              fit: BoxFit.contain,
              loadingBuilder: (_, child, progress) {
                if (progress == null) return child;
                return Center(
                  child: CircularProgressIndicator(
                    value: progress.expectedTotalBytes != null
                        ? progress.cumulativeBytesLoaded /
                            progress.expectedTotalBytes!
                        : null,
                    color: MateColors.pink,
                  ),
                );
              },
              errorBuilder: (context, error, stackTrace) => Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.qr_code_2,
                        size: 80, color: MateColors.pinkDeep),
                    const SizedBox(height: 6),
                    Text(
                      'QR không tải được\nChuyển khoản thủ công bên dưới',
                      style: TextStyle(
                          color: MateColors.rose.withAlpha(204), fontSize: 11),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        const SizedBox(height: 10),

        // Đếm ngược
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.timer_outlined, size: 14, color: MateColors.rose),
            const SizedBox(width: 4),
            Text(
              'QR hết hạn sau $_countdownText',
              style: const TextStyle(color: MateColors.rose, fontSize: 12),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // Thông tin chuyển khoản
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: MateColors.fieldBg,
            borderRadius: BorderRadius.circular(MateRadius.field),
          ),
          child: Column(
            children: [
              _CopyRow(
                label: 'Ngân hàng',
                value: 'BIDV',
                canCopy: false,
              ),
              const Divider(height: 12),
              _CopyRow(
                label: 'Số tài khoản',
                value: '96247COSTUMEEVENT',
                onCopy: () => onCopy('96247COSTUMEEVENT', 'số tài khoản'),
              ),
              const Divider(height: 12),
              _CopyRow(
                label: 'Số tiền',
                value: _formatVnd(order.amount),
                onCopy: () => onCopy(order.amount.toString(), 'số tiền'),
              ),
              const Divider(height: 12),
              _CopyRow(
                label: 'Nội dung CK',
                value: order.transferCode,
                onCopy: () => onCopy(order.transferCode, 'nội dung CK'),
                highlight: true,
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Chờ xác nhận tự động
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF3CD),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFFFE08A)),
          ),
          child: const Row(
            children: [
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFFD4A017),
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Đang chờ xác nhận tự động từ ngân hàng...\nSau khi chuyển khoản, app sẽ tự cập nhật.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF7D6008),
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 8),
        const Text(
          '⚠️ Nhập đúng nội dung chuyển khoản để hệ thống xác nhận tự động',
          style: TextStyle(
            color: MateColors.rose, fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _BuildPaid extends StatelessWidget {
  final OrderModel order;
  final VoidCallback onDone;

  /// Backend đã bật `isPremium` thật chưa?
  ///
  /// Đơn PAID nhưng webhook chưa xong → UI báo "đang kích hoạt" thay
  /// vì nói dối user là đã có Premium.
  final bool premiumActivated;

  const _BuildPaid({
    required this.order,
    required this.onDone,
    this.premiumActivated = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        children: [
          // Success animation container
          Container(
            width: 100,
            height: 100,
            decoration: const BoxDecoration(
              gradient: MateColors.heroGradient,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check_rounded, color: Colors.white, size: 60),
          ),
          const SizedBox(height: 20),
          const Text(
            '🎉 Thanh toán thành công!',
            style: TextStyle(
              color: MateColors.plum,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            premiumActivated
                ? 'MATE Premium đã được kích hoạt!\nTận hưởng tất cả tính năng cao cấp 💕'
                : 'Đã thanh toán thành công!\nĐang kích hoạt Premium, vui lòng chờ trong giây lát...',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: MateColors.plum.withAlpha(204),
              fontSize: 14,
              height: 1.5,
            ),
          ),
          if (!premiumActivated) ...[
            const SizedBox(height: 12),
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: MateColors.pinkDeep,
              ),
            ),
          ],
          const SizedBox(height: 16),
          // Receipt
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: MateColors.fieldBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                _CopyRow(
                  label: 'Mã giao dịch',
                  value: order.transactionId ?? '—',
                  canCopy: false,
                ),
                const Divider(height: 12),
                _CopyRow(
                  label: 'Số tiền',
                  value: order.paidAmount != null
                      ? '${_formatVnd(order.paidAmount!)}'
                      : _formatVnd(order.amount),
                  canCopy: false,
                ),
                const Divider(height: 12),
                _CopyRow(
                  label: 'Thời gian',
                  value: order.paidAt != null
                      ? _formatDate(order.paidAt!)
                      : 'Vừa xong',
                  canCopy: false,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onDone,
              style: ElevatedButton.styleFrom(
                backgroundColor: MateColors.pink,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: const StadiumBorder(),
              ),
              child: const Text(
                'Bắt đầu trải nghiệm Premium ✨',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BuildExpired extends StatelessWidget {
  final VoidCallback onRetry;
  const _BuildExpired({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          const Icon(Icons.timer_off_rounded, color: MateColors.rose, size: 60),
          const SizedBox(height: 16),
          const Text(
            'Mã QR đã hết hạn',
            style: TextStyle(
              color: MateColors.plum, fontSize: 20, fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Vui lòng tạo mã mới để tiếp tục thanh toán',
            style: TextStyle(color: MateColors.rose, fontSize: 13),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          _ActionButton(label: '🔄 Tạo mã mới', onTap: onRetry),
        ],
      ),
    );
  }
}

class _BuildError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _BuildError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          const Icon(Icons.error_outline_rounded, color: MateColors.danger, size: 60),
          const SizedBox(height: 16),
          const Text(
            'Có lỗi xảy ra',
            style: TextStyle(
              color: MateColors.plum, fontSize: 20, fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: const TextStyle(color: MateColors.rose, fontSize: 12),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          _ActionButton(label: '🔄 Thử lại', onTap: onRetry),
        ],
      ),
    );
  }
}

// ── Shared widgets ────────────────────────────────────────────

class _CopyRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onCopy;
  final bool canCopy;
  final bool highlight;

  const _CopyRow({
    required this.label,
    required this.value,
    this.onCopy,
    this.canCopy = true,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(color: MateColors.rose, fontSize: 13)),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            onTap: (canCopy && onCopy != null) ? onCopy : null,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: highlight ? MateColors.pinkDeep : MateColors.plum,
                      fontSize: highlight ? 15 : 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: highlight ? 1.5 : 0,
                    ),
                  ),
                ),
                if (canCopy && onCopy != null) ...[
                  const SizedBox(width: 6),
                  const Icon(Icons.copy_rounded, size: 14, color: MateColors.pink),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _ActionButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: MateColors.pink,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: const StadiumBorder(),
        ),
        child: Text(label,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      ),
    );
  }
}

// ── Helpers ───────────────────────────────────────────────────
/// Format tiền — dùng chung `PremiumPricing.formatVnd` để mọi nơi
/// hiển thị giá giống hệt nhau (tránh lệch 29.000 vs 29.000đ).
String _formatVnd(int vnd) => PremiumPricing.formatVnd(vnd);

String _formatDate(DateTime dt) {
  return '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')} '
      '${dt.day.toString().padLeft(2, '0')}/'
      '${dt.month.toString().padLeft(2, '0')}/'
      '${dt.year}';
}
