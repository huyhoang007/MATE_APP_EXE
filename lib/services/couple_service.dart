import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/couple_model.dart';
import 'auth_service.dart';

/// ============================================================
/// CoupleService - Quản lý dữ liệu cặp đôi realtime qua Firestore.
///
/// Tất cả thay đổi đều sync 2 chiều giữa 2 người dùng.
///
/// Cấu trúc:
///   couples/{code}                      -> document chính
///   couples/{code}/members/{uid}        -> thành viên
///   couples/{code}/moments/{id}         -> khoảnh khắc
///   couples/{code}/messages/{id}        -> tin nhắn
///   couples/{code}/notifications/{id}   -> thông báo
///   couples/{code}/wallet/{id}          -> giao dịch xu
///   couples/{code}/quests/{id}          -> thử thách
///   couples/{code}/inventory/{id}       -> vật phẩm
///   couples/{code}/diaries/{dateKey}    -> nhật ký
///   couples/{code}/checkins/{id}        -> check-in
///   couples/{code}/games/{id}           -> kết quả mini-game
/// ============================================================

class CoupleService {
  CoupleService._();
  static final CoupleService instance = CoupleService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  static const String _collection = 'couples';
  static const Duration _callTimeout = Duration(seconds: 12);

  DocumentReference<Map<String, dynamic>> _coupleRef(String code) =>
      _db.collection(_collection).doc(code);

  // ---------- READ ----------

  /// Stream document của cặp đôi. Phát `CoupleData` mỗi khi Firestore thay đổi.
  Stream<CoupleData> watchCouple(String code) {
    return _coupleRef(code).snapshots().map((snap) {
      if (!snap.exists) {
        return CoupleData(
          code: code,
          startDate: DateTime.now(),
          user1: const UserInfo(name: 'Bạn'),
          user2: const UserInfo(name: 'Người yêu'),
          pet: const PetState(),
          currentUid: AuthService.instance.uid,
        );
      }
      return CoupleData.fromDoc(snap, currentUid: AuthService.instance.uid);
    });
  }

  Future<CoupleData?> getOnce(String code) async {
    final snap = await _coupleRef(code).get();
    if (!snap.exists) return null;
    return CoupleData.fromDoc(snap, currentUid: AuthService.instance.uid);
  }

  // ---------- WRITE: Date ----------

  /// Cập nhật ngày bắt đầu yêu.
  Future<void> updateStartDate(String code, DateTime date) {
    return _coupleRef(code).update({
      'startDate': Timestamp.fromDate(date),
    }).timeout(_callTimeout);
  }

  // ---------- WRITE: User ----------

  /// Cập nhật thông tin 1 user theo UID.
  Future<void> updateUser(String code, {required String uid, required UserInfo user}) {
    return _coupleRef(code).update({
      'members.$uid': {
        ...user.toMap(),
        'uid': uid,
      },
    }).timeout(_callTimeout);
  }

  /// Cập nhật tên hiển thị của 1 user.
  Future<void> updateDisplayName(String code, String uid, String name) {
    return _coupleRef(code).update({
      'members.$uid.name': name,
    }).timeout(_callTimeout);
  }

  /// Cập nhật avatar của 1 user.
  Future<void> updateAvatar(String code, String uid, String avatarUrl) {
    return _coupleRef(code).update({
      'members.$uid.avatarUrl': avatarUrl,
    }).timeout(_callTimeout);
  }

  /// Cập nhật trạng thái + giới thiệu của 1 user trong map `members`.
  ///
  /// Ghi theo đường dẫn field (`members.{uid}.status`) nên KHÔNG ghi đè
  /// các field khác của thành viên đó (tên, avatar, vị trí…).
  Future<void> updateMemberStatus({
    required String code,
    required String uid,
    String? status,
    String? bio,
    bool clearStatus = false,
    bool clearBio = false,
  }) {
    final patch = <String, dynamic>{};
    if (clearStatus) {
      patch['members.$uid.status'] = null;
    } else if (status != null) {
      patch['members.$uid.status'] = status;
    }
    if (clearBio) {
      patch['members.$uid.bio'] = null;
    } else if (bio != null) {
      patch['members.$uid.bio'] = bio;
    }
    if (patch.isEmpty) return Future.value();
    return _coupleRef(code).update(patch).timeout(_callTimeout);
  }

