// ============================================================
// premium_service.dart — Nguồn sự thật DUY NHẤT về trạng thái Premium.
//
// VÌ SAO CẦN FILE NÀY?
// --------------------
// Trước đây trạng thái Premium được đọc ở nhiều nơi theo cách khác
// nhau:
//   • Profile tab đọc `coupleData.isPremium` (bool thô).
//   • Màn hình "Quản lý Premium" KHÔNG đọc gì cả → luôn hiện QR.
// ⇒ 2 nơi lệch trạng thái ⇒ user đã mua Premium vẫn thấy màn hình mua.
//
// FILE NÀY gom về 1 chỗ:
//   • `PremiumStatus` — kết quả đọc từ Firestore (đã xét hạn dùng).
//   • `PremiumService.fetchStatus(coupleId)` — đọc `couples/{code}` + đơn
//     hàng của chính user, trả về trạng thái đầy đủ.
//   • `PremiumService.watchStatus(coupleId)` — realtime, dùng để màn hình
//     tự cập nhật khi webhook SePay bật Premium.
//
// NGUỒN DỮ LIỆU (không tạo cấu trúc mới):
//   • `couples/{code}.isPremium`            — backend bật (bool)
//   • `couples/{code}.premiumActivatedAt`   — ngày kích hoạt
//   • `couples/{code}.premiumExpiresAt`     — ngày hết hạn
//   • `orders/{id}` (userId = mình)         — lịch sử thanh toán
//
// [BẢO MẬT] Lịch sử thanh toán CHỈ đọc đơn có `userId == uid hiện tại`
// (Firestore Rules cũng chặn: `resource.data.userId == request.auth.uid`).
// ============================================================

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/couple_model.dart';
import '../models/premium_policy.dart';
import 'couple_service.dart';
import 'payment_service.dart';

/// Trạng thái Premium của cặp đôi — đã xét cả hạn dùng.
///
/// [QUAN TRỌNG] Mọi quyết định "có Premium hay không" đều delegate về
/// `CoupleData` (nguồn sự thật duy nhất, dùng chung với Profile tab).
/// ⇒ Profile tab và màn hình này KHÔNG THỂ lệch trạng thái.
class PremiumStatus {
  /// `couples/{code}.isPremium` — backend đã bật hay chưa.
  final bool isPremium;

  /// Ngày kích hoạt (null nếu backend chưa ghi).
  final DateTime? activatedAt;

  /// Ngày hết hạn (null = bật thủ công, không có hạn).
  final DateTime? expiresAt;

  /// Lịch sử đơn hàng của CHÍNH user hiện tại (mới nhất trước).
  final List<OrderModel> orders;

  /// Lỗi khi đọc (null = đọc thành công).
  final Object? error;

  const PremiumStatus({
    this.isPremium = false,
    this.activatedAt,
    this.expiresAt,
    this.orders = const [],
    this.error,
  });

  /// Dựng `PremiumStatus` từ `CoupleData` — dùng chung đúng 1 logic.
  ///
  /// [couple] — dữ liệu `couples/{code}` đã parse.
  /// [orders] — lịch sử đơn hàng của chính user hiện tại.
  factory PremiumStatus.fromCouple(
    CoupleData couple, {
    List<OrderModel> orders = const [],
  }) {
    return PremiumStatus(
      isPremium: couple.isPremium,
      activatedAt: couple.premiumActivatedAt,
      expiresAt: couple.premiumExpiresAt,
      orders: orders,
    );
  }

  /// Bản sao với các field được override.
  ///
  /// Dùng khi realtime snapshot về ⇒ giữ nguyên lịch sử đơn hàng đã tải
  /// mà không phải viết lại logic Premium ở nhiều nơi.
  ///
  /// [error] mặc định giữ nguyên giá trị cũ; truyền `clearError: true` để
  /// xóa (dùng khi realtime snapshot về ⇒ lỗi tạm thời đã hết).
  PremiumStatus copyWith({
    bool? isPremium,
    DateTime? activatedAt,
    DateTime? expiresAt,
    List<OrderModel>? orders,
    Object? error,
    bool clearError = false,
  }) {
    return PremiumStatus(
      isPremium: isPremium ?? this.isPremium,
      activatedAt: activatedAt ?? this.activatedAt,
      expiresAt: expiresAt ?? this.expiresAt,
      orders: orders ?? this.orders,
      error: clearError ? null : (error ?? this.error),
    );
  }

