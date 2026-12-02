import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

import 'premium_policy.dart';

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

  /// Trạng thái cá nhân ngắn (VD: "Đang hạnh phúc 🥰") — hiển thị dưới tên.
  final String? status;

  /// Giới thiệu bản thân (ngắn).
  final String? bio;

  const UserInfo({
    required this.name,
    this.uid,
    this.avatarUrl,
    this.status,
    this.bio,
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
      status: data['status'] as String?,
      bio: data['bio'] as String?,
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
        if (status != null) 'status': status,
        if (bio != null) 'bio': bio,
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
    String? status,
    String? bio,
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
      status: status ?? this.status,
      bio: bio ?? this.bio,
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
///     name: String             — tên pet (mặc định 'Mochi')
///     level: int               — cấp độ (>= 1)
///     exp: int                 — EXP hiện tại (0..99, reset khi lên level)
///     hunger: double           — độ no (0..1, 1 = no)
///     happiness: double        — độ vui (0..1, 1 = vui)
///     bonusHappiness: double   — bonus vui tạm từ vật phẩm Pet (0..0.3)
///     totalFeeds: int          — tổng số lần cho ăn (thống kê)
///     totalPlays: int          — tổng số lần chơi (thống kê)
///     lastFed: Timestamp|null  — lần cho ăn gần nhất
///     lastPlayed: Timestamp|null— lần chơi gần nhất
///     lastUpdatedAt: Timestamp  — mốc cập nhật chỉ số (dùng tính suy thoái)
///     equippedItems: { itemId: Timestamp } — vật phẩm Pet đang mặc
///   }
///
/// [QUY TẮC] Mọi field luôn được ghi đầy đủ (kể cả `null`) để không mất
/// key khi ghi/cập nhật — xem [PetState.toMap].
/// [QUY TẮC] `fromMap` không bao giờ throw với dữ liệu thiếu/sai kiểu.
class PetState {
  /// Tên pet hiển thị.
  final String name;

  /// Cấp độ hiện tại (>= 1).
  final int level;

  /// EXP hiện tại (0..99). Khi đạt 100 → tăng level, giữ phần dư.
  final int exp;

  /// Độ no (0..1). 1 = no bụng, 0 = đói.
  final double hunger;

  /// Độ vui gốc (0..1), KHÔNG gồm bonus vật phẩm.
  final double happiness;

  /// Bonus vui tạm thời từ vật phẩm Pet (vd: Mũ Rơm Trái Tim).
  /// Tự suy giảm theo thời gian — xem `PetService.applyDecay`.
  final double bonusHappiness;

  /// Tổng số lần cho ăn (thống kê, không bị reset).
  final int totalFeeds;

  /// Tổng số lần chơi (thống kê, không bị reset).
  final int totalPlays;

  /// Lần cho ăn gần nhất (null nếu chưa bao giờ).
  final DateTime? lastFed;

  /// Lần chơi gần nhất (null nếu chưa bao giờ).
  final DateTime? lastPlayed;

  /// Mốc cập nhật chỉ số gần nhất — dùng để tính suy thoái theo thời gian.
  final DateTime? lastUpdatedAt;

  /// Map vật phẩm Pet đang mặc: `itemId` → thời điểm trang bị.
  final Map<String, DateTime> equippedItems;

  const PetState({
    this.name = 'Mochi',
    this.level = 1,
    this.exp = 0,
    this.hunger = 0.5,
    this.happiness = 0.5,
    this.bonusHappiness = 0,
    this.totalFeeds = 0,
    this.totalPlays = 0,
    this.lastFed,
    this.lastPlayed,
    this.lastUpdatedAt,
    this.equippedItems = const {},
  });

  /// EXP cần cho 1 level.
  static const int expPerLevel = 100;

  /// Đọc pet từ map Firestore — **không bao giờ throw**.
  ///
  /// - Thiếu field → dùng giá trị mặc định.
  /// - Sai kiểu số (`int`/`double` lẫn lộn) → ép kiểu qua `num`.
  /// - `Timestamp` / `DateTime` / `null` / `int` (epoch millis) → đều parse được.
  factory PetState.fromMap(Map<String, dynamic>? data) {
    if (data == null || data.isEmpty) return const PetState();

    return PetState(
      name: _asString(data['name'], fallback: 'Mochi'),
      level: _asInt(data['level'], fallback: 1).clamp(1, 999999),
      exp: _asInt(data['exp'], fallback: 0).clamp(0, expPerLevel),
      hunger: _asDouble(data['hunger'], fallback: 0.5).clamp(0.0, 1.0),
      happiness: _asDouble(data['happiness'], fallback: 0.5).clamp(0.0, 1.0),
      bonusHappiness:
          _asDouble(data['bonusHappiness'], fallback: 0).clamp(0.0, 0.3),
      totalFeeds: _asInt(data['totalFeeds'], fallback: 0).clamp(0, 9999999),
      totalPlays: _asInt(data['totalPlays'], fallback: 0).clamp(0, 9999999),
      lastFed: _asDateTime(data['lastFed']),
      lastPlayed: _asDateTime(data['lastPlayed']),
      lastUpdatedAt: _asDateTime(data['lastUpdatedAt']),
      equippedItems: _asStringMap(data['equippedItems']),
    );
  }

  /// Ghi pet ra map Firestore — **luôn đủ key**.
  ///
  /// [FIX] Trước đây dùng `if (lastFed != null)` khiến field bị **vắng mặt**
  /// hoàn toàn trong Firestore → mất lịch sử sau mỗi lần ghi.
  Map<String, dynamic> toMap() => {
        'name': name,
        'level': level,
        'exp': exp,
        'hunger': hunger,
        'happiness': happiness,
        'bonusHappiness': bonusHappiness,
        'totalFeeds': totalFeeds,
        'totalPlays': totalPlays,
        'lastFed': _toFirestoreTime(lastFed),
        'lastPlayed': _toFirestoreTime(lastPlayed),
        'lastUpdatedAt': _toFirestoreTime(lastUpdatedAt) ??
            FieldValue.serverTimestamp(),
        'equippedItems': {
          for (final entry in equippedItems.entries)
            entry.key: Timestamp.fromDate(entry.value),
        },
      };

  // ------------------------------------------------------------
  // Getters tiện ích
  // ------------------------------------------------------------

  /// Happiness thực tế = happiness gốc + bonus vật phẩm (không vượt quá 1.0).
  double get effectiveHappiness =>
      (happiness + bonusHappiness).clamp(0.0, 1.0);

  /// EXP cần thêm để lên level tiếp theo (0..100).
  int get expToNextLevel => expPerLevel - exp;

  /// Đã đủ EXP để lên level chưa.
  bool get canLevelUp => exp >= expPerLevel;

  /// Pet có đang mặc vật phẩm nào không.
  bool get hasEquippedItems => equippedItems.isNotEmpty;

  /// Có thể cho ăn ngay không (dựa trên cooldown 5 phút).
  bool get canFeed =>
      lastFed == null || DateTime.now().difference(lastFed!).inMinutes >= 5;

  /// Có thể chơi ngay không (dựa trên cooldown 5 phút).
  bool get canPlay =>
      lastPlayed == null ||
      DateTime.now().difference(lastPlayed!).inMinutes >= 5;

  PetState copyWith({
    String? name,
    int? level,
    int? exp,
    double? hunger,
    double? happiness,
    double? bonusHappiness,
    int? totalFeeds,
    int? totalPlays,
    DateTime? lastFed,
    DateTime? lastPlayed,
    DateTime? lastUpdatedAt,
    Map<String, DateTime>? equippedItems,
    bool clearLastFed = false,
    bool clearLastPlayed = false,
    bool clearLastUpdatedAt = false,
  }) {
    return PetState(
      name: name ?? this.name,
      level: level ?? this.level,
      exp: exp ?? this.exp,
      hunger: hunger ?? this.hunger,
      happiness: happiness ?? this.happiness,
      bonusHappiness: bonusHappiness ?? this.bonusHappiness,
      totalFeeds: totalFeeds ?? this.totalFeeds,
      totalPlays: totalPlays ?? this.totalPlays,
      lastFed: clearLastFed ? null : (lastFed ?? this.lastFed),
      lastPlayed: clearLastPlayed ? null : (lastPlayed ?? this.lastPlayed),
      lastUpdatedAt: clearLastUpdatedAt
          ? null
          : (lastUpdatedAt ?? this.lastUpdatedAt),
      equippedItems: equippedItems ?? this.equippedItems,
    );
  }

  // ------------------------------------------------------------
  // Parse helpers — an toàn tuyệt đối
  // ------------------------------------------------------------

  static String _asString(Object? value, {String fallback = ''}) {
    if (value == null) return fallback;
    if (value is String) return value.isEmpty ? fallback : value;
    return value.toString();
  }

  static int _asInt(Object? value, {int fallback = 0}) {
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  static double _asDouble(Object? value, {double fallback = 0}) {
    if (value == null) return fallback;
    if (value is double) return value;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? fallback;
    return fallback;
  }

  /// Parse thời gian từ nhiều kiểu: Timestamp / DateTime / int (millis) / String.
  static DateTime? _asDateTime(Object? value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  /// Chuyển DateTime → Timestamp (null → null, không bỏ field).
  static Object? _toFirestoreTime(DateTime? value) =>
      value != null ? Timestamp.fromDate(value) : null;

  /// Parse map `String → DateTime` (vật phẩm đang trang bị).
  static Map<String, DateTime> _asStringMap(Object? value) {
    if (value is! Map) return const {};
    final result = <String, DateTime>{};
    value.forEach((key, val) {
      if (key is String) {
        final parsed = _asDateTime(val);
        if (parsed != null) result[key] = parsed;
      }
    });
    return result;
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

  /// Ghi chú chung của cặp đôi (màn hình "Thông tin cặp đôi").
  final String? coupleNote;

  /// Ngày ghép đôi (set khi user thứ 2 tham gia) — null nếu chưa ghép.
  final DateTime? connectedAt;

  /// Trạng thái cặp đôi: 'waiting' | 'paired'.
  final String status;

  /// Ngày kích hoạt Premium (server ghi khi webhook SePay bật Premium).
  ///
  /// Nguồn: `couples/{code}.premiumActivatedAt` (backend/sepay_webhook.js).
  final DateTime? premiumActivatedAt;

  /// Ngày hết hạn Premium (server ghi khi webhook SePay bật Premium).
  ///
  /// Nguồn: `couples/{code}.premiumExpiresAt` (backend/sepay_webhook.js).
  /// Có thể null nếu cặp được bật Premium thủ công (activate_premium.js)
  /// ⇒ coi như không có hạn dùng.
  final DateTime? premiumExpiresAt;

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
    this.coupleNote,
    this.connectedAt,
    this.status = 'waiting',
    this.premiumActivatedAt,
    this.premiumExpiresAt,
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
      coupleNote: data['coupleNote'] as String?,
      connectedAt: (data['connectedAt'] as Timestamp?)?.toDate(),
      status: (data['status'] as String?) ?? 'waiting',
      premiumActivatedAt: (data['premiumActivatedAt'] as Timestamp?)?.toDate(),
      premiumExpiresAt: (data['premiumExpiresAt'] as Timestamp?)?.toDate(),
    );
  }

  int get daysLoved {
    return DateTime.now().difference(startDate).inDays.abs();
  }

  /// Cặp đôi đã ghép chưa?
  bool get isPaired => status == 'paired';

  // ============================================================
  // Premium — nguồn sự thật DUY NHẤT cho cả Profile + Settings
  // ============================================================
  //
  // [QUY TẮC]
  //   Premium chỉ "đang kích hoạt" khi:
  //     1) `isPremium == true` (backend đã bật), VÀ
  //     2) chưa hết hạn (`premiumExpiresAt` null hoặc > hiện tại).
  //
  // [VÌ SAO CẦN (2)]
  //   `isPremium` là bool "đã từng bật" — không tự tắt khi hết hạn.
  //   Nếu chỉ dựa vào `isPremium` thì user đã hết hạn vẫn thấy màn hình
  //   "đang kích hoạt" và KHÔNG thấy màn hình mua lại.
  //
  // [NHẤT QUÁN]
  //   Profile tab (`_PremiumBanner`) và màn hình "Quản lý Premium"
  //   đều dùng `hasActivePremium` này ⇒ không thể lệch trạng thái.

  /// Premium đang có hiệu lực (đã bật VÀ chưa hết hạn).
  bool get hasActivePremium => PremiumPolicy.hasActivePremium(
        isPremium,
        premiumExpiresAt,
      );

  /// Premium đã bật nhưng ĐÃ HẾT HẠN ⇒ cần mua lại / gia hạn.
  bool get isPremiumExpired => PremiumPolicy.isExpired(
        isPremium,
        premiumExpiresAt,
      );

  /// Số ngày còn lại của gói Premium (0 nếu đã hết hạn / chưa bật).
  ///
  /// Trả về null nếu gói không có ngày hết hạn (bật thủ công).
  int? get premiumDaysRemaining => PremiumPolicy.daysRemaining(
        premiumExpiresAt,
      );

  /// Còn ≤ 7 ngày nữa hết hạn ⇒ cảnh báo "sắp hết hạn".
  bool get isPremiumExpiringSoon => PremiumPolicy.isExpiringSoon(
        isPremium,
        premiumExpiresAt,
      );

  /// Ngày kỷ niệm tiếp theo (tháng/năm giống startDate, sắp tới nhất).
  ///
  /// Trả về null nếu chưa có startDate hợp lệ.
  ///
  /// [LƯU Ý] Ngày 29/02 — năm không chia hết 4 sẽ lùi về 28/02.
  DateTime? get nextAnniversary {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    var candidate = _anniversaryIn(now.year);
    if (!candidate.isAfter(today)) {
      candidate = _anniversaryIn(now.year + 1);
    }
    return candidate;
  }

  /// Ngày kỷ niệm trong một năm cụ thể.
  DateTime _anniversaryIn(int year) {
    final day = startDate.day;
    final month = startDate.month;
    // 29/02 → năm không nhuận: dùng 28/02.
    final lastDay = DateTime(year, month + 1, 0).day;
    final safeDay = day > lastDay ? lastDay : day;
    return DateTime(year, month, safeDay);
  }

  /// Số ngày còn lại tới kỷ niệm tiếp theo.
  int? get daysToNextAnniversary {
    final next = nextAnniversary;
    if (next == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return next.difference(today).inDays;
  }

  /// Kỷ niệm đã qua (năm gần nhất) — dùng để hiển thị "Năm N".
  int? get yearsTogether {
    final now = DateTime.now();
    var years = now.year - startDate.year;
    final hadAnniversary = _anniversaryIn(now.year).isBefore(
      DateTime(now.year, now.month, now.day),
    );
    if (!hadAnniversary) years -= 1;
    return years < 0 ? 0 : years;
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
