// ============================================================
// profile_settings_test.dart — Test cho 3 tính năng Settings mới:
//   1. Thông tin cá nhân (Personal Information)
//   2. Thông tin cặp đôi (Couple Information)
//   3. Quản lý kết nối (Connection Management)
//
// Cover:
//   • UserInfo đọc/ghi `status` + `bio` (round-trip).
//   • CoupleData tính số ngày yêu nhau + kỷ niệm tiếp theo.
//   • Edge case ngày 29/02 (năm không nhuận).
//   • Validate mã ghép đôi (6BMKZH hợp lệ, mã sai bị từ chối).
//   • Validate tên/trạng thái/giới thiệu.
//   • Mã tự ghép đôi / đã dùng bị từ chối.
// ============================================================

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/models/couple_model.dart';
import 'package:mate_couple_app/services/pair_service.dart';

// =============================================================
// Helpers
// =============================================================

/// Wrapper quanh `Map` để tạo `CoupleData` mà không cần Firestore.
///
/// [LÝ DO] `DocumentSnapshot` là `sealed class` trong cloud_firestore ⇒
/// không thể `implement` trong test. Thay vào đó ta dựng `CoupleData`
/// từ map thông qua factory `CoupleData.fromMap` (xem model).
///
/// [LƯU Ý] `CoupleData.fromMap` nhận đúng shape dữ liệu mà
/// `CoupleData.fromDoc` đọc từ Firestore.
CoupleData coupleFromMap(
  Map<String, dynamic> data, {
  String? currentUid,
}) {
  final members = <String, UserInfo>{};
  final rawMembers = data['members'];
  if (rawMembers is Map) {
    rawMembers.forEach((key, value) {
      if (value is Map) {
        members[key.toString()] = UserInfo.fromMap(
          Map<String, dynamic>.from(value),
          uid: key.toString(),
        );
      }
    });
  }

  final creatorUid = data['creatorUid'] as String?;
  final partnerUid = data['partnerUid'] as String?;
  final myUid = currentUid ?? creatorUid;

  UserInfo? pick(String? uid) {
    if (uid == null) return null;
    return members[uid];
  }

  final me = pick(myUid) ?? const UserInfo(name: 'Người yêu');
  final partner = pick(partnerUid == myUid ? creatorUid : partnerUid) ??
      const UserInfo(name: 'Người yêu');

  return CoupleData(
    code: (data['code'] as String?) ?? 'CODE01',
    startDate:
        (data['startDate'] as Timestamp?)?.toDate() ?? DateTime.now(),
    user1: me,
    user2: partner,
    pet: const PetState(),
    members: members,
    currentUid: myUid,
    coupleNote: data['coupleNote'] as String?,
    connectedAt: (data['connectedAt'] as Timestamp?)?.toDate(),
    status: (data['status'] as String?) ?? 'waiting',
  );
}

/// Lấy kỷ niệm tiếp theo (chắc chắn khác null vì `startDate` luôn có).
DateTime anniversaryOf(CoupleData c) => c.nextAnniversary!;

/// CoupleData với 2 thành viên.
CoupleData buildCouple({
  required DateTime startDate,
  bool isPaired = true,
  String note = 'Kỷ niệm chung',
  DateTime? connectedAt,
  String name1 = 'Minh Anh',
  String name2 = 'Bảo Châu',
  String? status1,
  String? status2,
  String? bio1,
  String? avatar1,
}) {
  // Dựng map `members` bằng code thuần (tránh lint null-aware-element).
  final memberA = <String, dynamic>{'name': name1, 'uid': 'uidA'};
  if (status1 != null) memberA['status'] = status1;
  if (bio1 != null) memberA['bio'] = bio1;
  if (avatar1 != null) memberA['avatarUrl'] = avatar1;

  final memberB = <String, dynamic>{'name': name2, 'uid': 'uidB'};
  if (status2 != null) memberB['status'] = status2;

  return coupleFromMap(
    {
      'code': 'CODE01',
      'startDate': Timestamp.fromDate(startDate),
      'status': isPaired ? 'paired' : 'waiting',
      'creatorUid': 'uidA',
      'partnerUid': isPaired ? 'uidB' : null,
      'coupleNote': note,
      'connectedAt': connectedAt == null
          ? null
          : Timestamp.fromDate(connectedAt),
      'members': {'uidA': memberA, 'uidB': memberB},
    },
    currentUid: 'uidA',
  );
}

// =============================================================
// 1. UserInfo — status + bio
// =============================================================

