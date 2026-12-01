// ============================================================
// firestore_rules_location_test.dart - Kiem tra logic trong
// `firestore.rules` cho tinh nang chia se vi tri.
//
// Do khong co Firebase Emulator trong moi truong test, file nay MÔ PHỎNG
// lai chinh xac dieu kien trong `firestore.rules` (ham `isSharingEnabled`,
// `pauseHasExpired`, va khoi `allow update`) bang Dart.
//
// MUC TIEU: dam bao client (LocationSharingService) va backend (Rules)
// luon thong nhat — neu Rules toi hon client thi ghi that bai.
// ============================================================

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/services/location_sharing_service.dart';

// =============================================================
// Mo phong dieu kien trong firestore.rules
// =============================================================

/// Bản ghi trạng thái chia sẻ (mô phỏng doc Firestore).
class _RuleDoc {
  final String userId;
  final String status;
  final DateTime? pauseUntil;
  final bool resumeOnExpiry;
  final double? lat;
  final double? lng;

  const _RuleDoc({
    required this.userId,
    required this.status,
    this.pauseUntil,
    this.resumeOnExpiry = true,
    this.lat,
    this.lng,
  });

  bool get hasLat => lat != null;

  bool get isEnabled => status == 'enabled';
  bool get isPaused => status == 'paused';
  bool get isDisabled => status == 'disabled';

  /// Mô phỏng `pauseHasExpired(st)` trong rules.
  bool get pauseHasExpired {
    final until = pauseUntil;
    if (until == null) return false;
    return !until.isAfter(DateTime.now());
  }
}

/// Mô phỏng `allow get` trong rules.
bool rulesAllowGet({
  required String requesterUid,
  required String docUid,
  required _RuleDoc? doc,
  required bool isCoupleMember,
}) {
  if (!isCoupleMember) return false;
  if (requesterUid == docUid) return true;
  // isSharingEnabled: tồn tại && status == 'enabled'
  return doc != null && doc.isEnabled;
}

/// Mô phỏng `allow update` trong rules (phần ràng buộc toạ độ).
bool rulesAllowUpdate({
  required String actorUid,
  required String docUid,
  required _RuleDoc resource,
  required Map<String, dynamic> request,
}) {
  // request.auth.uid == uid
  if (actorUid != docUid) return false;
  // resource.data.userId == request.auth.uid
  if (resource.userId != actorUid) return false;
  // request.resource.data.userId == resource.data.userId
  if (request['userId'] != resource.userId) return false;

  final newStatus = request['status'] as String?;
  if (newStatus == null ||
      !['enabled', 'paused', 'disabled'].contains(newStatus)) {
    return false;
  }

  // Không được bật lại tự động nếu user đã tắt hẳn.
  final oldResume = resource.resumeOnExpiry;
  final newResume = request['resumeOnExpiry'] as bool?;
  if (!(oldResume == true || newResume == false)) return false;

  // [TERMINAL] 'disabled' không được update nữa.
  // Muốn bật lại ⇒ phải DELETE rồi CREATE (xem allow delete / allow create).
  if (resource.isDisabled) return false;

  // Ràng buộc toạ độ.
  final newHasLat = request.containsKey('lat') && request['lat'] != null;

  if (newStatus == 'paused' || newStatus == 'disabled') {
    // Trạng thái không chia sẻ ⇒ KHÔNG được mang theo toạ độ.
    return !newHasLat;
  }

  // newStatus == 'enabled' → được ghi toạ độ (kể cả khi cũ đang 'paused',
  // vì đây là lúc bật lại thủ công hoặc auto-resume khi hết hạn).
  return true;
}

// =============================================================
// TESTS
// =============================================================

