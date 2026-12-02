import 'dart:async';

import 'package:flutter/material.dart';

import '../../constants/mate_theme.dart';
import '../../models/premium_pricing.dart';
import '../../services/payment_service.dart';
import '../../services/premium_service.dart';
import '../../widgets/premium_purchase_gate.dart';
import '../../widgets/sepay_payment_sheet.dart';
import '../../widgets/settings_widgets.dart';

/// ============================================================
/// PremiumManagementScreen — Màn hình "Quản lý Premium".
///
/// CHỌN NỘI DUNG THEO TRẠNG THÁI THẬT (đọc từ Firestore):
///   • Có Premium đang hiệu lực  → hiện THÔNG TIN GÓI + LỊCH SỬ THANH
///     TOÁN (KHÔNG hiện QR).
///   • Chưa có / đã hết hạn      → hiện MÀN HÌNH MUA (QR SePay).
///
/// [QUAN TRỌNG] Trạng thái được đọc TỪ FIRESTORE (không dựa vào state
/// cache) và có trạng thái `loading` riêng ⇒ không bao giờ hiện nhầm
/// màn hình QR trong lúc đang kiểm tra.
///
/// NGUỒN SỰ THẬT: `couples/{code}` (isPremium / premiumActivatedAt /
/// premiumExpiresAt) + `orders/{id}` (lịch sử thanh toán của chính mình).
/// ============================================================

/// Hàm đọc trạng thái Premium — seam để test (inject giả thay vì Firestore).
typedef PremiumStatusLoader = Future<PremiumStatus> Function(String coupleId);

/// Stream realtime trạng thái Premium — seam để test.
typedef PremiumStatusWatcher = Stream<PremiumStatus> Function(String coupleId);

class PremiumManagementScreen extends StatefulWidget {
  final String coupleId;

  /// Đọc trạng thái (mặc định: `PremiumService.fetchStatus`).
  ///
  /// Inject để test không cần Firebase.
  final PremiumStatusLoader? statusLoader;

  /// Theo dõi realtime (mặc định: `PremiumService.watchStatus`).
  final PremiumStatusWatcher? statusWatcher;

  const PremiumManagementScreen({
    super.key,
    required this.coupleId,
    this.statusLoader,
    this.statusWatcher,
  });

  @override
  State<PremiumManagementScreen> createState() =>
      _PremiumManagementScreenState();
}

class _PremiumManagementScreenState extends State<PremiumManagementScreen> {
  /// Trạng thái Premium hiện tại (null = đang tải).
  PremiumStatus? _status;

  /// Lỗi khi đọc Firestore.
  Object? _error;

  /// Đang tải lại (pull-to-refresh / sau khi thanh toán).
  bool _refreshing = false;

  /// Theo dõi realtime `couples/{code}`.
  ///
  /// Khi backend webhook SePay bật Premium (hoặc gia hạn), Firestore phát
  /// snapshot mới ⇒ UI tự chuyển từ màn hình mua sang màn hình quản lý
  /// mà không cần user tải lại trang.
  StreamSubscription<PremiumStatus>? _statusSub;

  @override
  void initState() {
    super.initState();
    _load();
    _watchStatus();
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    super.dispose();
  }

  /// Đọc trạng thái Premium mới nhất từ Firestore.
  ///
  /// Gọi lại được khi:
  ///   • Mở màn hình (initState).
  ///   • Quay lại từ luồng thanh toán.
  ///   • Pull-to-refresh.
  Future<void> _load() async {
    final loader = widget.statusLoader ?? PremiumService.instance.fetchStatus;
    final status = await loader(widget.coupleId);
    if (!mounted) return;
    setState(() {
      _status = status;
      _error = status.error;
      _refreshing = false;
    });
  }

