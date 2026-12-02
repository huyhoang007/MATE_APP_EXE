import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/premium_purchase_policy.dart';
import '../models/premium_pricing.dart';
import 'auth_service.dart';

/// ============================================================
/// PaymentService — Tạo đơn thanh toán VietQR qua SePay
///
/// Firestore: orders/{orderId}
///   {
///     userId:        String   (uid của người mua)
///     coupleId:      String   (couple doc id)
///     type:          'premium' | 'coins' | ...
///     amount:        int      (VNĐ)
///     transferCode:  String   (CE + 6 ký tự, VD: CEA3B2Z9)
///     status:        'PENDING' | 'PAID' | 'EXPIRED' | 'CANCELLED'
///     createdAt:     Timestamp
///     paidAt:        Timestamp?
///     transactionId: String?  (sepay transaction id)
///     paidAmount:    int?     (thực nhận)
///   }
///
/// QR URL: https://qr.sepay.vn/img?acc=...&bank=BIDV&amount=...&des=...
/// ============================================================

class OrderModel {
  final String orderId;
  final String userId;
  final String coupleId;
  final String type;
  final int amount;
  final String transferCode;
  final String status;
  final DateTime createdAt;
  final DateTime? paidAt;
  final String? transactionId;
  final int? paidAmount;

  /// Mã gói đã mua: 'monthly' | 'yearly' (null = mặc định 'monthly').
  ///
  /// Backend đọc field này để tính `premiumExpiresAt`.
  final String? planId;

  /// Gói này kéo dài bao nhiêu tháng (1 = tháng, 12 = năm).
  ///
  /// Backend đọc field này để tính `premiumExpiresAt`.
  final int? months;

  const OrderModel({
    required this.orderId,
    required this.userId,
    required this.coupleId,
    required this.type,
    required this.amount,
    required this.transferCode,
    required this.status,
    required this.createdAt,
    this.paidAt,
    this.transactionId,
    this.paidAmount,
    this.planId,
    this.months,
  });

  bool get isPaid => status == 'PAID';
  bool get isPending => status == 'PENDING';

  /// Gói đã mua (fallback về 'monthly' cho đơn cũ không có field).
  String get effectivePlanId => planId ?? PremiumPricing.plans.first.id;

  /// Số tháng gói đã mua (fallback 1 cho đơn cũ không có field).
  int get effectiveMonths => months ?? PremiumPricing.monthlyMonths;

  /// Tên gói đã mua để hiển thị: "Theo tháng" / "Theo năm".
  String get planLabel => PremiumPricing.planFor(effectivePlanId).label;

  factory OrderModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> snap) {
    final d = snap.data() ?? {};
    return OrderModel(
      orderId:       snap.id,
      userId:        (d['userId'] as String?) ?? '',
      coupleId:      (d['coupleId'] as String?) ?? '',
      type:          (d['type'] as String?) ?? 'premium',
      amount:        ((d['amount'] as num?)?.toInt()) ?? 0,
      transferCode:  (d['transferCode'] as String?) ?? '',
      status:        (d['status'] as String?) ?? 'PENDING',
      createdAt:     (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      paidAt:        (d['paidAt'] as Timestamp?)?.toDate(),
      transactionId: d['transactionId'] as String?,
      paidAmount:    (d['paidAmount'] as num?)?.toInt(),
      planId:        d['planId'] as String?,
      months:        (d['months'] as num?)?.toInt(),
    );
  }
}

class PaymentException implements Exception {
  final String message;
  const PaymentException(this.message);
  @override
  String toString() => message;
}

class PaymentService {
  PaymentService._();
  static final PaymentService instance = PaymentService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  static const Duration _timeout = Duration(seconds: 15);

  // ── SePay config ─────────────────────────────────────────
  static const String _vaAccount   = '96247COSTUMEEVENT';
  static const String _bankCode    = 'BIDV';
  static const String _qrBaseUrl   = 'https://qr.sepay.vn/img';

  // ── Giá gói Premium (VNĐ) ────────────────────────────────
  //
  // [NGUỒN SỰ THẬT] Giá nằm trong `PremiumPricing` — dùng chung với mọi
  // màn hình hiển thị giá (màn hình gói, màn hình quản lý, paywall).
  // ⇒ màn hình gói và QR thanh toán KHÔNG THỂ lệch nhau.
  static const int premiumAmountVnd = PremiumPricing.monthlyVnd;

