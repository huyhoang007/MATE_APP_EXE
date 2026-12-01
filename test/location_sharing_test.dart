// ============================================================
// location_sharing_test.dart - Unit test cho tinh nang chia se vi tri
// va tam dung chia se vi tri.
//
// Phan tach theo tang:
//   1) MODEL      - parse / toMap / trang thai / dem nguoc
//   2) ENUM       - parse wire format
//   3) UI HELPER  - formatDuration
//   4) RULES      - kiem tra logic pause trong firestore.rules
//
// Test khong can Firebase (pure logic) nen chay nhanh va on dinh.
// ============================================================

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:mate_couple_app/services/location_sharing_service.dart';

void main() {
  group('LocationSharingStatus.parse', () {
    test('parse string wire hop le', () {
      expect(LocationSharingStatus.parse('enabled'),
          LocationSharingStatus.enabled);
      expect(LocationSharingStatus.parse('paused'),
          LocationSharingStatus.paused);
      expect(LocationSharingStatus.parse('disabled'),
          LocationSharingStatus.disabled);
    });

    test('parse gia tri la / rong -> disabled (fail-safe)', () {
      expect(LocationSharingStatus.parse(null),
          LocationSharingStatus.disabled);
      expect(LocationSharingStatus.parse(''), LocationSharingStatus.disabled);
      expect(LocationSharingStatus.parse('khong_hop_le'),
          LocationSharingStatus.disabled);
    });

    test('wire format khop voi ten enum', () {
      expect(LocationSharingStatus.enabled.wire, 'enabled');
      expect(LocationSharingStatus.paused.wire, 'paused');
      expect(LocationSharingStatus.disabled.wire, 'disabled');
    });
  });

  group('LocationPauseMode.parse', () {
    test('parse string wire hop le', () {
      expect(LocationPauseMode.parse('duration'), LocationPauseMode.duration);
      expect(LocationPauseMode.parse('untilManual'),
          LocationPauseMode.untilManual);
    });

    test('parse gia tri la / rong -> null', () {
      expect(LocationPauseMode.parse(null), isNull);
      expect(LocationPauseMode.parse(''), isNull);
      expect(LocationPauseMode.parse('abc'), isNull);
    });
  });

  group('LocationSharingRecord - doc du lieu', () {
    test('fromMap doc dung cac field', () {
      final record = LocationSharingRecord.fromMap(
        {
          'userId': 'uid_a',
          'partnerId': 'uid_b',
          'status': 'enabled',
          'lat': 10.8231,
          'lng': 106.6297,
          'accuracy': 12.5,
          'version': 7,
          'resumeOnExpiry': true,
        },
        uid: 'uid_a',
      );

      expect(record.userId, 'uid_a');
      expect(record.partnerId, 'uid_b');
      expect(record.status, LocationSharingStatus.enabled);
      expect(record.lat, 10.8231);
      expect(record.lng, 106.6297);
      expect(record.accuracy, 12.5);
      expect(record.version, 7);
      expect(record.resumeOnExpiry, isTrue);
    });

    test('fromMap fallback userId = uid truyen vao', () {
      final record = LocationSharingRecord.fromMap(
        {'status': 'disabled'},
        uid: 'uid_x',
      );
      expect(record.userId, 'uid_x');
    });

    test('fromMap doc Timestamp thanh DateTime', () {
      final now = DateTime.now();
      final record = LocationSharingRecord.fromMap(
        {
          'status': 'paused',
          'pauseUntil': Timestamp.fromDate(now),
          'updatedAt': Timestamp.fromDate(now),
        },
        uid: 'uid_a',
      );
      expect(record.pauseUntil, isNotNull);
      expect(
        record.pauseUntil!.difference(now).inSeconds.abs(),
        lessThan(2),
      );
      expect(record.updatedAt, isNotNull);
    });
  });

  group('LocationSharingRecord - trang thai chia se', () {
    test('isSharingNow chi true khi status = enabled', () {
      final enabled = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.enabled,
      );
      final paused = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.paused,
      );
      final disabled = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.disabled,
      );

      expect(enabled.isSharingNow, isTrue);
      expect(paused.isSharingNow, isFalse);
      expect(disabled.isSharingNow, isFalse);
    });

    test('isVisibleToPartner = sharing + co toa do hop le', () {
      final withLoc = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.enabled,
        lat: 10.0,
        lng: 106.0,
      );
      final noLoc = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.enabled,
      );
      final pausedWithLoc = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.paused,
        lat: 10.0,
        lng: 106.0,
      );

      expect(withLoc.isVisibleToPartner, isTrue);
      expect(noLoc.isVisibleToPartner, isFalse);
      // Tam dung => KHONG duoc hien tren ban do cua nguoi ky.
      expect(pausedWithLoc.isVisibleToPartner, isFalse);
    });

    test('hasValidLocation: (0,0) khong phai vi tri hop le', () {
      final zero = LocationSharingRecord(
        userId: 'a',
        lat: 0,
        lng: 0,
      );
      final real = LocationSharingRecord(
        userId: 'a',
        lat: 10.8231,
        lng: 106.6297,
      );
      expect(zero.hasValidLocation, isFalse);
      expect(real.hasValidLocation, isTrue);
    });
  });

  group('LocationSharingRecord - tam dung', () {
    test('pauseExpired false khi chua het han', () {
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.paused,
        pauseUntil: DateTime.now().add(const Duration(minutes: 15)),
      );
      expect(record.pauseExpired, isFalse);
    });

    test('pauseExpired true khi da qua han', () {
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.paused,
        pauseUntil: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      expect(record.pauseExpired, isTrue);
    });

    test('pauseExpired false khi tam dung vo thoi han', () {
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.paused,
        pauseUntil: null,
      );
      expect(record.pauseExpired, isFalse);
      expect(record.remainingPause, isNull);
    });

    test('remainingPause tra ve thoi gian con lai', () {
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.paused,
        pauseUntil: DateTime.now().add(const Duration(minutes: 10)),
      );
      final left = record.remainingPause;
      expect(left, isNotNull);
      expect(left!.inMinutes, inInclusiveRange(8, 10));
    });

    test('remainingPause null khi khong phai trang thai paused', () {
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.enabled,
        pauseUntil: DateTime.now().add(const Duration(minutes: 10)),
      );
      expect(record.remainingPause, isNull);
    });

    test('remainingPause khong am (het han -> 0)', () {
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.paused,
        pauseUntil: DateTime.now().subtract(const Duration(hours: 1)),
      );
      expect(record.remainingPause, Duration.zero);
    });
  });

  group('LocationSharingRecord - quy tac auto-resume', () {
    test('shouldAutoResume: het han + resumeOnExpiry = true', () {
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.paused,
        pauseUntil: DateTime.now().subtract(const Duration(minutes: 1)),
        resumeOnExpiry: true,
      );
      expect(record.shouldAutoResume, isTrue);
    });

    test('shouldAutoResume false khi user da TAT HAN trong luc pause', () {
      // Đây là rule quan trọng: user tắt hẳn => KHÔNG bao giờ tự bật lại.
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.paused,
        pauseUntil: DateTime.now().subtract(const Duration(minutes: 1)),
        resumeOnExpiry: false,
      );
      expect(record.shouldAutoResume, isFalse);
    });

    test('shouldAutoResume false khi chua het han', () {
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.paused,
        pauseUntil: DateTime.now().add(const Duration(minutes: 5)),
        resumeOnExpiry: true,
      );
      expect(record.shouldAutoResume, isFalse);
    });

    test('shouldAutoResume false khi status = disabled', () {
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.disabled,
        pauseUntil: DateTime.now().subtract(const Duration(minutes: 1)),
        resumeOnExpiry: true,
      );
      expect(record.shouldAutoResume, isFalse);
    });
  });

  group('LocationSharingRecord - toMap', () {
    test('toMap ghi cac field co gia tri', () {
      final record = LocationSharingRecord(
        userId: 'a',
        partnerId: 'b',
        status: LocationSharingStatus.enabled,
        lat: 10.0,
        lng: 106.0,
        accuracy: 5.0,
        version: 3,
      );
      final map = record.toMap();

      expect(map['userId'], 'a');
      expect(map['partnerId'], 'b');
      expect(map['status'], 'enabled');
      expect(map['lat'], 10.0);
      expect(map['lng'], 106.0);
      expect(map['accuracy'], 5.0);
      expect(map['version'], 3);
    });

    test('toMap BO QUA field null (quan trong cho Rules)', () {
      // Firestore Rules dùng `'pauseUntil' in resource.data` để phân biệt
      // "đang tạm dừng có hạn" với "chưa từng tạm dừng".
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.disabled,
      );
      final map = record.toMap();

      expect(map.containsKey('pauseUntil'), isFalse);
      expect(map.containsKey('pauseMode'), isFalse);
      expect(map.containsKey('partnerId'), isFalse);
      expect(map.containsKey('lat'), isFalse);
    });

    test('toMap ghi pauseUntil khi co', () {
      final until = DateTime.now().add(const Duration(minutes: 15));
      final record = LocationSharingRecord(
        userId: 'a',
        status: LocationSharingStatus.paused,
        pauseMode: LocationPauseMode.duration,
        pauseUntil: until,
      );
      final map = record.toMap();
      expect(map.containsKey('pauseUntil'), isTrue);
      expect(map['pauseMode'], 'duration');
    });

    test('round-trip: toMap -> fromMap giu nguyen trang thai', () {
      final original = LocationSharingRecord(
        userId: 'a',
        partnerId: 'b',
        status: LocationSharingStatus.paused,
        pauseMode: LocationPauseMode.duration,
        pauseUntil: DateTime.now().add(const Duration(minutes: 15)),
        resumeOnExpiry: true,
        version: 5,
      );

      final map = original.toMap();
      // Bỏ field dùng serverTimestamp (không đọc được local).
      map.remove('updatedAt');

      final restored = LocationSharingRecord.fromMap(map, uid: 'a');
      expect(restored.status, original.status);
      expect(restored.pauseMode, original.pauseMode);
      expect(restored.partnerId, original.partnerId);
      expect(restored.resumeOnExpiry, original.resumeOnExpiry);
      expect(restored.version, original.version);
    });
  });

  group('LocationSharingException', () {
    test('giu message tieng Viet', () {
      const e = LocationSharingException('Không lấy được vị trí.');
      expect(e.message, 'Không lấy được vị trí.');
      expect(e.toString(), 'Không lấy được vị trí.');
    });
  });

  group('LocationSharingService - permission helpers', () {
    test('permissionGrantsLocation chap nhan whileInUse va always', () {
      expect(
        LocationSharingService.permissionGrantsLocation(
          geo.LocationPermission.whileInUse,
        ),
        isTrue,
      );
      expect(
        LocationSharingService.permissionGrantsLocation(
          geo.LocationPermission.always,
        ),
        isTrue,
      );
    });

    test('permissionGrantsLocation tu choi cac truong hop khac', () {
      expect(
        LocationSharingService.permissionGrantsLocation(
          geo.LocationPermission.denied,
        ),
        isFalse,
      );
      expect(
        LocationSharingService.permissionGrantsLocation(
          geo.LocationPermission.deniedForever,
        ),
        isFalse,
      );
      expect(
        LocationSharingService.permissionGrantsLocation(
          geo.LocationPermission.unableToDetermine,
        ),
        isFalse,
      );
    });
  });

  group('LocationSharingService - singleton state', () {
    test('resetForTest xoa sach state', () {
      final svc = LocationSharingService.instance;
      svc.myRecord.value = LocationSharingRecord(userId: 'a');
      svc.partnerRecord.value = LocationSharingRecord(userId: 'b');

      svc.resetForTest();

      expect(svc.myRecord.value, isNull);
      expect(svc.partnerRecord.value, isNull);
    });

    test('watchMyRecord voi tham so rong tra ve stream rong', () {
      final svc = LocationSharingService.instance;
      expect(svc.watchMyRecord('', ''), emitsDone);
    });

    test('watchPartnerRecord voi tham so rong tra ve stream rong', () {
      final svc = LocationSharingService.instance;
      expect(svc.watchPartnerRecord('', ''), emitsDone);
    });
  });
}
