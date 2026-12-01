// ============================================================
// LocationSharingService - Chia sẻ vị trí thời gian thực giữa 2 người.
//
// VÌ SAO CẦN FILE NÀY?
// --------------------
// Trước đây MapTab ghi thẳng `couples/{code}.members.{uid}.location` mỗi
// lần mở app. Hậu quả:
//   • Không có trạng thái bật/tắt → không rút lại được vị trí.
//   • Không có cơ chế tạm dừng.
//   • `members.*.location` nằm trong doc `couples/{code}` vốn được bảo vệ
//     rất lỏng (`allow read: if isSignedIn()`) ⇒ vị trí có thể bị đọc bởi
//     tài khoản ngoài cặp đôi nếu biết mã.
//
// THIẾT KẾ MỚI
// -------------
//   couples/{code}/locationSharing/{uid}
//     {
//       userId: String,
//       partnerId: String?,          // uid người yêu
//       status: 'enabled' | 'paused' | 'disabled',
//       pauseMode: 'duration' | 'untilManual' | null,
//       pauseUntil: Timestamp | null,
//       resumeOnExpiry: bool,        // false = user đã TẮT HẲN trong lúc pause
//       lat: double | null,
//       lng: double | null,
//       accuracy: double | null,
//       enabledAt: Timestamp,
//       lastUpdatedAt: Timestamp,    // lần cuối có vị trí thật
//       updatedAt: Timestamp,        // serverTimestamp — mốc conflict
//       version: int,                // tăng mỗi lần ghi
//     }
//
// DocId = uid ⇒ mỗi người có đúng 1 bản ghi trạng thái chia sẻ.
//
// BACKEND LÀ NGUỒN SỰ THẬT
// --------------------------
//   • Trạng thái nằm trên Firestore, không phải bộ đếm trên máy.
//   • Firestore Rules chặn ghi tọa độ mới khi đang `paused` và thời hạn
//     chưa hết (xem `firestore.rules` → `locationSharing`).
//   • Rules cũng chặn ghi vị trí nếu user đã tắt hẳn.
//   • Chỉ thành viên đã ghép đôi được đọc; chỉ chủ sở hữu được ghi.
//
// XỬ LÝ TRANH CHẤP
// ----------------
//   Mọi thay đổi trạng thái đi qua `runTransaction` → đọc lại bản mới nhất,
//   tăng `version`, rồi ghi. Firestore tự retry khi có conflict ⇒ 2 thiết bị
//   cùng đổi trạng thái vẫn không làm hỏng dữ liệu.
//
// AUTO-RESUME
// -----------
//   Khi `pauseUntil` đã qua và `resumeOnExpiry == true`, service tự ghi
//   `status = 'enabled'`. Nếu user đã tắt hẳn (`resumeOnExpiry = false`)
//   thì KHÔNG bao giờ tự bật lại.
// ============================================================

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart' as geo;

import 'auth_service.dart';

// ============================================================
// ENUM
// ============================================================

/// Trạng thái chia sẻ vị trí của 1 người.
enum LocationSharingStatus {
  /// Đang chia sẻ bình thường.
  enabled,

  /// Đang tạm dừng (có thể tự kích hoạt lại khi hết hạn).
  paused,

  /// Đã tắt hoàn toàn — không bao giờ tự bật lại.
  disabled;

  static LocationSharingStatus parse(String? raw) {
    switch (raw) {
      case 'enabled':
        return LocationSharingStatus.enabled;
      case 'paused':
        return LocationSharingStatus.paused;
      default:
        return LocationSharingStatus.disabled;
    }
  }

  String get wire => name;
}

/// Cách tạm dừng.
enum LocationPauseMode {
  /// Tạm dừng trong một khoảng thời gian (15 phút / 1 giờ).
  duration,

  /// Tạm dừng cho tới khi user chủ động bật lại.
  untilManual;

  static LocationPauseMode? parse(String? raw) {
    switch (raw) {
      case 'duration':
        return LocationPauseMode.duration;
      case 'untilManual':
        return LocationPauseMode.untilManual;
      default:
        return null;
    }
  }