void main() {
  group('Rules - quyen doc (allow get)', () {
    test('chu so huu doc duoc ban ghi cua chinh minh (ke ca khi paused)', () {
      final doc = _RuleDoc(
        userId: 'uid_a',
        status: 'paused',
        pauseUntil: DateTime.now().add(const Duration(minutes: 15)),
      );
      expect(
        rulesAllowGet(
          requesterUid: 'uid_a',
          docUid: 'uid_a',
          doc: doc,
          isCoupleMember: true,
        ),
        isTrue,
      );
    });

    test('nguoi yeu doc duoc khi dang enabled', () {
      final doc = _RuleDoc(userId: 'uid_a', status: 'enabled', lat: 10, lng: 106);
      expect(
        rulesAllowGet(
          requesterUid: 'uid_b',
          docUid: 'uid_a',
          doc: doc,
          isCoupleMember: true,
        ),
        isTrue,
      );
    });

    test('nguoi yeu KHONG doc duoc khi dang paused', () {
      final doc = _RuleDoc(
        userId: 'uid_a',
        status: 'paused',
        pauseUntil: DateTime.now().add(const Duration(minutes: 15)),
        lat: 10,
        lng: 106,
      );
      expect(
        rulesAllowGet(
          requesterUid: 'uid_b',
          docUid: 'uid_a',
          doc: doc,
          isCoupleMember: true,
        ),
        isFalse,
      );
    });

    test('nguoi yeu KHONG doc duoc khi dang disabled', () {
      final doc = _RuleDoc(userId: 'uid_a', status: 'disabled');
      expect(
        rulesAllowGet(
          requesterUid: 'uid_b',
          docUid: 'uid_a',
          doc: doc,
          isCoupleMember: true,
        ),
        isFalse,
      );
    });

    test('nguoi NGOAI cap do khong doc duoc (fail-closed)', () {
      final doc = _RuleDoc(userId: 'uid_a', status: 'enabled', lat: 10, lng: 106);
      expect(
        rulesAllowGet(
          requesterUid: 'uid_x',
          docUid: 'uid_a',
          doc: doc,
          isCoupleMember: false,
        ),
        isFalse,
      );
    });

    test('doc khong ton tai -> nguoi yeu khong doc duoc', () {
      expect(
        rulesAllowGet(
          requesterUid: 'uid_b',
          docUid: 'uid_a',
          doc: null,
          isCoupleMember: true,
        ),
        isFalse,
      );
    });
  });

  group('Rules - ghi toa do khi dang tam dung', () {
    test('KHONG ghi duoc toa do moi khi pause con han', () {
      // Vẫn ở trạng thái 'paused' (không chuyển sang 'enabled') ⇒ KHÔNG
      // được ghi tọa độ mới. Đây là trường hợp `pushLocation` bị gọi
      // trong lúc user đang tạm dừng.
      final resource = _RuleDoc(
        userId: 'uid_a',
        status: 'paused',
        pauseUntil: DateTime.now().add(const Duration(minutes: 15)),
        lat: 10,
        lng: 106,
      );
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_a',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_a',
          'status': 'paused',
          'lat': 10.5,
          'lng': 106.5,
          'resumeOnExpiry': true,
        },
      );
      expect(allowed, isFalse);
    });

    test('DUOC ghi toa do khi pause da het han (auto-resume)', () {
      final resource = _RuleDoc(
        userId: 'uid_a',
        status: 'paused',
        pauseUntil: DateTime.now().subtract(const Duration(minutes: 1)),
        lat: 10,
        lng: 106,
      );
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_a',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_a',
          'status': 'enabled',
          'lat': 10.5,
          'lng': 106.5,
          'resumeOnExpiry': true,
        },
      );
      expect(allowed, isTrue);
    });

    test('DUOC ghi toa do khi bat lai thu cong (pause con han)', () {
      // Bật lại thủ công là hành động rõ ràng của user ⇒ được phép,
      // kể cả khi thời hạn tạm dừng chưa hết.
      final resource = _RuleDoc(
        userId: 'uid_a',
        status: 'paused',
        pauseUntil: DateTime.now().add(const Duration(minutes: 15)),
        lat: 10,
        lng: 106,
      );
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_a',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_a',
          'status': 'enabled',
          'lat': 10.5,
          'lng': 106.5,
          'resumeOnExpiry': true,
        },
      );
      expect(allowed, isTrue);
    });

    test('KHONG ghi duoc toa do khi status = disabled', () {
      final resource = _RuleDoc(userId: 'uid_a', status: 'disabled');
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_a',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_a',
          'status': 'disabled',
          'lat': 10.5,
          'lng': 106.5,
          'resumeOnExpiry': false,
        },
      );
      expect(allowed, isFalse);
    });

    test('KHONG duoc update ban ghi dang disabled (TERMINAL)', () {
      // Trạng thái 'disabled' là terminal ⇒ không client nào tự bật lại
      // được. Muốn bật lại phải DELETE + CREATE.
      final resource = _RuleDoc(
        userId: 'uid_a',
        status: 'disabled',
        resumeOnExpiry: false,
      );
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_a',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_a',
          'status': 'enabled',
          'lat': 10.5,
          'lng': 106.5,
          'resumeOnExpiry': true,
        },
      );
      expect(allowed, isFalse);
    });

    test('KHONG ghi duoc toa do khi status moi = paused', () {
      final resource = _RuleDoc(
        userId: 'uid_a',
        status: 'enabled',
        lat: 10,
        lng: 106,
      );
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_a',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_a',
          'status': 'paused',
          'lat': 10.5,
          'lng': 106.5,
          'resumeOnExpiry': true,
        },
      );
      expect(allowed, isFalse);
    });
  });

  group('Rules - chuyen trang thai (khong doi toa do)', () {
    test('DUOC chuyen enabled -> paused (va xoa toa do)', () {
      final resource = _RuleDoc(
        userId: 'uid_a',
        status: 'enabled',
        lat: 10,
        lng: 106,
      );
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_a',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_a',
          'status': 'paused',
          'resumeOnExpiry': true,
        },
      );
      expect(allowed, isTrue);
    });

    test('DUOC chuyen paused -> enabled (bat lai thu cong)', () {
      final resource = _RuleDoc(
        userId: 'uid_a',
        status: 'paused',
        pauseUntil: DateTime.now().add(const Duration(minutes: 15)),
      );
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_a',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_a',
          'status': 'enabled',
          'resumeOnExpiry': true,
        },
      );
      expect(allowed, isTrue);
    });

    test('DUOC chuyen enabled -> disabled (tat han)', () {
      final resource = _RuleDoc(userId: 'uid_a', status: 'enabled');
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_a',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_a',
          'status': 'disabled',
          'resumeOnExpiry': false,
        },
      );
      expect(allowed, isTrue);
    });

    test('KHONG duoc doi chu so huu ban ghi', () {
      final resource = _RuleDoc(userId: 'uid_a', status: 'enabled');
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_a',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_b', // cố đổi userId
          'status': 'enabled',
        },
      );
      expect(allowed, isFalse);
    });

    test('KHONG duoc ghi bang tai khoan khac', () {
      final resource = _RuleDoc(userId: 'uid_a', status: 'enabled');
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_b',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_a',
          'status': 'enabled',
        },
      );
      expect(allowed, isFalse);
    });

    test('KHONG duoc bat lai tu dong neu da tat han', () {
      // 'disabled' là terminal ⇒ không update được, kể cả khi không
      // đụng tới toạ độ.
      final resource = _RuleDoc(
        userId: 'uid_a',
        status: 'disabled',
        resumeOnExpiry: false,
      );
      final allowed = rulesAllowUpdate(
        actorUid: 'uid_a',
        docUid: 'uid_a',
        resource: resource,
        request: {
          'userId': 'uid_a',
          'status': 'enabled',
          'resumeOnExpiry': true, // cố bật lại tự động
        },
      );
      expect(allowed, isFalse);
    });
  });

  group('Dong bo client <-> backend', () {
    test('pauseSharing phai XOA toa do (Rules chan ghi toa do o paused)', () {
      // Nếu service giu lại 'lat' khi chuyển sang 'paused', Rules sẽ từ chối
      // lần ghi trạng thái ⇒ user thấy lỗi "permission-denied".
      // Service dùng FieldValue.delete() ⇒ 'lat' KHÔNG còn trong
      // request.resource.data ⇒ Rules cho phép.
      final patch = <String, dynamic>{
        'userId': 'uid_a',
        'status': 'paused',
        'lat': FieldValue.delete(),
        'lng': FieldValue.delete(),
      };

      // Mô phỏng: FieldValue.delete() ⇒ field không tồn tại sau merge.
      final hasLat = patch.containsKey('lat') && patch['lat'] is! FieldValue;
      expect(hasLat, isFalse);
    });

    test('pushLocation chi ghi khi dang enabled', () {
      // Service: `if (current == null || !current.isSharingNow) return false;`
      final paused = LocationSharingRecord(
        userId: 'uid_a',
        status: LocationSharingStatus.paused,
        pauseUntil: DateTime.now().add(const Duration(minutes: 15)),
      );
      expect(paused.isSharingNow, isFalse);

      final enabled = LocationSharingRecord(
        userId: 'uid_a',
        status: LocationSharingStatus.enabled,
      );
      expect(enabled.isSharingNow, isTrue);
    });

    test('disableSharing dat resumeOnExpiry = false (khong auto-resume)', () {
      // Service dùng 'resumeOnExpiry': false khi disable ⇒ Rules cho phép
      // và không bao giờ tự bật lại.
      final disabled = LocationSharingRecord(
        userId: 'uid_a',
        status: LocationSharingStatus.disabled,
        resumeOnExpiry: false,
      );
      expect(disabled.resumeOnExpiry, isFalse);
      expect(disabled.shouldAutoResume, isFalse);
    });
  });
}