  // ── Random transfer code ──────────────────────────────────
  /// Tạo mã chuyển khoản dạng CE + 6 ký tự alphanumeric in hoa
  /// Ví dụ: CEA3B2Z9, CE1K9X2F
  static String _generateTransferCode() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rng = Random.secure();
    final suffix = List.generate(6, (_) => chars[rng.nextInt(chars.length)]).join();
    return 'CE$suffix';
  }

  // ── Tạo đơn hàng mới ─────────────────────────────────────
  /// Tạo document trong Firestore và trả về OrderModel.
  /// Client chỉ được tạo với status = 'PENDING' (enforce bởi Firestore Rules).
  ///
  /// [planId] — 'monthly' (29.000đ) | 'yearly' (299.000đ).
  ///
  /// [amount] — ghi đè số tiền. Mặc định lấy theo [planId] từ
  /// `PremiumPricing` ⇒ **QR và màn hình hiển thị giá luôn khớp**.
  ///
  /// Đơn lưu thêm `planId` + `months` ⇒ backend biết cần bật Premium bao
  /// lâu (1 tháng hay 12 tháng) mà không phải đoán.
  ///
  /// [KIỂM TRA] Chỉ cho tạo đơn khi tài khoản ĐÃ liên kết email.
  /// Đây là lớp bảo vệ CUỐI CÙNG (defense in depth): dù UI có sót,
  /// đơn vẫn không tạo được ⇒ không có giao dịch "mua Premium" từ
  /// tài khoản ẩn danh.
  Future<OrderModel> createPremiumOrder({
    required String coupleId,
    String planId = 'monthly',
    int? amount,
  }) async {
    final uid = AuthService.instance.uid;
    if (uid == null) throw const PaymentException('Chưa đăng nhập.');

    // Chặn tài khoản chưa liên kết email.
    final check = checkPurchaseAllowed(
      linkedEmail: AuthService.instance.linkedEmail,
      isGuest: AuthService.instance.isGuest,
    );
    if (check.isBlocked) {
      throw PaymentException(
        check.message ?? 'Tài khoản chưa đăng ký email.',
      );
    }

    final plan = PremiumPricing.planFor(planId);
    final orderAmount = amount ?? plan.amountVnd;

    // Sinh transferCode và đảm bảo unique (retry tối đa 5 lần)
    //
    // [QUAN TRỌNG] Query phải có filter `userId` — Firestore Rules chỉ cho
    // đọc đơn của chính mình (`resource.data.userId == request.auth.uid`).
    // Query chỉ filter `transferCode` sẽ bị PERMISSION_DENIED vì rules
    // không thể chứng minh kết quả chỉ chứa đơn của user hiện tại.
    String transferCode = _generateTransferCode();
    for (int attempt = 0; attempt < 5; attempt++) {
      final existing = await _db
          .collection('orders')
          .where('userId', isEqualTo: uid)
          .where('transferCode', isEqualTo: transferCode)
          .limit(1)
          .get()
          .timeout(_timeout);
      if (existing.docs.isEmpty) break;
      transferCode = _generateTransferCode(); // thử lại
    }

    final docRef = _db.collection('orders').doc();
    final data = {
      'userId':       uid,
      'coupleId':     coupleId,
      'type':         'premium',
      'amount':       orderAmount,
      'planId':       plan.id,
      'months':       plan.months,
      // Email đã liên kết ⇒ backend gửi hoá đơn / thông báo thanh toán.
      'email':        AuthService.instance.linkedEmail,
      'transferCode': transferCode,
      'status':       'PENDING',
      'createdAt':    FieldValue.serverTimestamp(),
    };

    await docRef.set(data).timeout(_timeout);

    // Đọc lại để lấy server timestamp
    final snap = await docRef.get().timeout(_timeout);
    return OrderModel.fromDoc(snap);
  }

  // ── Stream lắng nghe realtime ─────────────────────────────
  /// Lắng nghe document đơn hàng realtime.
  /// Khi status đổi thành 'PAID', UI tự động cập nhật.
  Stream<OrderModel> watchOrder(String orderId) {
    return _db
        .collection('orders')
        .doc(orderId)
        .snapshots()
        .map(OrderModel.fromDoc);
  }

  // ── Tạo QR URL ───────────────────────────────────────────
  /// URL ảnh QR VietQR từ SePay
  static String buildQrUrl({
    required int amount,
    required String transferCode,
  }) {
    final uri = Uri.parse(_qrBaseUrl).replace(queryParameters: {
      'acc':    _vaAccount,
      'bank':   _bankCode,
      'amount': amount.toString(),
      'des':    transferCode,
      'template': 'compact',
    });
    return uri.toString();
  }

  // ── Lấy đơn hàng gần nhất (1 lần, không realtime) ────────
  Future<List<OrderModel>> fetchMyOrders(String coupleId) async {
    final uid = AuthService.instance.uid;
    if (uid == null) return [];
    final snap = await _db
        .collection('orders')
        .where('userId', isEqualTo: uid)
        .where('coupleId', isEqualTo: coupleId)
        .orderBy('createdAt', descending: true)
        .limit(10)
        .get()
        .timeout(_timeout);
    // Lọc lần 2 ở client (defense-in-depth): Firestore Rules chỉ cho đọc
    // đơn của chính mình, nhưng nếu Rules lỏng lẻo hơn thì UI vẫn không
    // bao giờ hiển thị giao dịch của người khác.
    return onlyOwnedBy(snap.docs.map(OrderModel.fromDoc).toList(), uid);
  }

  /// Chỉ giữ lại các đơn thuộc về [uid].
  ///
  /// [BẢO MẬT] Yêu cầu: "Only show payment history belonging to the
  /// authenticated user". Firestore query đã filter theo `userId`, nhưng
  /// hàm này bảo đảm điều đó ở tầng UI dù Rules có lỏng lẻo thế nào.
  ///
  /// Trả về mảng rỗng nếu [uid] null/rỗng ⇒ không xem được đơn nào.
  static List<OrderModel> onlyOwnedBy(List<OrderModel> orders, String? uid) {
    if (uid == null || uid.isEmpty) return const [];
    return orders.where((o) => o.userId == uid).toList(growable: false);
  }

  // ── Hủy đơn chờ ─────────────────────────────────────────
  Future<void> cancelOrder(String orderId) async {
    await _db
        .collection('orders')
        .doc(orderId)
        .update({'status': 'CANCELLED'}).timeout(_timeout);
  }
}