  /// Lắng nghe realtime trạng thái Premium.
  void _watchStatus() {
    final watcher = widget.statusWatcher ?? PremiumService.instance.watchStatus;
    _statusSub?.cancel();
    _statusSub = watcher(widget.coupleId).listen(
      (live) {
        if (!mounted) return;
        setState(() {
          // Giữ nguyên lịch sử đơn hàng đã tải, chỉ cập nhật phần trạng
          // thái gói (isPremium / ngày kích hoạt / ngày hết hạn).
          _status = live.copyWith(
            orders: _status?.orders ?? const [],
            clearError: true,
          );
          _error = null;
        });
      },
      onError: (_) {
        // Lỗi realtime không chặn dữ liệu đã tải ⇒ bỏ qua, giữ state.
      },
    );
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFEBF1),
      appBar: const SettingsAppBar(
        title: 'Quản lý Premium',
        subtitle: 'Gói, thanh toán, lịch sử',
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    // ---- Đang tải: KHÔNG hiện màn hình mua (tránh nháy QR) ----
    if (_status == null && _error == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: MateColors.pink),
            SizedBox(height: 14),
            Text(
              'Đang kiểm tra trạng thái Premium...',
              style: TextStyle(color: MateColors.rose, fontSize: 13),
            ),
          ],
        ),
      );
    }

    // ---- Lỗi: hiện lỗi + nút thử lại (không hiện QR) ----
    if (_error != null) {
      return _ErrorState(message: '$_error', onRetry: _refresh);
    }

    final status = _status!;

    // ---- Có Premium đang hiệu lực → màn hình QUẢN LÝ ----
    if (status.hasActivePremium) {
      return _PremiumManagementView(
        status: status,
        onRefresh: _refresh,
        refreshing: _refreshing,
      );
    }

    // ---- Chưa có / đã hết hạn → màn hình MUA (QR) ----
    return _PremiumPurchaseView(
      coupleId: widget.coupleId,
      status: status,
      onRefresh: _refresh,
      refreshing: _refreshing,
    );
  }
}

// =============================================================
// Màn hình QUẢN LÝ (Premium đang hiệu lực)
// =============================================================

class _PremiumManagementView extends StatelessWidget {
  final PremiumStatus status;
  final Future<void> Function() onRefresh;
  final bool refreshing;

  const _PremiumManagementView({
    required this.status,
    required this.onRefresh,
    required this.refreshing,
  });