  /// Premium đang có hiệu lực (đã bật VÀ chưa hết hạn).
  ///
  /// [QUAN TRỌNG] Đây là điều kiện DUY NHẤT quyết định hiện màn hình
  /// "Quản lý Premium" (thông tin gói) hay màn hình mua (QR).
  ///
  /// Logic được delegate 100% về `PremiumPolicy` — cùng hàm mà
  /// `CoupleData.hasActivePremium` dùng ⇒ Profile tab và màn hình này
  /// luôn cho kết quả giống hệt nhau.
  bool get hasActivePremium =>
      PremiumPolicy.hasActivePremium(isPremium, expiresAt);

  /// Đã bật nhưng hết hạn ⇒ cần gia hạn / mua lại.
  bool get isExpired => PremiumPolicy.isExpired(isPremium, expiresAt);

  /// Số ngày còn lại (0 nếu hết hạn, null nếu không có hạn dùng).
  int? get daysRemaining => PremiumPolicy.daysRemaining(expiresAt);

  /// Sắp hết hạn (≤ 7 ngày) ⇒ hiện cảnh báo gia hạn.
  bool get isExpiringSoon => PremiumPolicy.isExpiringSoon(isPremium, expiresAt);

  /// Các đơn đã thanh toán thành công (lịch sử giao dịch).
  List<OrderModel> get paidOrders =>
      orders.where((o) => o.isPaid).toList(growable: false);

  /// Đơn đang chờ thanh toán.
  List<OrderModel> get pendingOrders =>
      orders.where((o) => o.isPending).toList(growable: false);
}

class PremiumService {
  PremiumService._();
  static final PremiumService instance = PremiumService._();

  /// Đọc trạng thái Premium + lịch sử thanh toán (1 lần).
  ///
  /// [coupleId] — doc `couples/{code}` cần kiểm tra.
  ///
  /// KHÔNG ném lỗi ra ngoài: nếu đọc lỗi thì trả về status có `error`
  /// để UI hiển thị trạng thái lỗi thay vì crash.
  Future<PremiumStatus> fetchStatus(String coupleId) async {
    try {
      final couple = await CoupleService.instance.getOnce(coupleId);
      if (couple == null) {
        return const PremiumStatus(
          error: 'Không tìm thấy thông tin cặp đôi.',
        );
      }

      // Lịch sử thanh toán — lỗi riêng không làm hỏng trạng thái Premium.
      List<OrderModel> orders = const [];
      try {
        orders = await PaymentService.instance.fetchMyOrders(coupleId);
      } catch (_) {
        orders = const [];
      }

      return PremiumStatus.fromCouple(couple, orders: orders);
    } catch (e) {
      return PremiumStatus(error: e);
    }
  }

  /// Theo dõi trạng thái Premium realtime.
  ///
  /// Dùng `snapshots()` của `couples/{code}` ⇒ khi backend webhook bật
  /// Premium, UI tự cập nhật mà không cần user tải lại trang.
  ///
  /// Lịch sử đơn hàng không theo dõi realtime (chỉ lấy 1 lần) vì
  /// không cần thiết — đơn đã PAID thì `couples/{code}` cũng đã đổi.
  Stream<PremiumStatus> watchStatus(String coupleId) {
    return FirebaseFirestore.instance
        .collection('couples')
        .doc(coupleId)
        .snapshots()
        .map((snap) {
      // Parse qua `CoupleData.fromDoc` ⇒ CÙNG logic parse với Profile tab.
      final couple = CoupleData.fromDoc(
        snap,
        currentUid: null,
      );
      return PremiumStatus.fromCouple(couple);
    });
  }
}
