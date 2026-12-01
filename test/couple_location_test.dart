// Test: xac nhan danh tinh "me" / "partner" trong CoupleData.
//
// Cac loi da fix:
//   1. Du lieu legacy (user1/user2) bi "mut" khi app ghi members.{uid}
//      => nguoi khac bien mat khoi danh sach thanh vien.
//   2. currentUid khong nam trong members => thu tu user1/user2 sai
//      => marker "Ban" hien vi tri nguoi khac.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/models/couple_model.dart';

void main() {
  group('Du lieu moi (members map)', () {
    Map<String, dynamic> buildDoc() {
      return {
        'code': 'TEST01',
        'startDate': Timestamp.fromDate(DateTime(2026, 1, 1)),
        'creatorUid': 'uid_A',
        'partnerUid': 'uid_B',
        'members': {
          'uid_A': {
            'name': 'An',
            'location': {'lat': 10.8231, 'lng': 106.6297},
          },
          'uid_B': {
            'name': 'Binh',
            'location': {'lat': 10.7620, 'lng': 106.6730},
          },
        },
      };
    }

    test('currentUid la uid_B -> me = Binh, partner = An', () {
      final cd = CoupleData.fromDoc(_FakeSnap(buildDoc()), currentUid: 'uid_B');
      expect(cd.user1.name, 'Binh');
      expect(cd.user2.name, 'An');
      expect(cd.user1.uid, 'uid_B');
      expect(cd.user2.uid, 'uid_A');
    });

    test('currentUid la uid_A -> me = An, partner = Binh', () {
      final cd = CoupleData.fromDoc(_FakeSnap(buildDoc()), currentUid: 'uid_A');
      expect(cd.user1.name, 'An');
      expect(cd.user2.name, 'Binh');
    });

    test('members giu nguyen ca 2 nguoi khi doc lap', () {
      final cd = CoupleData.fromDoc(_FakeSnap(buildDoc()), currentUid: 'uid_A');
      expect(cd.members.length, 2);
      expect(cd.members.containsKey('uid_A'), isTrue);
      expect(cd.members.containsKey('uid_B'), isTrue);
    });
  });

  group('Du lieu legacy (user1/user2)', () {
    test('uid nam trong user1 -> me la user1', () {
      final data = {
        'code': 'LEGACY',
        'startDate': Timestamp.fromDate(DateTime(2026, 1, 1)),
        'creatorUid': 'uid_A',
        'partnerUid': 'uid_B',
        'user1': {
          'name': 'An',
          'uid': 'uid_A',
          'location': {'lat': 10.8231, 'lng': 106.6297},
        },
        'user2': {
          'name': 'Binh',
          'uid': 'uid_B',
          'location': {'lat': 10.7620, 'lng': 106.6730},
        },
      };
      final cd = CoupleData.fromDoc(_FakeSnap(data), currentUid: 'uid_B');
      // uid_B la user2 -> phai la "me".
      expect(cd.user1.name, 'Binh');
      expect(cd.user2.name, 'An');
      expect(cd.user1.uid, 'uid_B');
    });

    test('legacy duoc ghep vao members theo uid that', () {
      final data = {
        'code': 'LEGACY',
        'startDate': Timestamp.fromDate(DateTime(2026, 1, 1)),
        'creatorUid': 'uid_A',
        'partnerUid': 'uid_B',
        'user1': {'name': 'An', 'uid': 'uid_A'},
        'user2': {'name': 'Binh', 'uid': 'uid_B'},
      };
      final cd = CoupleData.fromDoc(_FakeSnap(data), currentUid: 'uid_A');
      expect(cd.members.containsKey('uid_A'), isTrue);
      expect(cd.members.containsKey('uid_B'), isTrue);
    });

    test('legacy khong co uid -> key fallback, van giu duoc 2 nguoi', () {
      final data = {
        'code': 'LEGACY',
        'startDate': Timestamp.fromDate(DateTime(2026, 1, 1)),
        'user1': {
          'name': 'An',
          'location': {'lat': 10.8231, 'lng': 106.6297},
        },
        'user2': {
          'name': 'Binh',
          'location': {'lat': 10.7620, 'lng': 106.6730},
        },
      };
      final cd = CoupleData.fromDoc(_FakeSnap(data), currentUid: 'uid_X');
      // Khong mat nguoi nao.
      expect(cd.members.length, 2);
      expect(cd.user1.name, 'An');
      expect(cd.user2.name, 'Binh');
    });
  });

  group('Khoang cach', () {
    test('doc dung toa do 2 vi tri', () {
      final data = {
        'code': 'TEST01',
        'startDate': Timestamp.fromDate(DateTime(2026, 1, 1)),
        'creatorUid': 'uid_A',
        'members': {
          'uid_A': {
            'name': 'An',
            'location': {'lat': 10.8231, 'lng': 106.6297},
          },
          'uid_B': {
            'name': 'Binh',
            'location': {'lat': 10.7620, 'lng': 106.6730},
          },
        },
      };
      final cd = CoupleData.fromDoc(_FakeSnap(data), currentUid: 'uid_A');
      final d = cd.distanceKm;
      expect(d, isNotNull);
      expect(d!, greaterThan(5));
      expect(d, lessThan(10));
    });

    test('lat/lng khong bi hoan doi (diem 0,0 la khong hop le)', () {
      const g = GeoLocation(lat: 10.8231, lng: 106.6297);
      expect(g.isValid, isTrue);
      const invalid = GeoLocation(lat: 0, lng: 0);
      expect(invalid.isValid, isFalse);
    });
  });

  group('Che do khach / du lieu rong', () {
    test('members rong -> user1/2 la placeholder', () {
      final data = {
        'code': 'GUEST',
        'startDate': Timestamp.fromDate(DateTime(2026, 1, 1)),
      };
      final cd = CoupleData.fromDoc(_FakeSnap(data), currentUid: 'guest_123');
      expect(cd.user1.name, 'Người yêu');
      expect(cd.user2.name, 'Người yêu');
      expect(cd.user1.location.isValid, isFalse);
      expect(cd.distanceKm, isNull);
    });
  });
}

class _FakeSnap implements DocumentSnapshot<Map<String, dynamic>> {
  final Map<String, dynamic> _data;
  _FakeSnap(this._data);

  @override
  Map<String, dynamic>? data() => _data;

  @override
  String get id => 'X';

  @override
  bool get exists => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