  String get wire => name;
}

/// Trạng thái hiển thị trong UI (gộp trạng thái backend + quyền GPS).
enum LocationShareUiState {
  /// Chưa ghép đôi → không thể chia sẻ.
  unpaired,

  /// Đang tắt chia sẻ.
  off,

  /// Đang chia sẻ vị trí.
  sharing,

  /// Đang tạm dừng chia sẻ.
  paused,

  /// Chưa được cấp quyền truy cập vị trí.
  permissionDenied,

  /// Dịch vụ GPS đang tắt.
  gpsDisabled,

  /// Lỗi không xác định.
  error,
}

/// Lỗi nghiệp vụ có message tiếng Việt thân thiện.
class LocationSharingException implements Exception {
  final String message;
  const LocationSharingException(this.message);
  @override
  String toString() => message;
}

// ============================================================
// MODEL
// ============================================================

/// Bản ghi trạng thái chia sẻ vị trí của 1 người trong 1 cặp đôi.
class LocationSharingRecord {
  /// UID của chủ sở hữu bản ghi.
  final String userId;

  /// UID của người yêu (null nếu chưa ghép đôi).
  final String? partnerId;

  final LocationSharingStatus status;
  final LocationPauseMode? pauseMode;

  /// Thời điểm hết hạn tạm dừng (null = tạm dừng vô thời hạn).
  final DateTime? pauseUntil;

  /// True = khi hết hạn sẽ tự bật lại.
  /// False = user đã tắt hẳn trong lúc tạm dừng → KHÔNG tự bật lại.
  final bool resumeOnExpiry;

  final double? lat;
  final double? lng;
  final double? accuracy;

  /// Lúc bật chia sẻ.
  final DateTime? enabledAt;

  /// Lần cuối có vị trí thật.
  final DateTime? lastUpdatedAt;

  /// Lần ghi trạng thái gần nhất (server timestamp).
  final DateTime? updatedAt;

  /// Bộ đếm version — tăng mỗi lần ghi, dùng để phát hiện conflict.
  final int version;

  const LocationSharingRecord({
    required this.userId,
    this.partnerId,
    this.status = LocationSharingStatus.disabled,
    this.pauseMode,
    this.pauseUntil,
    this.resumeOnExpiry = true,
    this.lat,
    this.lng,
    this.accuracy,
    this.enabledAt,
    this.lastUpdatedAt,
    this.updatedAt,
    this.version = 0,
  });

  /// Có tọa độ hợp lệ không (0,0 là "không có vị trí").
  bool get hasValidLocation =>
      lat != null && lng != null && !(lat == 0 && lng == 0);

  bool get isEnabled => status == LocationSharingStatus.enabled;
  bool get isPaused => status == LocationSharingStatus.paused;
  bool get isDisabled => status == LocationSharingStatus.disabled;

  /// Tạm dừng đã hết hạn chưa.
  bool get pauseExpired {
    final until = pauseUntil;
    if (until == null) return false;
    return !until.isAfter(DateTime.now());
  }