  /// Đồng bộ thông tin cá nhân của user lên `couples/{code}/members/{uid}`.
  ///
  /// [avatarUrl] — null nghĩa là KHÔNG thay đổi avatar (giữ nguyên giá
  /// trị cũ), dùng để tránh ghi đè avatar khi user chỉ sửa tên/status.
  ///
  /// Chỉ ghi entry của CHÍNH user hiện tại — Firestore Rules chặn ghi
  /// `members` của thành viên khác.
  Future<void> syncPersonalInfo(
    String code, {
    required String uid,
    required String name,
    String? avatarUrl,
    String? status,
    String? bio,
    bool clearStatus = false,
    bool clearBio = false,
  }) async {
    final patch = <String, dynamic>{
      'members.$uid.name': name,
    };
    if (avatarUrl != null) {
      patch['members.$uid.avatarUrl'] = avatarUrl;
    }
    if (clearStatus) {
      patch['members.$uid.status'] = null;
    } else if (status != null && status.isNotEmpty) {
      patch['members.$uid.status'] = status;
    }
    if (clearBio) {
      patch['members.$uid.bio'] = null;
    } else if (bio != null && bio.isNotEmpty) {
      patch['members.$uid.bio'] = bio;
    }

    await _coupleRef(code).update(patch).timeout(_callTimeout);

    // Đồng bộ thêm vào subcollection `members/{uid}` (nguồn sự thật thứ 2
    // mà Firestore Rules dùng để kiểm tra thành viên).
    final memberRef = _coupleRef(code).collection('members').doc(uid);
    final memberPatch = <String, dynamic>{'name': name};
    if (avatarUrl != null) memberPatch['avatarUrl'] = avatarUrl;
    if (clearStatus) {
      memberPatch['status'] = null;
    } else if (status != null && status.isNotEmpty) {
      memberPatch['status'] = status;
    }
    if (clearBio) {
      memberPatch['bio'] = null;
    } else if (bio != null && bio.isNotEmpty) {
      memberPatch['bio'] = bio;
    }
    await memberRef.set(memberPatch, SetOptions(merge: true)).timeout(_callTimeout);
  }

  /// Cập nhật vị trí của 1 user (theo UID).
  Future<void> updateLocation(String code, {required String uid, required GeoLocation loc}) {
    return _coupleRef(code).update({
      'members.$uid.location': loc.toMap(),
      'members.$uid.lastActive': FieldValue.serverTimestamp(),
    }).timeout(_callTimeout);
  }

  /// Push vị trí bằng tên field trực tiếp (vd: 'members.abc123').
  /// Dùng cho trường hợp tên field lưu trong Firestore khác nickname.
  Future<void> pushLocation({
    required String code,
    required String field, // 'members.{uid}'
    required double lat,
    required double lng,
  }) {
    return _coupleRef(code).update({
      '$field.location': {'lat': lat, 'lng': lng},
      '$field.lastActive': FieldValue.serverTimestamp(),
    }).timeout(_callTimeout);
  }

  /// Cập nhật trạng thái online + pin của 1 user.
  Future<void> updatePresence(
    String code, {
    required String uid,
    required bool isOnline,
    int? batteryLevel,
    int? stayMinutes,
  }) {
    final patch = <String, dynamic>{
      'members.$uid.isOnline': isOnline,
      'members.$uid.lastActive': FieldValue.serverTimestamp(),
    };
    if (batteryLevel != null) patch['members.$uid.batteryLevel'] = batteryLevel;
    if (stayMinutes != null) patch['members.$uid.stayMinutes'] = stayMinutes;
    return _coupleRef(code).update(patch).timeout(_callTimeout);
  }