  @override
  Widget build(BuildContext context) {
    final days = status.daysRemaining;

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: MateColors.pink,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          // ---- 1. Trạng thái Premium ----
          _ActiveStatusCard(daysRemaining: days),
          const SizedBox(height: 18),

          // ---- Cảnh báo sắp hết hạn ----
          if (status.isExpiringSoon) ...[
            _ExpiringSoonCard(daysRemaining: days),
            const SizedBox(height: 18),
          ],

          // ---- 2. Thông tin gói đăng ký ----
          const SettingsSectionTitle(
            title: 'Thông tin đăng ký',
            icon: Icons.card_membership_rounded,
          ),
          SettingsCard(
            child: Column(
              children: [
                _InfoRow(
                  icon: Icons.workspace_premium_rounded,
                  label: 'Gói hiện tại',
                  value: _currentPlanLabel(status),
                  valueColor: MateColors.pinkDeep,
                ),
                const Divider(height: 20),
                _InfoRow(
                  icon: Icons.payments_rounded,
                  label: 'Giá gói',
                  value: _currentPlanPrice(status),
                ),
                const Divider(height: 20),
                _InfoRow(
                  icon: Icons.calendar_month_rounded,
                  label: 'Ngày kích hoạt',
                  value: status.activatedAt != null
                      ? _formatDate(status.activatedAt!)
                      : '—',
                ),
                const Divider(height: 20),
                _InfoRow(
                  icon: Icons.event_busy_rounded,
                  label: 'Ngày hết hạn',
                  value: status.expiresAt != null
                      ? _formatDate(status.expiresAt!)
                      : '—',
                ),
                const Divider(height: 20),
                _InfoRow(
                  icon: Icons.timelapse_rounded,
                  label: 'Thời hạn còn lại',
                  value: days == null ? 'Không giới hạn' : '$days ngày',
                  valueColor:
                      status.isExpiringSoon ? MateColors.warning : MateColors.plum,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // ---- 3. Lịch sử thanh toán ----
          const SettingsSectionTitle(
            title: 'Lịch sử thanh toán',
            icon: Icons.receipt_long_rounded,
          ),
          _PaymentHistoryCard(orders: status.orders),
          const SizedBox(height: 18),

          // ---- 4. Thông tin bổ sung ----
          const SettingsSectionTitle(
            title: 'Thông tin',
            icon: Icons.info_outline_rounded,
          ),
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  status.hasActivePremium
                      ? 'Gói MATE Premium của hai bạn đang được kích hoạt. '
                          'Bạn có thể dùng đầy đủ các tính năng cao cấp như '
                          'video kỷ niệm, theo dõi vị trí nâng cao và vật phẩm '
                          'Pet độc quyền.'
                      : 'Gói MATE Premium của hai bạn đã hết hạn. '
                          'Gia hạn để tiếp tục sử dụng các tính năng cao cấp.',
                  style: const TextStyle(
                    color: MateColors.plum,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
                if (status.hasActivePremium && days != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Gói sẽ tự động hết hạn vào '
                    '${_formatDate(status.expiresAt!)} nếu không gia hạn.',
                    style: const TextStyle(
                      color: MateColors.rose,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================
// Màn hình MUA / GIA HẠN (chưa có Premium hoặc đã hết hạn)
// =============================================================

class _PremiumPurchaseView extends StatefulWidget {
  final String coupleId;
  final PremiumStatus status;
  final Future<void> Function() onRefresh;
  final bool refreshing;

  const _PremiumPurchaseView({
    required this.coupleId,
    required this.status,
    required this.onRefresh,
    required this.refreshing,
  });

  @override
  State<_PremiumPurchaseView> createState() => _PremiumPurchaseViewState();
}

class _PremiumPurchaseViewState extends State<_PremiumPurchaseView> {
  /// Gói đang chọn ('monthly' | 'yearly').
  ///
  /// Mặc định 'monthly' — giá QR và giá hiển thị LUÔN lấy cùng 1 nguồn
  /// (`PremiumPricing`) nên không thể lệch.
  String _planId = 'monthly';

  PremiumStatus get status => widget.status;

  bool get _expired => status.isExpired;

  @override
  Widget build(BuildContext context) {
    final plan = PremiumPricing.planFor(_planId);

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      color: MateColors.pink,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          // ---- Gói Premium ----
          const _PlanCard(),
          const SizedBox(height: 18),

          // ---- Chọn gói (tháng / năm) ----
          const SettingsSectionTitle(
            title: 'Chọn gói',
            icon: Icons.local_offer_rounded,
          ),
          _PlanSelector(
            selectedId: _planId,
            onSelect: (id) => setState(() => _planId = id),
          ),
          const SizedBox(height: 18),

          // ---- Lịch sử thanh toán (nếu có) ----
          if (status.orders.isNotEmpty) ...[
            const SettingsSectionTitle(
              title: 'Lịch sử thanh toán',
              icon: Icons.receipt_long_rounded,
            ),
            _PaymentHistoryCard(orders: status.orders),
            const SizedBox(height: 18),
          ],

          // ---- Thanh toán ----
          const SettingsSectionTitle(
            title: 'Thanh toán',
            icon: Icons.qr_code_rounded,
          ),
          SettingsCard(
            child: Column(
              children: [
                Text(
                  'Quét mã QR bên dưới bằng app ngân hàng để thanh toán. '
                  'Hệ thống sẽ tự động xác nhận và kích hoạt Premium ngay '
                  'sau khi giao dịch thành công.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: MateColors.rose,
                    fontSize: 12.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                // Tóm tắt gói đang chọn — KHỚP CHÍNH XÁC số tiền trong QR.
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: MateColors.fieldBg,
                    borderRadius: BorderRadius.circular(MateRadius.field),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Gói ${plan.label}',
                        style: const TextStyle(
                          color: MateColors.rose,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        '${plan.priceLabel}${plan.periodLabel}',
                        style: const TextStyle(
                          color: MateColors.plum,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => _openPayment(context, plan),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: MateColors.pink,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      _expired ? '🔄 Gia hạn Premium' : '💳 Thanh toán Premium',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                if (_expired) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Gói của bạn đã hết hạn ngày '
                    '${_formatDate(status.expiresAt!)}.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: MateColors.warning,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Mở sheet thanh toán SePay (QR + thông tin chuyển khoản).
  ///
  /// [plan] — gói đã chọn ⇒ số tiền trong QR = số tiền hiển thị.
  ///
  /// [KIỂM TRA] Chặn nếu tài khoản chưa liên kết email (bắt buộc khi
  /// mua Premium) → hiện thông báo "Tài khoản chưa đăng ký email".
  ///
  /// Quay lại từ sheet ⇒ load lại trạng thái (đơn có thể đã PAID và
  /// webhook đã bật Premium).
  Future<void> _openPayment(BuildContext context, PremiumPlan plan) async {
    if (!mounted) return;

    // Validate: tài khoản phải liên kết email mới được mua Premium.
    final allowed = await PremiumPurchaseGate.ensureCanPurchase(context);
    if (!allowed || !mounted) return;

    final nav = Navigator.of(context);
    await showModalBottomSheet<bool>(
      context: nav.context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SepayPaymentSheet(
        coupleId: widget.coupleId,
        planId: plan.id,
        amountVnd: plan.amountVnd,
      ),
    );
    if (!nav.mounted) return;
    // Đọc lại trạng thái từ Firestore sau khi thanh toán.
    await widget.onRefresh();
  }
}

// =============================================================
// Sub-widgets
// =============================================================

/// Card trạng thái "đang kích hoạt" (viền xanh).
class _ActiveStatusCard extends StatelessWidget {
  final int? daysRemaining;

  const _ActiveStatusCard({required this.daysRemaining});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(MateRadius.cardLg),
        border: Border.all(color: MateColors.online, width: 1.5),
        boxShadow: MateShadows.soft,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(
                  color: MateColors.online,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Icon(Icons.verified_rounded,
                    color: Colors.white, size: 28),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'MATE Premium đang kích hoạt',
                      style: TextStyle(
                        color: MateColors.plum,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Badge trạng thái xanh.
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: MateColors.online.withAlpha(38),
                        borderRadius: BorderRadius.circular(MateRadius.pill),
                      ),
                      child: const Text(
                        'Đang hoạt động',
                        style: TextStyle(
                          color: MateColors.online,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (daysRemaining != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: MateColors.fieldBg,
                borderRadius: BorderRadius.circular(MateRadius.field),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Còn lại',
                    style: TextStyle(color: MateColors.rose, fontSize: 13),
                  ),
                  Text(
                    '$daysRemaining ngày',
                    style: const TextStyle(
                      color: MateColors.plum,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Card cảnh báo sắp hết hạn.
class _ExpiringSoonCard extends StatelessWidget {
  final int? daysRemaining;

  const _ExpiringSoonCard({required this.daysRemaining});

  @override
  Widget build(BuildContext context) {
    final days = daysRemaining ?? 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7E6),
        borderRadius: BorderRadius.circular(MateRadius.card),
        border: Border.all(color: const Color(0xFFFFE08A)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded,
              color: Color(0xFFD4A017), size: 24),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Gói sắp hết hạn',
                  style: TextStyle(
                    color: Color(0xFF7D6008),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  days == 0
                      ? 'Hôm nay là ngày cuối cùng. Hãy gia hạn để không bị gián đoạn.'
                      : 'Còn $days ngày. Hãy gia hạn kịp để không bị gián đoạn.',
                  style: const TextStyle(
                    color: Color(0xFF9C7A10),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bộ chọn gói (Theo tháng / Theo năm).
///
/// Giá lấy từ `PremiumPricing` ⇒ **cùng nguồn với số tiền trong QR**,
/// không thể hiển thị 49.000đ nhưng QR lại 29.000đ.
class _PlanSelector extends StatelessWidget {
  final String selectedId;
  final ValueChanged<String> onSelect;

  const _PlanSelector({required this.selectedId, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final plans = PremiumPricing.plans;
    return Column(
      children: [
        for (var i = 0; i < plans.length; i++) ...[
          _PlanOption(
            plan: plans[i],
            selected: plans[i].id == selectedId,
            onTap: () => onSelect(plans[i].id),
          ),
          if (i < plans.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// 1 lựa chọn gói.
class _PlanOption extends StatelessWidget {
  final PremiumPlan plan;
  final bool selected;
  final VoidCallback onTap;

  const _PlanOption({
    required this.plan,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isYearly = plan.months >= 12;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(MateRadius.card),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFFFEBF1) : Colors.white,
            borderRadius: BorderRadius.circular(MateRadius.card),
            border: Border.all(
              color: selected ? MateColors.pink : MateColors.border,
              width: selected ? 1.5 : 1,
            ),
            boxShadow: selected ? MateShadows.cta : MateShadows.soft,
          ),
          child: Row(
            children: [
              // Radio.
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? MateColors.pink : MateColors.rose,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          plan.label,
                          style: const TextStyle(
                            color: MateColors.plum,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (isYearly) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: MateColors.online.withAlpha(38),
                              borderRadius:
                                  BorderRadius.circular(MateRadius.pill),
                            ),
                            child: Text(
                              'Tiết kiệm ${plan.savingPercent}%',
                              style: const TextStyle(
                                color: MateColors.online,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isYearly
                          ? 'Thanh toán 1 lần, dùng trong 12 tháng'
                          : 'Thanh toán hàng tháng',
                      style: const TextStyle(
                        color: MateColors.rose,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                plan.priceLabel,
                style: const TextStyle(
                  color: MateColors.pinkDeep,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Card giới thiệu gói Premium (dùng ở màn hình mua).
class _PlanCard extends StatelessWidget {
  const _PlanCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFF3B69), Color(0xFFFFB1CB)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(MateRadius.cardLg),
        boxShadow: MateShadows.hero,
      ),
      child: Column(
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('👑', style: TextStyle(fontSize: 22)),
              SizedBox(width: 6),
              Text(
                'MATE Premium',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Một người đăng ký – Cả hai cùng tận hưởng',
            style: TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(51),
              borderRadius: BorderRadius.circular(MateRadius.card),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _formatVnd(PaymentService.premiumAmountVnd),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(width: 6),
                const Text(
                  '/tháng',
                  style: TextStyle(color: Colors.white70, fontSize: 14),
                ),              ],
            ),
          ),
          const SizedBox(height: 12),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '✨  VIP Daily Box: 15–25 xu/ngày\n'
              '🎁  Vật phẩm Pet hiếm & phụ kiện độc quyền\n'
              '📍  Theo dõi vị trí & trạng thái nâng cao\n'
              '🎬  Nhật ký video kỷ niệm chất lượng cao\n'
              '💞  Quyền lợi mở rộng dành cho cặp đôi',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                height: 1.7,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Card lịch sử thanh toán.
class _PaymentHistoryCard extends StatelessWidget {
  final List<OrderModel> orders;

  const _PaymentHistoryCard({required this.orders});

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) {
      return const SettingsCard(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              Icon(Icons.receipt_long_rounded,
                  size: 34, color: MateColors.rose),
              SizedBox(height: 8),
              Text(
                'Chưa có giao dịch nào',
                style: TextStyle(
                  color: MateColors.plum,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'Lịch sử thanh toán sẽ hiển thị ở đây sau khi bạn mua Premium.',
                textAlign: TextAlign.center,
                style: TextStyle(color: MateColors.rose, fontSize: 11.5),
              ),
            ],
          ),
        ),
      );
    }

    return SettingsCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (var i = 0; i < orders.length; i++) ...[
            if (i > 0)
              const Divider(height: 1, indent: 52, endIndent: 16),
            _OrderRow(order: orders[i]),
          ],
        ],
      ),
    );
  }
}

/// 1 dòng lịch sử giao dịch.
///
/// Bấm vào dòng ⇒ mở sheet chi tiết giao dịch (nếu có thông tin).
class _OrderRow extends StatelessWidget {
  final OrderModel order;

  const _OrderRow({required this.order});

  @override
  Widget build(BuildContext context) {
    final paid = order.isPaid;
    final pending = order.isPending;
    final date = order.paidAt ?? order.createdAt;

    return InkWell(
      onTap: () => _showOrderDetail(context),
      borderRadius: BorderRadius.circular(MateRadius.field),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: paid
                    ? MateColors.online.withAlpha(38)
                    : (pending
                        ? MateColors.warning.withAlpha(38)
                        : MateColors.fieldBg),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                paid
                    ? Icons.check_circle_rounded
                    : (pending
                        ? Icons.schedule_rounded
                        : Icons.cancel_rounded),
                size: 20,
                color: paid
                    ? MateColors.online
                    : (pending ? MateColors.warning : MateColors.rose),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        _formatVnd(order.paidAmount ?? order.amount),
                        style: const TextStyle(
                          color: MateColors.plum,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _StatusChip(status: order.status),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _formatDate(date),
                    style: const TextStyle(
                        color: MateColors.rose, fontSize: 11.5),
                  ),
                  if (order.transactionId != null &&
                      order.transactionId!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Mã GD: ${order.transactionId}',
                      style: const TextStyle(
                        color: MateColors.rose,
                        fontSize: 11,
                      ),
                    ),
                  ],
                  if (order.transferCode.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Nội dung CK: ${order.transferCode}',
                      style: const TextStyle(
                        color: MateColors.rose,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded,
                color: MateColors.rose, size: 20),
          ],
        ),
      ),
    );
  }

  /// Mở sheet chi tiết giao dịch.
  Future<void> _showOrderDetail(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _OrderDetailSheet(order: order),
    );
  }
}

/// Sheet chi tiết 1 giao dịch (số tiền, ngày, trạng thái, mã GD).
class _OrderDetailSheet extends StatelessWidget {
  final OrderModel order;

  const _OrderDetailSheet({required this.order});

  @override
  Widget build(BuildContext context) {
    final paid = order.isPaid;
    final pending = order.isPending;

    return Container(
      margin: const EdgeInsets.only(top: 60),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(MateRadius.cardLg),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: MateColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Chi tiết giao dịch',
              style: TextStyle(
                color: MateColors.plum,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Mã đơn: ${order.orderId}',
              style: const TextStyle(color: MateColors.rose, fontSize: 11.5),
            ),
            const SizedBox(height: 16),
            SettingsCard(
              child: Column(
                children: [
                  _InfoRow(
                    icon: Icons.payments_rounded,
                    label: 'Số tiền',
                    value: _formatVnd(order.paidAmount ?? order.amount),
                  ),
                  const Divider(height: 20),
                  _InfoRow(
                    icon: Icons.receipt_long_rounded,
                    label: 'Trạng thái',
                    value: _statusLabel(order.status),
                    valueColor: paid
                        ? MateColors.online
                        : (pending ? MateColors.warning : MateColors.rose),
                  ),
                  const Divider(height: 20),
                  _InfoRow(
                    icon: Icons.calendar_month_rounded,
                    label: 'Ngày tạo',
                    value: _formatDate(order.createdAt),
                  ),
                  if (order.paidAt != null) ...[
                    const Divider(height: 20),
                    _InfoRow(
                      icon: Icons.task_alt_rounded,
                      label: 'Ngày thanh toán',
                      value: _formatDate(order.paidAt!),
                    ),
                  ],
                  if (order.transactionId != null &&
                      order.transactionId!.isNotEmpty) ...[
                    const Divider(height: 20),
                    _InfoRow(
                      icon: Icons.numbers_rounded,
                      label: 'Mã giao dịch',
                      value: order.transactionId!,
                    ),
                  ],
                  if (order.transferCode.isNotEmpty) ...[
                    const Divider(height: 20),
                    _InfoRow(
                      icon: Icons.tag_rounded,
                      label: 'Nội dung CK',
                      value: order.transferCode,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Nhãn trạng thái giao dịch (dùng chung với chip).
String _statusLabel(String status) {
  switch (status) {
    case 'PAID':
      return 'Thành công';
    case 'PENDING':
      return 'Đang chờ';
    case 'CANCELLED':
      return 'Đã huỷ';
    case 'EXPIRED':
      return 'Đã hết hạn';
    default:
      return status;
  }
}

/// Chip trạng thái giao dịch.
class _StatusChip extends StatelessWidget {
  final String status;

  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    late final Color color;
    switch (status) {
      case 'PAID':
        color = MateColors.online;
        break;
      case 'PENDING':
        color = MateColors.warning;
        break;
      case 'CANCELLED':
        color = MateColors.rose;
        break;
      default:
        color = MateColors.rose;
    }
    final label = _statusLabel(status);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(38),
        borderRadius: BorderRadius.circular(MateRadius.pill),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Dòng thông tin (icon + label + value).
class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: MateColors.pink),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: MateColors.rose, fontSize: 13),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          textAlign: TextAlign.right,
          style: TextStyle(
            color: valueColor ?? MateColors.plum,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

/// Trạng thái lỗi khi đọc Firestore.
class _ErrorState extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 54, color: MateColors.rose),
            const SizedBox(height: 14),
            const Text(
              'Không tải được trạng thái Premium',
              style: TextStyle(
                color: MateColors.plum,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: MateColors.rose, fontSize: 12.5),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: onRetry,
                style: ElevatedButton.styleFrom(
                  backgroundColor: MateColors.pink,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: const StadiumBorder(),
                ),
                child: const Text(
                  '🔄 Thử lại',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================
// Helpers
// =============================================================

/// Format tiền — dùng chung `PremiumPricing.formatVnd` để mọi nơi
/// hiển thị giá giống hệt nhau.
String _formatVnd(int vnd) => PremiumPricing.formatVnd(vnd);

/// Gói Premium mà user hiện đang dùng.
///
/// Lấy từ đơn hàng ĐÃ THANH TOÁN gần nhất của chính user ⇒ phản ánh đúng
/// gói đã mua (tháng hay năm), không hardcode.
String _currentPlanLabel(PremiumStatus status) {
  final order = _latestPaidOrder(status);
  if (order == null) return 'MATE Premium';
  final plan = PremiumPricing.planFor(order.effectivePlanId);
  return 'MATE Premium · ${plan.label}';
}

/// Giá của gói đang dùng.
///
/// Nếu chưa có đơn nào ⇒ dùng giá gói theo tháng mặc định.
String _currentPlanPrice(PremiumStatus status) {
  final order = _latestPaidOrder(status);
  if (order == null) {
    return '${PremiumPricing.formatVnd(PremiumPricing.monthlyVnd)}/tháng';
  }
  final plan = PremiumPricing.planFor(order.effectivePlanId);
  return '${plan.priceLabel}${plan.periodLabel}';
}

/// Đơn hàng đã thanh toán gần nhất của user (null nếu chưa có).
OrderModel? _latestPaidOrder(PremiumStatus status) {
  final paid = status.paidOrders;
  if (paid.isEmpty) return null;
  return paid.first;
}

String _formatDate(DateTime dt) {
  return '${dt.day.toString().padLeft(2, '0')}/'
      '${dt.month.toString().padLeft(2, '0')}/${dt.year}';
}