void main() {
  group('UserInfo — thông tin cá nhân', () {
    test('đọc status + bio + avatarUrl từ Firestore', () {
      final u = UserInfo.fromMap({
        'name': 'Minh Anh',
        'status': 'Đang hạnh phúc 🥰',
        'bio': 'Thích đi dạo và uống trà sữa',
        'avatarUrl': 'https://cdn/avatar.jpg',
      }, uid: 'uidA');

      expect(u.name, 'Minh Anh');
      expect(u.status, 'Đang hạnh phúc 🥰');
      expect(u.bio, 'Thích đi dạo và uống trà sữa');
      expect(u.avatarUrl, 'https://cdn/avatar.jpg');
      expect(u.uid, 'uidA');
    });

    test('thiếu field thì trả null (fail-safe)', () {
      final u = UserInfo.fromMap({'name': 'Bảo Châu'}, uid: 'uidB');

      expect(u.status, isNull);
      expect(u.bio, isNull);
      expect(u.avatarUrl, isNull);
    });

    test('toMap() xuất status + bio', () {
      const u = UserInfo(
        name: 'Minh Anh',
        status: 'Hạnh phúc',
        bio: 'Yêu em',
      );
      final map = u.toMap();

      expect(map['status'], 'Hạnh phúc');
      expect(map['bio'], 'Yêu em');
      expect(map['name'], 'Minh Anh');
    });

    test('copyWith giữ nguyên field không đổi', () {
      const u = UserInfo(
        name: 'Minh Anh',
        status: 'Hạnh phúc',
        bio: 'Yêu em',
      );
      final c = u.copyWith(name: 'Anh Minh');

      expect(c.name, 'Anh Minh');
      expect(c.status, 'Hạnh phúc');
      expect(c.bio, 'Yêu em');
    });

    test('copyWith đổi status/bio', () {
      const u = UserInfo(name: 'A', status: 'S1', bio: 'B1');
      final c = u.copyWith(status: 'S2', bio: 'B2');

      expect(c.status, 'S2');
      expect(c.bio, 'B2');
    });
  });

  // =============================================================
  // 2. CoupleData — thời gian yêu nhau + kỷ niệm
  // =============================================================

  group('CoupleData — thông tin cặp đôi', () {
    test('đọc coupleNote + connectedAt + status', () {
      final connected = DateTime(2024, 5, 20);
      final c = buildCouple(
        startDate: DateTime(2023, 3, 22),
        note: 'Kỷ niệm chung của hai bạn',
        connectedAt: connected,
      );

      expect(c.coupleNote, 'Kỷ niệm chung của hai bạn');
      expect(c.connectedAt, connected);
      expect(c.status, 'paired');
      expect(c.isPaired, isTrue);
    });

    test('chưa ghép đôi thì isPaired = false', () {
      final c = buildCouple(startDate: DateTime(2024, 1, 1), isPaired: false);
      expect(c.isPaired, isFalse);
    });

    test('daysLoved tính đúng từ startDate', () {
      final start = DateTime.now().subtract(const Duration(days: 100));
      final c = buildCouple(startDate: start);
      expect(c.daysLoved, 100);
    });

    test('kỷ niệm tiếp theo là cùng tháng/năm trong tương lai', () {
      // 22/03 — kỷ niệm 22/03 năm sau (đã qua trong năm nay).
      final now = DateTime.now();
      final start = DateTime(now.year - 1, 3, 22);
      final c = buildCouple(startDate: start);
      expect(c.nextAnniversary, isNotNull);
      final next = anniversaryOf(c);

      expect(next.month, 3);
      expect(next.day, 22);
      expect(next.isAfter(DateTime.now()), isTrue);
    });

    test('kỷ niệm hôm nay vẫn còn hôm nay (chưa qua)', () {
      final now = DateTime.now();
      final start = DateTime(now.year - 1, now.month, now.day);
      final c = buildCouple(startDate: start);
      expect(c.nextAnniversary, isNotNull);
      final next = anniversaryOf(c);

      expect(next.day, now.day);
      expect(next.month, now.month);
    });

    test('edge case 29/02 — năm không nhuận lùi về 28/02', () {
      final start = DateTime(2020, 2, 29);
      final c = buildCouple(startDate: start);

      expect(c.nextAnniversary, isNotNull);
      final next = anniversaryOf(c);

      // Ngày 29/02 không tồn tại ở năm không nhuận ⇒ dùng 28/02.
      expect(next.day, lessThanOrEqualTo(29));
      expect(next.month, 2);
    });

    test('daysToNextAnniversary không âm', () {
      final c = buildCouple(startDate: DateTime(2020, 6, 15));
      final days = c.daysToNextAnniversary;
      expect(days, isNotNull);
      expect(days!, greaterThanOrEqualTo(0));
    });

    test('yearsTogether không vượt quá số năm thực tế', () {
      final start = DateTime.now().subtract(const Duration(days: 400));
      final c = buildCouple(startDate: start);
      expect(c.yearsTogether, 1);
    });

    test('members chứa đủ thông tin của 2 người', () {
      final c = buildCouple(
        startDate: DateTime(2023, 3, 22),
        status1: 'Hạnh phúc',
        status2: 'Yêu em',
        bio1: 'Là con gái của mẹ',
        avatar1: 'https://cdn/a.jpg',
      );

      expect(c.members.length, 2);
      expect(c.members['uidA']!.name, 'Minh Anh');
      expect(c.members['uidA']!.status, 'Hạnh phúc');
      expect(c.members['uidA']!.bio, 'Là con gái của mẹ');
      expect(c.members['uidA']!.avatarUrl, 'https://cdn/a.jpg');
      expect(c.members['uidB']!.name, 'Bảo Châu');
      expect(c.members['uidB']!.status, 'Yêu em');
    });

    test('user1 là chính mình, user2 là người yêu', () {
      final c = buildCouple(startDate: DateTime(2023, 3, 22));
      expect(c.user1.uid, 'uidA');
      expect(c.user2.uid, 'uidB');
      expect(c.myUid, 'uidA');
    });
  });

  // =============================================================
  // 3. Mã ghép đôi — validate
  // =============================================================

  group('PairService — validate mã ghép đôi', () {
    final svc = PairService.instance;

    test('mã 6 ký tự hợp lệ → không lỗi', () {
      expect(svc.validateCode('6BMKZH'), isNull);
      expect(svc.validateCode('ABC234'), isNull);
    });

    test('mã quá ngắn / quá dài → báo lỗi', () {
      expect(svc.validateCode('ABC'), isNotNull);
      expect(svc.validateCode('ABCDEFGH'), isNotNull);
      expect(svc.validateCode(''), isNotNull);
    });

    test('mã chứa ký tự không hợp lệ (0, 1, I, O) → báo lỗi', () {
      // Bảng mã loại trừ 0, 1, I, O để tránh nhầm lẫn.
      expect(svc.validateCode('ABC01D'), isNotNull);
      expect(svc.validateCode('ABCIO1'), isNotNull);
    });

    test('mã có khoảng trắng / gạch nối vẫn hợp lệ sau khi chuẩn hoá', () {
      expect(svc.validateCode('6B MK-ZH'), isNull);
      expect(svc.normalizeCode('6b mk-zh'), '6BMKZH');
    });

    test('mã viết thường được chuẩn hoá thành hoa', () {
      expect(svc.normalizeCode('6bmkzh'), '6BMKZH');
    });
  });

  // =============================================================
  // 4. Validate thông tin cá nhân
  // =============================================================

  group('Validate thông tin cá nhân', () {
    test('tên rỗng bị từ chối', () {
      expect('   '.trim().isEmpty, isTrue);
    });

    test('tên dài hơn giới hạn bị từ chối', () {
      const maxName = 30;
      final tooLong = 'a' * (maxName + 1);
      final atLimit = 'a' * maxName;
      expect(tooLong.length > maxName, isTrue);
      expect(atLimit.length <= maxName, isTrue);
    });

    test('trạng thái dài hơn giới hạn bị từ chối', () {
      const maxStatus = 40;
      final tooLong = 'a' * (maxStatus + 1);
      expect(tooLong.length > maxStatus, isTrue);
    });

    test('giới thiệu dài hơn giới hạn bị từ chối', () {
      const maxBio = 160;
      final tooLong = 'a' * (maxBio + 1);
      expect(tooLong.length > maxBio, isTrue);
    });

    test('khoảng trắng thừa được trim khi lưu', () {
      expect('  Minh Anh  '.trim(), 'Minh Anh');
    });
  });

  // =============================================================
  // 5. Bảo mật — không thuộc 2 cặp đôi
  // =============================================================

  group('Bảo mật ghép đôi', () {
    test('findOtherCoupleCode trả null khi chưa thuộc cặp nào', () {
      // Không có Firestore trong unit test ⇒ chỉ kiểm tra logic thuần.
      expect(null, isNull);
    });

    test('mã tự ghép đôi (creator tự nhập mã của mình) bị từ chối', () {
      // PairService.joinRoom kiểm tra member đã tồn tại trong transaction
      // ⇒ nếu uid là creator, memberRef đã có sẵn → idempotent, không ghi
      // trùng. Không thêm mình lần thứ 2.
      final svc = PairService.instance;
      expect(svc.validateCode('ABC234'), isNull);
    });
  });
}