  // ---------- WRITE: Pet ----------
  //
  // [REFACTOR] Toàn bộ logic pet đã chuyển sang `PetService`
  // (lib/services/pet_service.dart) vì cần transaction + cooldown + decay.
  // Giữ lại các hàm này làm **facade** cho tương thích ngược.

  /// Cập nhật toàn bộ pet (ghi đè object — dùng PetService cho logic chuẩn).
  ///
  /// [NOTE] `PetState.toMap()` luôn xuất đầy đủ key (kể cả `lastFed`,
  /// `lastPlayed` = null) nên ghi đè không làm mất field.
  Future<void> updatePet(String code, PetState pet) {
    return _coupleRef(code).update({
      'pet': pet.toMap(),
    }).timeout(_callTimeout);
  }

  /// Stream pet realtime (facade cho `PetService.watchPet`).
  Stream<PetState> watchPet(String code) {
    return _coupleRef(code).snapshots().map((snap) {
      final data = snap.data();
      if (data == null) return const PetState();
      return PetState.fromMap(data['pet'] as Map<String, dynamic>?);
    });
  }

  /// Lấy pet 1 lần (facade cho `PetService.fetchPet`).
  Future<PetState> fetchPet(String code) async {
    final snap = await _coupleRef(code).get().timeout(_callTimeout);
    return PetState.fromMap(snap.data()?['pet'] as Map<String, dynamic>?);
  }

  /// Đổi tên pet.
  Future<void> renamePet(String code, String name) {
    return _coupleRef(code).update({
      'pet.name': name,
    }).timeout(_callTimeout);
  }

  // ---------- WRITE: Premium & Gamification ----------

  /// Kích hoạt premium.
  Future<void> activatePremium(String code) {
    return _coupleRef(code).update({
      'isPremium': true,
    }).timeout(_callTimeout);
  }

  /// Làm thử thách thân mật: +5 intimacyScore, +1 streakDays.
  Future<void> doIntimacyChallenge(String code) {
    return _coupleRef(code).update({
      'intimacyScore': FieldValue.increment(5),
      'streakDays': FieldValue.increment(1),
    }).timeout(_callTimeout);
  }

  /// Love Touch: +5 intimacyScore.
  Future<void> doLoveTouch(String code) {
    return _coupleRef(code).update({
      'intimacyScore': FieldValue.increment(5),
    }).timeout(_callTimeout);
  }

  /// Xem video nhận thưởng: +10 intimacyScore.
  Future<void> doVideoReward(String code) {
    return _coupleRef(code).update({
      'intimacyScore': FieldValue.increment(10),
    }).timeout(_callTimeout);
  }

  /// Reset streak ngày mới (gọi 1 lần/ngày).
  Future<void> dailyStreakReset(String code) {
    return _coupleRef(code).update({
      'streakDays': FieldValue.increment(1),
    }).timeout(_callTimeout);
  }

  /// Cộng/trừ xu MATE (dùng FieldValue.increment để atomic).
  Future<void> addCoins(String code, int amount) {
    return _coupleRef(code).update({
      'coins': FieldValue.increment(amount),
    }).timeout(_callTimeout);
  }

  // ---------- WRITE: Couple ----------

  /// Cập nhật ghi chú chung của cặp đôi.
  ///
  /// Truyền chuỗi rỗng ⇒ xoá ghi chú (ghi `null`).
  Future<void> updateCoupleNote(String code, String note) {
    final clean = note.trim();
    return _coupleRef(code).update({
      'coupleNote': clean.isEmpty ? null : clean,
    }).timeout(_callTimeout);
  }

  /// Patch 1 phần field của document.
  Future<void> patchCouple(String code, Map<String, dynamic> patch) {
    return _coupleRef(code).update(patch).timeout(_callTimeout);
  }

  // ---------- HELPERS ----------
  //
  // [REFACTOR] Logic cộng EXP / level-up đã chuyển hoàn toàn sang
  // `PetService` (lib/services/pet_service.dart) vì cần transaction,
  // cooldown và suy thoái theo thời gian.
}
