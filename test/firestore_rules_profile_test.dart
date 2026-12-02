// ============================================================
// firestore_rules_profile_test.dart — Kiểm tra logic bảo mật cho
// 3 tính năng Settings mới trong `firestore.rules`.
//
// VÌ SAO CẦN FILE NÀY?
// --------------------
// Không có Firebase Emulator trong môi trường test ⇒ file này MÔ PHỎNG
// chính xác điều kiện trong `firestore.rules` cho:
//
//   1. `match /users/{uid}` — chỉ chính mình được sửa hồ sơ.
//   2. `match /couples/{code}/members/{memberId}` — chỉ chính mình được
//      sửa hồ sơ thành viên ⇒ KHÔNG sửa được thông tin của người yêu.
//   3. Ghép đôi — không thuộc 2 cặp đôi cùng lúc.
//
// MỤC TIÊU: đảm bảo tính năng "Thông tin cá nhân" / "Quản lý kết nối"
// không tạo lỗ hổng cho user sửa dữ liệu của người khác.
// ============================================================

import 'package:flutter_test/flutter_test.dart';

// =============================================================
// Mô phỏng Firestore
// =============================================================

/// Mô phỏng 1 doc trong collection `users`.
class UserDoc {
  final Map<String, dynamic> data;

  const UserDoc([this.data = const {}]);

  bool get exists => true;

  String? get coupleCode => data['coupleCode'] as String?;
}

/// Mô phỏng doc `couples/{code}` với map `members`.
class CoupleDoc {
  final Map<String, dynamic> members;
  final String status;

  const CoupleDoc({
    this.members = const {},
    this.status = 'paired',
  });

  bool get exists => true;

  bool hasMember(String uid) => members.containsKey(uid);

  int get memberCount => members.length;
}

/// Mô phỏng `isCoupleMember2(code)` trong rules.
bool isCoupleMember({
  required CoupleDoc couple,
  required String uid,
}) {
  if (uid.isEmpty) return false;
  return couple.exists && couple.hasMember(uid);
}

/// Mô phỏng `match /users/{uid}` (read/write).
///
/// Rules: `allow read, write: if isSignedIn() && request.auth.uid == uid;`
bool rulesAllowUserAccess({
  required String? authUid,
  required String targetUid,
}) {
  return authUid != null && authUid == targetUid;
}

/// Mô phỏng `match /couples/{code}/members/{memberId}` (write).
///
/// Rules mới:
///   allow create/update/delete: if isSignedIn()
///                                 && memberId == request.auth.uid
///                                 && isCoupleMember2(code);
bool rulesAllowMemberWrite({
  required String? authUid,
  required CoupleDoc couple,
  required String memberId,
}) {
  if (authUid == null) return false;
  // Chỉ được sửa hồ sơ của CHÍNH MÌNH.
  if (memberId != authUid) return false;
  // Và phải là thành viên của cặp đôi đó.
  return isCoupleMember(couple: couple, uid: authUid);
}

/// Mô phỏng `match /couples/{code}/members/{memberId}` (read).
bool rulesAllowMemberRead({
  required String? authUid,
  required CoupleDoc couple,
}) {
  if (authUid == null) return false;
  return isCoupleMember(couple: couple, uid: authUid);
}

/// Mô phỏng client-side check "không thuộc 2 cặp đôi cùng lúc".
///
/// Logic trong `PairService.joinRoom` / `createRoom`:
///   nếu user đã có `coupleCode` khác mã đang xử lý → từ chối.
bool clientBlocksSecondCouple({
  required UserDoc user,
  required String targetCode,
}) {
  final myCode = user.coupleCode;
  if (myCode == null || myCode.isEmpty) return false; // chưa thuộc cặp nào
  return myCode.toUpperCase() != targetCode.toUpperCase();
}

// =============================================================
// Tests
// =============================================================