  /// Còn lại bao lâu nữa thì hết hạn tạm dừng (null = không có hạn).
  Duration? get remainingPause {
    if (status != LocationSharingStatus.paused) return null;
    final until = pauseUntil;
    if (until == null) return null;
    final left = until.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Đang chia sẻ thực sự ở thời điểm hiện tại.
  ///
  /// Chỉ `enabled` mới tính là đang chia sẻ. Khi `paused` (kể cả đã hết
  /// hạn nhưng chưa kịp auto-resume) vẫn KHÔNG chia sẻ — tới khi service
  /// ghi lại `enabled`.
  bool get isSharingNow => status == LocationSharingStatus.enabled;

  /// Có được hiển thị vị trí lên bản đồ của người kia không.
  ///
  /// Khi đang tạm dừng → KHÔNG hiển thị (đồng thời Rules chặn ghi tọa độ
  /// mới ⇒ B không nhận được vị trí mới).
  bool get isVisibleToPartner => isSharingNow && hasValidLocation;

  /// Có nên tự bật lại không (pause đã hết hạn + user chưa tắt hẳn).
  bool get shouldAutoResume =>
      isPaused && resumeOnExpiry && pauseExpired;

  factory LocationSharingRecord.fromMap(
    Map<String, dynamic> data, {
    required String uid,
  }) {
    DateTime? readTs(Object? v) {
      if (v is Timestamp) return v.toDate();
      if (v is DateTime) return v;
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    return LocationSharingRecord(
      userId: (data['userId'] as String?) ?? uid,
      partnerId: data['partnerId'] as String?,
      status: LocationSharingStatus.parse(data['status'] as String?),
      pauseMode: LocationPauseMode.parse(data['pauseMode'] as String?),
      pauseUntil: readTs(data['pauseUntil']),
      resumeOnExpiry: (data['resumeOnExpiry'] as bool?) ?? true,
      lat: (data['lat'] as num?)?.toDouble(),
      lng: (data['lng'] as num?)?.toDouble(),
      accuracy: (data['accuracy'] as num?)?.toDouble(),
      enabledAt: readTs(data['enabledAt']),
      lastUpdatedAt: readTs(data['lastUpdatedAt']),
      updatedAt: readTs(data['updatedAt']),
      version: (data['version'] as num?)?.toInt() ?? 0,
    );
  }

  /// Chuyển sang map để ghi lên Firestore.
  ///
  /// Field null được BỎ QUA (không ghi key) — quan trọng vì Firestore Rules
  /// dùng `'pauseUntil' in resource.data` để phân biệt "đã tạm dừng" với
  /// "chưa từng tạm dừng".
  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      if (partnerId != null) 'partnerId': partnerId,
      'status': status.wire,
      if (pauseMode != null) 'pauseMode': pauseMode!.wire,
      if (pauseUntil != null) 'pauseUntil': Timestamp.fromDate(pauseUntil!),
      'resumeOnExpiry': resumeOnExpiry,
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      if (accuracy != null) 'accuracy': accuracy,
      if (enabledAt != null) 'enabledAt': Timestamp.fromDate(enabledAt!),
      if (lastUpdatedAt != null)
        'lastUpdatedAt': Timestamp.fromDate(lastUpdatedAt!),
      'updatedAt': FieldValue.serverTimestamp(),
      'version': version,
    };
  }
}

// ============================================================
// SERVICE
// ============================================================

class LocationSharingService {
  LocationSharingService._();
  static final LocationSharingService instance = LocationSharingService._();

  static const String _sub = 'locationSharing';
  static const Duration _timeout = Duration(seconds: 12);

  /// Firestore khởi tạo lazily (guest mode / unit test không có Firebase).
  FirebaseFirestore? _db;
  FirebaseFirestore? get _firestore {
    if (_db != null) return _db;
    try {
      _db = FirebaseFirestore.instance;
      return _db;
    } catch (_) {
      return null;
    }
  }

  // ---------- State trong RAM ----------

  /// Trạng thái chia sẻ của CHÍNH mình.
  final ValueNotifier<LocationSharingRecord?> myRecord =
      ValueNotifier<LocationSharingRecord?>(null);

  /// Trạng thái chia sẻ của người yêu.
  final ValueNotifier<LocationSharingRecord?> partnerRecord =
      ValueNotifier<LocationSharingRecord?>(null);

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _mySub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _partnerSub;

  /// Stream broadcast dùng chung cho trạng thái của chính mình.
  StreamController<LocationSharingRecord?>? _myController;

  /// Stream broadcast dùng chung cho trạng thái của người yêu.
  StreamController<LocationSharingRecord?>? _partnerController;

  /// Callback tùy chọn của các listener stream "của tôi".
  final List<void Function(LocationSharingRecord? record)> _myCallbacks = [];

  String? _myCoupleId;
  String? _myUid;
  String? _partnerCoupleId;
  String? _partnerUid;

  // ==========================================================
  // QUYỀN TRUY CẬP
  // ==========================================================

