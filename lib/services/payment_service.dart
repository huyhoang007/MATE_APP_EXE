import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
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
  });

  bool get isPaid => status == 'PAID';
  bool get isPending => status == 'PENDING';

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
  static const int premiumAmountVnd = 29000;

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
  Future<OrderModel> createPremiumOrder({
    required String coupleId,
    int amount = premiumAmountVnd,
  }) async {
    final uid = AuthService.instance.uid;
    if (uid == null) throw const PaymentException('Chưa đăng nhập.');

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
      'amount':       amount,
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
    return snap.docs.map(OrderModel.fromDoc).toList();
  }

  // ── Hủy đơn chờ ─────────────────────────────────────────
  Future<void> cancelOrder(String orderId) async {
    await _db
        .collection('orders')
        .doc(orderId)
        .update({'status': 'CANCELLED'}).timeout(_timeout);
  }
}
