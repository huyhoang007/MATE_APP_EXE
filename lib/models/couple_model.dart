import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

/// ============================================================
/// Models cho Couple Home - Realtime Firestore
///
/// Cấu trúc `couples/{code}` (sau khi chuyển sang Firebase Anonymous Auth):
///   code: String
///   startDate: Timestamp
///   status: String "waiting" | "paired"
///   creatorUid: String          - UID người tạo phòng
///   partnerUid: String?         - UID người tham gia
///   members: { uid: { name, avatarUrl, isOnline, batteryLevel,
///                      lastActive, location: { lat, lng }, stayMinutes } }
///   isPremium: bool
///   streakDays: int
///   intimacyScore: int
///   pet: { name, level, exp, hunger, happiness, lastFed, lastPlayed }
//
///
/// Vì `members` là map theo UID nên 2 người có thể vào/ra bất kỳ lúc nào
/// mà vẫn giữ đúng dữ liệu của mình — không phụ thuộc thứ tự user1/user2.
/// ============================================================

// ---------- Location ----------

class GeoLocation {
  final double lat;
  final double lng;

  const GeoLocation({required this.lat, required this.lng});

  factory GeoLocation.fromMap(Map<String, dynamic>? data) {
    if (data == null) return const GeoLocation(lat: 0, lng: 0);
    return GeoLocation(
      lat: (data['lat'] as num?)?.toDouble() ?? 0,
      lng: (data['lng'] as num?)?.toDouble() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {'lat': lat, 'lng': lng};

  LatLng toLatLng() => LatLng(lat, lng);

  bool get isValid => lat != 0 && lng != 0;

  /// Khoảng cách Haversine (km) từ điểm này tới điểm khác.
  double distanceKmTo(GeoLocation other) {
    const R = 6371.0; // Bán kính trái đất km
    final dLat = _toRad(other.lat - lat);
    final dLng = _toRad(other.lng - lng);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_toRad(lat)) *
            math.cos(_toRad(other.lat)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return R * c;
  }

  static double _toRad(double deg) => deg * math.pi / 180;
}

// ---------- UserInfo ----------

class UserInfo {
  final String name;

  /// UID của user trong Firestore (null với dữ liệu legacy).
  final String? uid;
  final String? avatarUrl;
  final bool isOnline;
  final int batteryLevel; // 0..100
  final GeoLocation location;
  final DateTime? lastActive;
  final int? stayMinutes; // Phút ở lại (do client tự tính hoặc set từ server)

  const UserInfo({
    required this.name,
    this.uid,
    this.avatarUrl,
    this.isOnline = false,
    this.batteryLevel = 100,
    this.location = const GeoLocation(lat: 0, lng: 0),
    this.lastActive,
    this.stayMinutes,
  });

  factory UserInfo.fromMap(Map<String, dynamic>? data, {String? uid}) {
    if (data == null) {
      return UserInfo(name: 'Người yêu', uid: uid);
    }
    return UserInfo(
      name: (data['name'] as String?) ?? 'Người yêu',
      uid: (data['uid'] as String?) ?? uid,
      avatarUrl: data['avatarUrl'] as String?,
      isOnline: (data['isOnline'] as bool?) ?? false,
      batteryLevel: ((data['batteryLevel'] as num?)?.toInt()) ?? 100,
      location: GeoLocation.fromMap(data['location'] as Map<String, dynamic>?),
      lastActive: (data['lastActive'] as Timestamp?)?.toDate(),
      stayMinutes: (data['stayMinutes'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        if (uid != null) 'uid': uid,
        if (avatarUrl != null) 'avatarUrl': avatarUrl,
        'isOnline': isOnline,
        'batteryLevel': batteryLevel,
        'location': location.toMap(),
        'lastActive': FieldValue.serverTimestamp(),
        if (stayMinutes != null) 'stayMinutes': stayMinutes,
      };

  UserInfo copyWith({
    String? name,
    String? uid,
    String? avatarUrl,
    bool? isOnline,
    int? batteryLevel,
    GeoLocation? location,
    DateTime? lastActive,
    int? stayMinutes,
  }) {
    return UserInfo(
      name: name ?? this.name,
      uid: uid ?? this.uid,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      isOnline: isOnline ?? this.isOnline,
      batteryLevel: batteryLevel ?? this.batteryLevel,
      location: location ?? this.location,
      lastActive: lastActive ?? this.lastActive,
      stayMinutes: stayMinutes ?? this.stayMinutes,
    );
  }

  /// Phút online gần đây. Ưu tiên `stayMinutes` (server set), fallback `lastActive`.
  int get minutesAgo {
    if (stayMinutes != null) return stayMinutes!;
    if (lastActive == null) return 0;
    return DateTime.now().difference(lastActive!).inMinutes;
  }
}

// ---------- PetState ----------

/// ============================================================
/// PetState - Trạng thái pet cặp đôi.
///
/// Lưu tại Firestore: couples/{code}.pet
///   {
///     name: String
///     level: int
///     exp: int                 (0..99, reset khi lên level)
///     hunger: double           (0..1, 1 = no)
///     happiness: double        (0..1, 1 = vui)
///     bonusHappiness: double   (0..1, bonus tạm từ vật phẩm Pet)
///     lastFed: Timestamp|null
///     lastPlayed: Timestamp|null
///     lastUpdatedAt: Timestamp
///   }
///
/// [Bonus] Tất cả field luôn được ghi (kể cả null) để tránh mất dữ liệu
/// khi dùng `set` không merge — xem [PetState.toMap].
///
class PetState {
  final String name;
  final int level;
  final int exp; // 0..99 (reset khi lên level)
  final double hunger; // 0..1, 1 = no
  final double happiness; // 0..1, 1 = vui

  /// Bonus vui vẻ tạm thời (0..0.3) từ vật phẩm Pet (vd: Mũ Rơm Trái Tim).
  /// Tự suy giảm theo thời gian — xem [PetService.decayBonus].
  final double bonusHappiness;

  final DateTime? lastFed;
  final DateTime? lastPlayed;

  /// Thời điểm cập nhật chỉ số gần nhất — dùng để tính suy thoái theo thời gian.
  final DateTime? lastUpdatedAt;

  const PetState({
    this.name = 'Mochi',
    this.level = 1,
    this.exp = 0,
    this.hunger = 0.5,
    this.happiness = 0.5,
    this.bonusHappiness = 0,
    this.lastFed,
    this.lastPlayed,
    this.lastUpdatedAt,
  });

  factory PetState.fromMap(Map<String, dynamic>? data) {
    if (data == null) return const PetState();
    return PetState(
      name: (data['name'] as String?) ?? 'Mochi',
      level: ((data['level'] as num?)?.toInt()) ?? 1,
      exp: ((data['exp'] as num?)?.toInt()) ?? 0,
      hunger: ((data['hunger'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0),
      happiness:
          ((data['happiness'] as num?)?.toDouble() ?? 0.5).clamp(0.0, 1.0),
      bonusHappiness:
          ((data['bonusHappiness'] as num?)?.toDouble() ?? 0).clamp(0.0, 0.3),
      lastFed: (data['lastFed'] as Timestamp?)?.toDate(),
      lastPlayed: (data['lastPlayed'] as Timestamp?)?.toDate(),
      lastUpdatedAt: (data['lastUpdatedAt'] as Timestamp?)?.toDate(),
    );
  }

  /// Luôn ghi đủ field — kể cả `lastFed`/`lastPlayed` khi null.
  ///
  /// [BUG FIX] Trước đây dùng `if (lastFed != null)` khiến field bị **vắng mặt**
  /// hoàn toàn trong Firestore, gây mất lịch sử sau mỗi lần ghi.
  Map<String, dynamic> toMap() => {
        'name': name,
        'level': level,
        'exp': exp,
        'hunger': hunger,
        'happiness': happiness,
        'bonusHappiness': bonusHappiness,
        'lastFed': lastFed != null ? Timestamp.fromDate(lastFed!) : null,
        'lastPlayed': lastPlayed != null ? Timestamp.fromDate(lastPlayed!) : null,
        'lastUpdatedAt': lastUpdatedAt != null
            ? Timestamp.fromDate(lastUpdatedAt!)
            : FieldValue.serverTimestamp(),
      };

  /// Happiness thực tế = happiness gốc + bonus vật phẩm (không vượt quá 1.0).
  double get effectiveHappiness =>
      (happiness + bonusHappiness).clamp(0.0, 1.0);

  /// EXP cần để lên level tiếp theo (0..100).
  int get expToNextLevel => 100 - exp;

  /// Đã đủ EXP để lên level chưa.
  bool get canLevelUp => exp >= 100;

  PetState copyWith({
    String? name,
    int? level,
    int? exp,
    double? hunger,
    double? happiness,
    double? bonusHappiness,
    DateTime? lastFed,
    DateTime? lastPlayed,
    DateTime? lastUpdatedAt,
    bool clearLastFed = false,
    bool clearLastPlayed = false,
  }) {
    return PetState(
      name: name ?? this.name,
      level: level ?? this.level,
      exp: exp ?? this.exp,
      hunger: hunger ?? this.hunger,
      happiness: happiness ?? this.happiness,
      bonusHappiness: bonusHappiness ?? this.bonusHappiness,
      lastFed: clearLastFed ? null : (lastFed ?? this.lastFed),
      lastPlayed: clearLastPlayed ? null : (lastPlayed ?? this.lastPlayed),
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
    );
  }
}

// ---------- CoupleData ----------

class CoupleData {
  final String code;
  final DateTime startDate;
  final UserInfo user1;
  final UserInfo user2;
  final PetState pet;
  final bool isPremium;
  final int streakDays;
  final int intimacyScore;

  /// Tất cả thành viên theo UID.
  final Map<String, UserInfo> members;

  /// UID của chính user đang xem (dùng để biết user1/user2 là ai).
  final String? currentUid;

  /// Số xu MATE hiện có của cặp đôi.
  final int coins;

  const CoupleData({
    required this.code,
    required this.startDate,
    required this.user1,
    required this.user2,
    required this.pet,
    this.isPremium = false,
    this.streakDays = 0,
    this.intimacyScore = 0,
    this.members = const {},
    this.currentUid,
    this.coins = 0,
  });

  factory CoupleData.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> snap, {
    String? currentUid,
  }) {
    final data = snap.data() ?? {};

    // ---- Đọc members map (cấu trúc mới) ----
    final members = <String, UserInfo>{};
    final rawMembers = data['members'];
    if (rawMembers is Map) {
      for (final entry in rawMembers.entries) {
        final uid = entry.key as String;
        final value = entry.value;
        if (value is Map) {
          members[uid] = UserInfo.fromMap(
            Map<String, dynamic>.from(value),
            uid: uid,
          );
        }
      }
    }

    final creatorUid = data['creatorUid'] as String?;
    final partnerUid = data['partnerUid'] as String?;

    // ---- Legacy fallback: user1 / user2 ----
    // [FIX] Du lieu cu (user1/user2) phai duoc ghep vao `members` de
    // khong bi "mut" khi app ghi `members.{uid}.location` (tu tao map
    // moi => nguoi kia bien mat khoi danh sach thanh vien).
    //
    // Key cua 2 slot legacy suy tu uid that neu co:
    //   user1 <-> creatorUid, user2 <-> partnerUid
    // => nho do currentUid khop duoc dung nguoi, khong con nham sai.
    final rawLegacy1 = data['user1'] as Map<String, dynamic>?;
    final rawLegacy2 = data['user2'] as Map<String, dynamic>?;
    final legacyUser1 = UserInfo.fromMap(rawLegacy1);
    final legacyUser2 = UserInfo.fromMap(rawLegacy2);
    final hasLegacy1 =
        legacyUser1.name != 'Người yêu' || legacyUser1.location.isValid;
    final hasLegacy2 =
        legacyUser2.name != 'Người yêu' || legacyUser2.location.isValid;
    if (hasLegacy1 || hasLegacy2) {
      final key1 = (rawLegacy1?['uid'] as String?) ??
          creatorUid ??
          (hasLegacy1 ? 'legacy_1' : 'legacy_2');
      final key2 = (rawLegacy2?['uid'] as String?) ??
          partnerUid ??
          (hasLegacy2 ? 'legacy_2' : 'legacy_1');
      if (hasLegacy1) {
        members.putIfAbsent(key1, () => legacyUser1.copyWith(uid: key1));
      }
      if (hasLegacy2) {
        members.putIfAbsent(key2, () => legacyUser2.copyWith(uid: key2));
      }
    }

    // Sắp xếp: chính mình là user1, người kia là user2 (dễ cho UI).
    UserInfo me;
    UserInfo partner;
    if (currentUid != null && members.containsKey(currentUid)) {
      me = members[currentUid]!;
      partner = _otherThan(members, currentUid);
    } else if (creatorUid != null && members.containsKey(creatorUid)) {
      me = members[creatorUid]!;
      partner = _otherThan(members, creatorUid);
    } else if (members.isNotEmpty) {
      final list = members.values.toList();
      me = list.first;
      partner = list.length > 1 ? list[1] : const UserInfo(name: 'Người yêu');
    } else {
      me = legacyUser1;
      partner = legacyUser2;
    }

    return CoupleData(
      code: (data['code'] as String?) ?? snap.id,
      startDate:
          (data['startDate'] as Timestamp?)?.toDate() ?? DateTime.now(),
      user1: me,
      user2: partner,
      pet: PetState.fromMap(data['pet'] as Map<String, dynamic>?),
      isPremium: (data['isPremium'] as bool?) ?? false,
      streakDays: ((data['streakDays'] as num?)?.toInt()) ?? 0,
      intimacyScore: ((data['intimacyScore'] as num?)?.toInt()) ?? 0,
      members: members,
      currentUid: currentUid,
      coins: ((data['coins'] as num?)?.toInt()) ?? 0,
    );
  }

  int get daysLoved {
    return DateTime.now().difference(startDate).inDays.abs();
  }

  /// Khoảng cách 2 người (km). Trả về null nếu chưa có vị trí.
  double? get distanceKm {
    if (!user1.location.isValid || !user2.location.isValid) return null;
    return user1.location.distanceKmTo(user2.location);
  }

  /// UID của người kia (partner).
  String? get partnerUid => user2.uid;

  /// UID của chính mình.
  String? get myUid => user1.uid;

  /// Lấy thành viên khác (ngoài `uid`) trong map members.
  static UserInfo _otherThan(Map<String, UserInfo> members, String uid) {
    for (final entry in members.entries) {
      if (entry.key != uid) return entry.value;
    }
    return const UserInfo(name: 'Người yêu');
  }
}