  /// Kiểm tra dịch vụ GPS + quyền, tự xin quyền nếu cần.
  ///
  /// Trả về quyền sau khi xử lý. Không ném lỗi.
  static Future<geo.LocationPermission> ensurePermission() async {
    try {
      if (!await geo.Geolocator.isLocationServiceEnabled()) {
        return geo.LocationPermission.denied;
      }
      var permission = await geo.Geolocator.checkPermission();
      if (permission == geo.LocationPermission.denied) {
        permission = await geo.Geolocator.requestPermission();
      }
      return permission;
    } catch (_) {
      return geo.LocationPermission.unableToDetermine;
    }
  }

  /// Dịch vụ GPS có đang bật không.
  static Future<bool> isGpsEnabled() async {
    try {
      return await geo.Geolocator.isLocationServiceEnabled();
    } catch (_) {
      return false;
    }
  }

  /// Có được phép đọc vị trí không.
  static bool permissionGrantsLocation(geo.LocationPermission p) =>
      p == geo.LocationPermission.always ||
      p == geo.LocationPermission.whileInUse;

  /// Lấy vị trí hiện tại (null nếu không lấy được).
  static Future<geo.Position?> currentPosition() async {
    try {
      return await geo.Geolocator.getCurrentPosition(
        locationSettings: const geo.LocationSettings(
          accuracy: geo.LocationAccuracy.high,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  // ==========================================================
  // ĐỌC
  // ==========================================================

  DocumentReference<Map<String, dynamic>> _ref(
    String coupleId,
    String uid,
  ) {
    final db = _firestore;
    if (db == null) {
      throw const LocationSharingException(
          'Chưa kết nối được máy chủ. Vui lòng kiểm tra mạng.');
    }
    return db.collection('couples').doc(coupleId).collection(_sub).doc(uid);
  }

  /// Stream trạng thái chia sẻ của chính mình (realtime).
  ///
  /// [FIX] Nhiều màn hình có thể cùng theo dõi (MapTab + MapSettingsSheet).
  /// Trước đây mỗi lần gọi đều huỷ subscription cũ → màn mới mở là màn
  /// cũ mất dữ liệu. Nay dùng 1 stream broadcast dùng chung + đếm số
  /// listener, chỉ huỷ khi không còn ai nghe.
  ///
  /// Trả về stream để UI dùng `StreamBuilder`, đồng thời service tự cập
  /// nhật [myRecord] để các màn khác đọc được.
  Stream<LocationSharingRecord?> watchMyRecord(
    String coupleId,
    String uid, {
    void Function(LocationSharingRecord? record)? onRecord,
  }) {
    // Đổi cặp đôi / đổi user → reset state cũ.
    if (_myCoupleId != coupleId || _myUid != uid) {
      _myCoupleId = coupleId;
      _myUid = uid;
      myRecord.value = null;
    }

    final db = _firestore;
    if (db == null || coupleId.isEmpty || uid.isEmpty) {
      return const Stream.empty();
    }

    // Stream broadcast dùng chung cho cặp (coupleId, uid) hiện tại.
    _myController ??= StreamController<LocationSharingRecord?>.broadcast(
      onListen: _ensureMySubscription,
      onCancel: _maybeCancelMySubscription,
    );

    // Gộp callback vào danh sách (mỗi listener có callback riêng).
    if (onRecord != null) {
      _myCallbacks.add(onRecord);
    }

    return _myController!.stream;
  }

  /// Bảo đảm đang có subscription tới Firestore cho stream của tôi.
  void _ensureMySubscription() {
    if (_mySub != null) return;
    final db = _firestore;
    final coupleId = _myCoupleId;
    final uid = _myUid;
    if (db == null || coupleId == null || uid == null) return;

    _mySub = _ref(coupleId, uid).snapshots().listen(
          (snap) {
            final record = (snap.exists && snap.data() != null)
                ? LocationSharingRecord.fromMap(snap.data()!, uid: uid)
                : null;
            myRecord.value = record;
            _myController?.add(record);
            for (final cb in List.of(_myCallbacks)) {
              cb(record);
            }
            _maybeAutoResume(coupleId, uid, record);
          },
          onError: (Object _) {
            // Lỗi mạng → giữ state cũ, không crash UI.
            _myController?.add(myRecord.value);
          },
        );
  }

  /// Huỷ subscription Firestore khi không còn màn hình nào theo dõi.
  void _maybeCancelMySubscription() {
    if (_myController?.hasListener ?? false) return;
    unawaited(_mySub?.cancel());
    _mySub = null;
    _myCallbacks.clear();
  }

  /// Stream trạng thái chia sẻ của người yêu (realtime).
  ///
  /// [FIX] Dùng chung 1 subscription cho nhiều listener (như trên).
  Stream<LocationSharingRecord?> watchPartnerRecord(
    String coupleId,
    String partnerUid,
  ) {
    final db = _firestore;
    if (db == null || coupleId.isEmpty || partnerUid.isEmpty) {
      partnerRecord.value = null;
      return const Stream.empty();
    }

    _partnerCoupleId = coupleId;

    // Đổi người yêu → huỷ stream cũ, tạo stream mới.
    if (_partnerUid != partnerUid) {
      _partnerUid = partnerUid;
      _partnerController?.close();
      _partnerController = null;
      unawaited(_partnerSub?.cancel());
      _partnerSub = null;
    }

    _partnerController ??= StreamController<LocationSharingRecord?>.broadcast(
      onListen: _ensurePartnerSubscription,
      onCancel: _maybeCancelPartnerSubscription,
    );

    return _partnerController!.stream;
  }

  /// Bảo đảm đang có subscription tới Firestore cho stream người yêu.
  void _ensurePartnerSubscription() {
    if (_partnerSub != null) return;
    final db = _firestore;
    final coupleId = _partnerCoupleId;
    final partnerUid = _partnerUid;
    if (db == null || coupleId == null || partnerUid == null) return;

    _partnerSub = _ref(coupleId, partnerUid).snapshots().listen(
          (snap) {
            final record = (snap.exists && snap.data() != null)
                ? LocationSharingRecord.fromMap(snap.data()!, uid: partnerUid)
                : null;
            partnerRecord.value = record;
            _partnerController?.add(record);
          },
          onError: (Object _) {
            _partnerController?.add(partnerRecord.value);
          },
        );
  }

  /// Huỷ subscription Firestore khi không còn ai nghe.
  void _maybeCancelPartnerSubscription() {
    if (_partnerController?.hasListener ?? false) return;
    unawaited(_partnerSub?.cancel());
    _partnerSub = null;
  }

  /// Đọc 1 lần trạng thái chia sẻ.
  Future<LocationSharingRecord?> fetchRecord(
    String coupleId,
    String uid,
  ) async {
    if (coupleId.isEmpty || uid.isEmpty) return null;
    try {
      final snap = await _ref(coupleId, uid).get().timeout(_timeout);
      if (!snap.exists || snap.data() == null) return null;
      return LocationSharingRecord.fromMap(snap.data()!, uid: uid);
    } catch (_) {
      return null;
    }
  }

  // ==========================================================
  // GHI TRẠNG THÁI
  // ==========================================================

  /// Bật chia sẻ vị trí.
  ///
  /// Yêu cầu: đã ghép đôi ([partnerId] khác null), có quyền GPS và lấy
  /// được vị trí. Ghi `status = 'enabled'` + tọa độ hiện tại.
  ///
  /// Trả về `LocationSharingRecord` sau khi ghi, hoặc ném
  /// [LocationSharingException] với message tiếng Việt.
  Future<LocationSharingRecord> enableSharing({
    required String coupleId,
    required String uid,
    required String partnerId,
  }) async {
    if (coupleId.isEmpty || uid.isEmpty) {
      throw const LocationSharingException('Chưa vào phòng cặp đôi.');
    }
    if (partnerId.isEmpty) {
      throw const LocationSharingException(
          'Bạn cần ghép đôi trước khi chia sẻ vị trí.');
    }

    // 1. Kiểm tra quyền.
    final permission = await ensurePermission();
    if (!permissionGrantsLocation(permission)) {
      throw LocationSharingException(_permissionMessage(permission));
    }

    // 2. Lấy vị trí thật (KHÔNG dùng dữ liệu giả).
    final pos = await currentPosition();
    if (pos == null) {
      throw const LocationSharingException(
          'Không lấy được vị trí. Vui lòng bật GPS và thử lại.');
    }

    // 3. Ghi trạng thái.
    //
    // [QUAN TRỌNG] Nếu bản ghi cũ đang 'disabled' thì Rules Sẽ từ chối
    // update (trạng thái 'disabled' là TERMINAL — không tự bật lại được).
    // ⇒ XOÁ bản ghi cũ trước, rồi tạo mới. Đây cũng là hành động chủ
    // động, rõ ràng của user (bấm "Bật chia sẻ vị trí").
    final existing = await fetchRecord(coupleId, uid);
    if (existing != null && existing.isDisabled) {
      await _deleteRecord(coupleId, uid);
    }

    final record = await _mutate(coupleId, uid, (current) {
      return {
        'userId': uid,
        'partnerId': partnerId,
        'status': LocationSharingStatus.enabled.wire,
        'pauseMode': FieldValue.delete(),
        'pauseUntil': FieldValue.delete(),
        'resumeOnExpiry': true,
        'lat': pos.latitude,
        'lng': pos.longitude,
        'accuracy': pos.accuracy,
        'enabledAt': FieldValue.serverTimestamp(),
        'lastUpdatedAt': FieldValue.serverTimestamp(),
      };
    });

    myRecord.value = record;
    return record;
  }

  /// Tắt hoàn toàn chia sẻ vị trí.
  ///
  /// Xoá luôn tọa độ trên Firestore để người yêu không còn thấy vị trí cũ.
  /// Đây là trạng thái CUỐI CÙNG — không bao giờ tự bật lại.
  Future<LocationSharingRecord> disableSharing({
    required String coupleId,
    required String uid,
  }) async {
    final record = await _mutate(coupleId, uid, (current) {
      return {
        'userId': uid,
        'status': LocationSharingStatus.disabled.wire,
        'pauseMode': FieldValue.delete(),
        'pauseUntil': FieldValue.delete(),
        // Không tự bật lại — kể cả khi đang trong thời gian tạm dừng.
        'resumeOnExpiry': false,
        'lat': FieldValue.delete(),
        'lng': FieldValue.delete(),
        'accuracy': FieldValue.delete(),
      };
    });
    myRecord.value = record;
    return record;
  }

  /// Tạm dừng chia sẻ vị trí.
  ///
  /// [duration] = null ⇒ tạm dừng tới khi user chủ động bật lại.
  Future<LocationSharingRecord> pauseSharing({
    required String coupleId,
    required String uid,
    Duration? duration,
  }) async {
    final now = DateTime.now();
    final until = duration == null ? null : now.add(duration);

    final record = await _mutate(coupleId, uid, (current) {
      // Không cho tạm dừng khi đã tắt hẳn — phải bật lại trước.
      if (current != null && current.isDisabled) {
        throw const LocationSharingException(
            'Chia sẻ vị trí đang tắt. Hãy bật lại trước khi tạm dừng.');
      }
      return {
        'userId': uid,
        'status': LocationSharingStatus.paused.wire,
        'pauseMode': (duration == null
                ? LocationPauseMode.untilManual
                : LocationPauseMode.duration)
            .wire,
        'pauseUntil': until == null
            ? FieldValue.delete()
            : Timestamp.fromDate(until),
        // Vẫn muốn bật lại khi hết hạn (trừ khi user tắt hẳn).
        'resumeOnExpiry': true,
        // [LOC-2] XOÁ toạ độ cũ ngay khi tạm dừng.
        //
        // Rules chặn ghi toạ độ khi status = 'paused' ⇒ nếu giữ lại
        // 'lat'/'lng' cũ thì chính lần ghi trạng thái 'paused' này sẽ bị
        // Rules từ chối. Xoá luôn để người yêu không còn thấy vị trí cũ.
        'lat': FieldValue.delete(),
        'lng': FieldValue.delete(),
        'accuracy': FieldValue.delete(),
      };
    });
    myRecord.value = record;
    return record;
  }

  /// Bật lại chia sẻ sau khi tạm dừng.
  ///
  /// Yêu cầu quyền GPS trước khi tiếp tục ghi vị trí.
  Future<LocationSharingRecord> resumeSharing({
    required String coupleId,
    required String uid,
    String? partnerId,
  }) async {
    // Yêu cầu quyền GPS — không bật lại nếu chưa có quyền.
    final permission = await ensurePermission();
    if (!permissionGrantsLocation(permission)) {
      throw LocationSharingException(_permissionMessage(permission));
    }

    final pos = await currentPosition();

    final record = await _mutate(coupleId, uid, (current) {
      // Đã tắt hẳn → không tự ý bật lại.
      if (current != null && current.isDisabled) {
        throw const LocationSharingException(
            'Chia sẻ vị trí đã được tắt. Hãy bật lại để chia sẻ.');
      }
      return {
        'userId': uid,
        if (partnerId != null) 'partnerId': partnerId,
        'status': LocationSharingStatus.enabled.wire,
        'pauseMode': FieldValue.delete(),
        'pauseUntil': FieldValue.delete(),
        'resumeOnExpiry': true,
        if (pos != null) ...{
          'lat': pos.latitude,
          'lng': pos.longitude,
          'accuracy': pos.accuracy,
          'lastUpdatedAt': FieldValue.serverTimestamp(),
        },
      };
    });
    myRecord.value = record;
    return record;
  }

  /// Ghi vị trí mới lên Firestore.
  ///
  /// Chỉ ghi khi đang `enabled`. Backend (Rules) cũng chặn ghi tọa độ khi
  /// đang tạm dừng ⇒ "B không nhận được vị trí mới".
  Future<bool> pushLocation({
    required String coupleId,
    required String uid,
    required double lat,
    required double lng,
    double? accuracy,
  }) async {
    final current = myRecord.value;
    if (current == null || !current.isSharingNow) return false;

    try {
      await _mutate(coupleId, uid, (_) {
        return {
          'userId': uid,
          'lat': lat,
          'lng': lng,
          if (accuracy != null) 'accuracy': accuracy,
          'lastUpdatedAt': FieldValue.serverTimestamp(),
        };
      });
      return true;
    } catch (_) {
      // Mất mạng → giữ trạng thái, thử lại ở lần cập nhật sau.
      return false;
    }
  }

  // ==========================================================
  // NỘI BỘ
  // ==========================================================

  /// Xoá bản ghi trạng thái (dùng khi cần thoát trạng thái 'disabled').
  ///
  /// [LOC] 'disabled' là trạng thái TERMINAL trong Firestore Rules ⇒
  /// muốn bật lại chia sẻ, user phải xoá bản ghi rồi tạo mới.
  Future<void> _deleteRecord(String coupleId, String uid) async {
    final db = _firestore;
    if (db == null) return;
    try {
      await _ref(coupleId, uid).delete().timeout(_timeout);
    } catch (_) {
      // Không xoá được (ví dụ offline) → lần ghi sau sẽ báo lỗi rõ ràng.
    }
  }

  /// Đọc-sửa-ghi trong transaction → an toàn khi 2 thiết bị cùng thay đổi.
  ///
  /// [build] nhận bản ghi hiện tại (null nếu chưa có) và trả về patch.
  /// Trả về map RỖNG ⇒ không thay đổi gì (skip ghi).
  Future<LocationSharingRecord> _mutate(
    String coupleId,
    String uid,
    Map<String, dynamic> Function(LocationSharingRecord? current) build,
  ) async {
    final db = _firestore;
    if (db == null) {
      throw const LocationSharingException(
          'Chưa kết nối được máy chủ. Vui lòng kiểm tra mạng.');
    }
    final ref = db.collection('couples').doc(coupleId).collection(_sub).doc(uid);

    late LocationSharingRecord result;
    await db
        .runTransaction((txn) async {
      final snap = await txn.get(ref);
      final current = (snap.exists && snap.data() != null)
          ? LocationSharingRecord.fromMap(snap.data()!, uid: uid)
          : null;

      final patch = build(current);
      if (patch.isEmpty) {
        // Không có gì thay đổi → giữ nguyên bản ghi hiện tại.
        result = current ??
            LocationSharingRecord(userId: uid);
        return;
      }

      // Giữ lại các field hiện có, ghi đè bằng patch.
      final next = <String, dynamic>{
        ...?current?.toMap(),
        ...patch,
        'userId': uid,
        'version': (current?.version ?? 0) + 1,
      };

      txn.set(ref, next, SetOptions(merge: true));
      result = LocationSharingRecord.fromMap(
        _normalizeForRead(next, uid),
        uid: uid,
      );
    })
        .timeout(_timeout);

    return result;
  }

  /// Chuyển map đã ghi (có `FieldValue`) về dạng đọc được để cập nhật RAM.
  Map<String, dynamic> _normalizeForRead(
    Map<String, dynamic> raw,
    String uid,
  ) {
    final out = <String, dynamic>{};
    raw.forEach((key, value) {
      if (value is FieldValue) return; // chưa có giá trị server-side
      out[key] = value;
    });
    // `updatedAt` dùng serverTimestamp → không có giá trị cục bộ.
    out.remove('updatedAt');
    out['userId'] = uid;
    return out;
  }

  /// Tự bật lại khi hết hạn tạm dừng (và user chưa tắt hẳn).
  ///
  /// Đây là lớp bảo vệ phía client; Firestore Rules vẫn là lớp bảo vệ
  /// thật sự (chặn ghi tọa độ khi pause còn hiệu lực).
  void _maybeAutoResume(
    String coupleId,
    String uid,
    LocationSharingRecord? record,
  ) {
    if (record == null) return;
    if (!record.shouldAutoResume) return;

    // Chỉ bật lại nếu thực sự còn quyền GPS.
    unawaited(() async {
      final permission = await ensurePermission();
      if (!permissionGrantsLocation(permission)) return;
      try {
        await _mutate(coupleId, uid, (current) {
          if (current == null || !current.isPaused) return const {};
          if (!current.resumeOnExpiry) return const {};
          if (!current.pauseExpired) return const {};
          return {
            'userId': uid,
            'status': LocationSharingStatus.enabled.wire,
            'pauseMode': FieldValue.delete(),
            'pauseUntil': FieldValue.delete(),
            'resumeOnExpiry': true,
          };
        });
      } catch (_) {
        // Không tự bật lại được → thử lại ở lần stream emit sau.
      }
    }());
  }

  /// Message tiếng Việt cho trường hợp thiếu quyền.
  static String _permissionMessage(geo.LocationPermission permission) {
    switch (permission) {
      case geo.LocationPermission.deniedForever:
        return 'Bạn đã từ chối quyền vị trí vĩnh viễn. '
            'Hãy bật lại trong Cài đặt hệ thống.';
      case geo.LocationPermission.denied:
        return 'Cần cấp quyền truy cập vị trí để chia sẻ. '
            'Hãy bật GPS và thử lại.';
      case geo.LocationPermission.unableToDetermine:
        return 'Không xác định được trạng thái quyền vị trí.';
      case geo.LocationPermission.whileInUse:
      case geo.LocationPermission.always:
        return 'Đã cấp quyền truy cập vị trí.';
    }
  }

  /// Huỷ toàn bộ subscription (gọi khi rời màn hình bản đồ).
  void disposeStreams() {
    unawaited(_mySub?.cancel());
    unawaited(_partnerSub?.cancel());
    _mySub = null;
    _partnerSub = null;
    _myCallbacks.clear();
  }

  /// Reset state — chỉ dùng cho test.
  @visibleForTesting
  void resetForTest() {
    myRecord.value = null;
    partnerRecord.value = null;
    _myCoupleId = null;
    _myUid = null;
    _partnerCoupleId = null;
    _partnerUid = null;
    _myCallbacks.clear();
  }

  /// UID hiện tại (fallback về AuthService).
  String? get currentUid => AuthService.instance.uid;
}