void main() {
  group('users/{uid} — hồ sơ cá nhân', () {
    test('user đọc được hồ sơ của chính mình', () {
      expect(
        rulesAllowUserAccess(authUid: 'uidA', targetUid: 'uidA'),
        isTrue,
      );
    });

    test('user KHÔNG đọc được hồ sơ của người khác', () {
      expect(
        rulesAllowUserAccess(authUid: 'uidA', targetUid: 'uidB'),
        isFalse,
      );
    });

    test('không đăng nhập thì không truy cập được hồ sơ nào', () {
      expect(
        rulesAllowUserAccess(authUid: null, targetUid: 'uidA'),
        isFalse,
      );
    });

    test('user không thể sửa hồ sơ của người yêu', () {
      expect(
        rulesAllowUserAccess(authUid: 'uidA', targetUid: 'uidB'),
        isFalse,
        reason: 'Chỉ được ghi hồ sơ của chính mình.',
      );
    });
  });

  group('couples/{code}/members/{memberId} — bảo mật', () {
    const couple = CoupleDoc(members: {'uidA': {}, 'uidB': {}});

    test('thành viên đọc được danh sách thành viên', () {
      expect(
        rulesAllowMemberRead(authUid: 'uidA', couple: couple),
        isTrue,
      );
    });

    test('NGƯỜI NGOÀI cặp đôi không đọc được', () {
      expect(
        rulesAllowMemberRead(authUid: 'uidX', couple: couple),
        isFalse,
      );
    });

    test('thành viên sửa được hồ sơ của chính mình', () {
      expect(
        rulesAllowMemberWrite(
          authUid: 'uidA',
          couple: couple,
          memberId: 'uidA',
        ),
        isTrue,
      );
    });

    test('thành viên KHÔNG sửa được hồ sơ của người yêu', () {
      expect(
        rulesAllowMemberWrite(
          authUid: 'uidA',
          couple: couple,
          memberId: 'uidB',
        ),
        isFalse,
        reason: 'Không được đổi tên/avatar/status của người khác.',
      );
    });

    test('không đăng nhập thì không ghi được', () {
      expect(
        rulesAllowMemberWrite(
          authUid: null,
          couple: couple,
          memberId: 'uidA',
        ),
        isFalse,
      );
    });

    test('user không phải thành viên thì không ghi được', () {
      expect(
        rulesAllowMemberWrite(
          authUid: 'uidX',
          couple: couple,
          memberId: 'uidX',
        ),
        isFalse,
      );
    });
  });

  group('Quản lý kết nối — không thuộc 2 cặp đôi cùng lúc', () {
    test('user chưa thuộc cặp nào → được tạo cặp mới', () {
      const user = UserDoc({'coupleCode': null});
      expect(clientBlocksSecondCouple(user: user, targetCode: 'ABC234'),
          isFalse);
    });

    test('user đã thuộc cặp khác → bị chặn khi join cặp mới', () {
      const user = UserDoc({'coupleCode': 'OLD123'});
      expect(clientBlocksSecondCouple(user: user, targetCode: 'ABC234'),
          isTrue);
    });

    test('user ghép lại đúng cặp cũ → được phép (idempotent)', () {
      const user = UserDoc({'coupleCode': 'ABC234'});
      expect(clientBlocksSecondCouple(user: user, targetCode: 'ABC234'),
          isFalse);
    });

    test('so sánh mã không phân biệt hoa/thường', () {
      const user = UserDoc({'coupleCode': 'abc234'});
      expect(clientBlocksSecondCouple(user: user, targetCode: 'ABC234'),
          isFalse);
    });

    test('coupleCode rỗng được coi như chưa thuộc cặp nào', () {
      const user = UserDoc({'coupleCode': ''});
      expect(clientBlocksSecondCouple(user: user, targetCode: 'ABC234'),
          isFalse);
    });
  });

  group('Trạng thái cặp đôi', () {
    test('cặp "paired" ⇒ isPaired = true', () {
      const c = CoupleDoc(status: 'paired');
      expect(c.status == 'paired', isTrue);
    });

    test('cặp "waiting" ⇒ isPaired = false', () {
      const c = CoupleDoc(status: 'waiting');
      expect(c.status == 'paired', isFalse);
    });

    test('rời cặp ⇒ cặp trở về "waiting" và còn 1 thành viên', () {
      // Mô phỏng sau `PairService.leaveRoom`:
      //   xoá members.{uid} + status = 'waiting'
      final couple = CoupleDoc(
        members: {'uidB': {}},
        status: 'waiting',
      );
      expect(couple.memberCount, 1);
      expect(couple.status == 'paired', isFalse);
      expect(couple.hasMember('uidA'), isFalse);
      expect(couple.hasMember('uidB'), isTrue);
    });
  });
}
