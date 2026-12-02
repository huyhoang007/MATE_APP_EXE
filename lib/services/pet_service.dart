import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/couple_model.dart';
import 'auth_service.dart';

/// ============================================================
/// PetService - Toàn bộ logic cập nhật pet (atomic, chống race condition).
///
/// Firestore: couples/{code}.pet
///
/// Nguyên tắc:
///   1. Mọi thao tác ghi chỉ số đều đi qua `runTransaction` để 2 người
///      cùng thao tác không ghi đè lẫn nhau (read-modify-write an toàn).
///   2. Luôn tính lại chỉ số theo thời gian thực (decay) TRƯỚC khi áp dụng
///      thay đổi → kết quả không phụ thuộc thứ tự request.
///   3. Có cooldown chống spam nút.
///   4. Mọi field của `pet` luôn được ghi đủ (kể cả null) — xem [PetState.toMap].
///
class PetService {
  PetService._();
  static final PetService instance = PetService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  static const Duration _timeout = Duration(seconds: 15);

  // ---------- Hằng số gameplay ----------

  /// EXP khi cho ăn.
  static const int feedExp = 15;

  /// EXP khi chơi cùng.
  static const int playExp = 10;

  /// EXP cần cho 1 level.
  static const int expPerLevel = 100;

  /// Tăng hunger khi cho ăn.
  static const double feedHungerGain = 0.20;

  /// Tăng happiness khi chơi cùng.
  static const double playHappinessGain = 0.25;

  /// Cooldown giữa 2 lần cho ăn.
  static const Duration feedCooldown = Duration(minutes: 5);

  /// Cooldown giữa 2 lần chơi.
  static const Duration playCooldown = Duration(minutes: 5);

  /// Tốc độ suy thoại hunger: giảm 0.25 mỗi giờ không cho ăn.
  static const double hungerDecayPerHour = 0.25;

  /// Tốc độ suy thoại happiness: giảm 0.20 mỗi giờ không chơi.
  static const double happinessDecayPerHour = 0.20;

  /// Bonus happiness từ vật phẩm "Mũ Rơm Trái Tim".
  static const double hatHappinessBonus = 0.20;

  /// Bonus happiness từ vật phẩm "Vòng Cổ Chuông Vàng".
  static const double bellHappinessBonus = 0.25;

  /// Hồi phục hunger từ vật phẩm "Bình Sữa Thú Cưng Siêu Cấp".
  static const double milkHungerRestore = 1.0;

  /// Thời gian bonus vật phẩm có hiệu lực.
  static const Duration itemBonusDuration = Duration(hours: 2);

  // ---------- Truy cập Firestore ----------

  DocumentReference<Map<String, dynamic>> _ref(String code) =>
      _db.collection('couples').doc(code);

  /// Stream pet realtime.
  Stream<PetState> watchPet(String code) {
    return _ref(code).snapshots().map((snap) {
      final data = snap.data();
      if (data == null) return const PetState();
      return PetState.fromMap(data['pet'] as Map<String, dynamic>?);
    });
  }

  /// Lấy pet 1 lần.
  Future<PetState> fetchPet(String code) async {
    final snap = await _ref(code).get().timeout(_timeout);
    return PetState.fromMap(snap.data()?['pet'] as Map<String, dynamic>?);
  }

  // ---------- Suy thoái theo thời gian ----------

  /// Tính lại hunger/happiness/bonus theo thời gian đã trôi qua.
  ///
  /// - `hunger` giảm dần theo thời gian kể từ `lastFed`.
  /// - `happiness` giảm dần theo thời gian kể từ `lastPlayed`.
  /// - `bonusHappiness` (từ vật phẩm) suy giảm tuyến tính trong
  ///   [itemBonusDuration] rồi về 0.
  ///
  /// Hàm này **thuần khiết** (pure) — không phụ thuộc thứ tự gọi.
  static PetState applyDecay(
    PetState pet, {
    DateTime? now,
    DateTime? lastUpdate,
  }) {
    final current = now ?? DateTime.now();
    final anchor = lastUpdate ?? pet.lastUpdatedAt ?? current;
    final elapsedHours = current.difference(anchor).inMinutes / 60.0;
    if (elapsedHours <= 0) return pet;

    final sinceFed = pet.lastFed != null
        ? current.difference(pet.lastFed!).inMinutes / 60.0
        : elapsedHours;
    final sincePlayed = pet.lastPlayed != null
        ? current.difference(pet.lastPlayed!).inMinutes / 60.0
        : elapsedHours;

    final hunger =
        (pet.hunger - hungerDecayPerHour * sinceFed).clamp(0.0, 1.0);
    final happiness =
        (pet.happiness - happinessDecayPerHour * sincePlayed).clamp(0.0, 1.0);

    // Bonus vật phẩm suy giảm tuyến tính theo itemBonusDuration.
    var bonus = pet.bonusHappiness;
    if (bonus > 0) {
      final decay = bonus / itemBonusDuration.inMinutes * elapsedHours * 60;
      bonus = (bonus - decay).clamp(0.0, 0.3);
    }

    return pet.copyWith(
      hunger: hunger,
      happiness: happiness,
      bonusHappiness: bonus,
      lastUpdatedAt: current,
    );
  }

  // ---------- Transaction helpers ----------

  /// Áp dụng level-up: EXP vượt 100 → tăng level, giữ phần EXP dư.
  /// Hỗ trợ nhảy nhiều level khi EXP lớn hơn 200.
  static (int level, int exp) applyLevelUp(int level, int exp) {
    var newLevel = level;
    var newExp = exp;
    while (newExp >= expPerLevel) {
      newExp -= expPerLevel;
      newLevel += 1;
    }
    return (newLevel, newExp);
  }

  /// Thực thi transaction trên document cặp đôi, trả về pet đã cập nhật.
  Future<PetState> _mutate(
    String code,
    PetState Function(PetState pet) mutator,
  ) async {
    final ref = _ref(code);
    PetState result = const PetState();

    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final raw = snap.data()?['pet'] as Map<String, dynamic>?;
      final stored = PetState.fromMap(raw);

      // Luôn decay trước khi áp dụng thay đổi → không phụ thuộc thứ tự request.
      final now = DateTime.now();
      final decayed = applyDecay(
        stored,
        now: now,
        lastUpdate: stored.lastUpdatedAt,
      );

      final updated = mutator(decayed).copyWith(lastUpdatedAt: now);
      tx.update(ref, {'pet': updated.toMap()});
      result = updated;
    }).timeout(_timeout);

    return result;
  }

  // ---------- Hành động ----------

  /// Cho pet ăn: +hunger, +EXP, tự lên level.
  ///
  /// Throw [PetException] nếu đang trong thời gian cooldown.
  Future<PetResult> feedPet(String code) async {
    final uid = AuthService.instance.uid;
    if (uid == null) throw const PetException('Chưa đăng nhập.');

    final now = DateTime.now();
    final before = await fetchPet(code);

    // Kiểm tra cooldown (dựa trên lastFed đã lưu).
    if (before.lastFed != null &&
        now.difference(before.lastFed!) < feedCooldown) {
      final remain = feedCooldown - now.difference(before.lastFed!);
      throw PetException(
        'Mochi vừa ăn xong. Thử lại sau ${_formatDuration(remain)} nữa nhé!',
      );
    }

    final updated = await _mutate(code, (pet) {
      final hunger = (pet.hunger + feedHungerGain).clamp(0.0, 1.0);
      final (level, exp) = applyLevelUp(pet.level, pet.exp + feedExp);
      return pet.copyWith(
        hunger: hunger,
        level: level,
        exp: exp,
        lastFed: now,
        totalFeeds: pet.totalFeeds + 1,
      );
    });

    final leveledUp = updated.level > before.level;
    return PetResult(
      pet: updated,
      leveledUp: leveledUp,
      message: leveledUp
          ? '🎉 Mochi lên level ${updated.level} rồi!'
          : '🍖 Mochi đã được ăn! Hunger +20, EXP +$feedExp',
    );
  }

  /// Chơi cùng pet: +happiness, +EXP, tự lên level.
  Future<PetResult> playWithPet(String code) async {
    final uid = AuthService.instance.uid;
    if (uid == null) throw const PetException('Chưa đăng nhập.');

    final now = DateTime.now();
    final before = await fetchPet(code);

    if (before.lastPlayed != null &&
        now.difference(before.lastPlayed!) < playCooldown) {
      final remain = playCooldown - now.difference(before.lastPlayed!);
      throw PetException(
        'Mochi đang cần nghỉ ngơi. Thử lại sau ${_formatDuration(remain)} nữa nhé!',
      );
    }

    final updated = await _mutate(code, (pet) {
      final happiness =
          (pet.happiness + playHappinessGain).clamp(0.0, 1.0);
      final (level, exp) = applyLevelUp(pet.level, pet.exp + playExp);
      return pet.copyWith(
        happiness: happiness,
        level: level,
        exp: exp,
        lastPlayed: now,
        totalPlays: pet.totalPlays + 1,
      );
    });

    final leveledUp = updated.level > before.level;
    return PetResult(
      pet: updated,
      leveledUp: leveledUp,
      message: leveledUp
          ? '🎉 Mochi lên level ${updated.level} rồi!'
          : '🎾 Mochi rất vui! Happiness +25, EXP +$playExp',
    );
  }

  /// Đổi tên pet.
  Future<void> renamePet(String code, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw const PetException('Tên không được để trống.');
    return _ref(code).update({'pet.name': trimmed}).timeout(_timeout);
  }

  /// Dùng 1 vật phẩm Pet từ inventory — áp dụng effect tương ứng.
  ///
  /// Hiệu ứng theo `itemId`:
  ///   - `item_hat_pink`      → +[hatHappinessBonus] happiness (tạm thời)
  ///   - `item_bell_gold`     → +[bellHappinessBonus] happiness (tạm thời)
  ///   - `item_milk_bottle`   → hồi 100% hunger + tăng EXP
  ///
  /// Vật phẩm được đánh dấu `inUse = true` sau khi dùng.
  Future<PetResult> usePetItem(
    String code, {
    required String inventoryDocId,
    required String itemId,
  }) async {
    final uid = AuthService.instance.uid;
    if (uid == null) throw const PetException('Chưa đăng nhập.');

    final now = DateTime.now();
    final before = await fetchPet(code);

    final updated = await _mutate(code, (pet) {
      switch (itemId) {
        case 'item_milk_bottle':
          final (level, exp) = applyLevelUp(pet.level, pet.exp + 5);
          return pet.copyWith(
            hunger: (pet.hunger + milkHungerRestore).clamp(0.0, 1.0),
            level: level,
            exp: exp,
            lastFed: now,
            totalFeeds: pet.totalFeeds + 1,
          );
        case 'item_hat_pink':
        case 'item_bell_gold':
          final double bonus = itemId == 'item_hat_pink'
              ? hatHappinessBonus
              : bellHappinessBonus;
          return pet.copyWith(
            bonusHappiness: (pet.bonusHappiness + bonus).clamp(0.0, 0.3),
            equippedItems: {
              ...pet.equippedItems,
              itemId: now,
            },
          );
        default:
          return pet;
      }
    });

    // Đánh dấu vật phẩm đang dùng.
    await _db
        .collection('couples')
        .doc(code)
        .collection('inventory')
        .doc(inventoryDocId)
        .update({'inUse': true})
        .timeout(_timeout);

    final leveledUp = updated.level > before.level;
    return PetResult(
      pet: updated,
      leveledUp: leveledUp,
      message: _messageForItem(itemId, leveledUp, updated.level),
    );
  }

  /// Bỏ sử dụng vật phẩm Pet (gỡ bonus + gỡ khỏi danh sách đang mặc).
  ///
  /// [FIX] Trước đây chỉ bật/tắt `inUse` trong inventory nhưng **không** gỡ
  /// `bonusHappiness` → pet vẫn giữ bonus sau khi bỏ dùng.
  Future<void> unequipPetItem(
    String code, {
    required String inventoryDocId,
    String? itemId,
  }) async {
    // Gỡ bonus trên pet (trong transaction, an toàn với người khác).
    await _mutate(code, (pet) {
      final next = Map<String, DateTime>.from(pet.equippedItems);
      if (itemId != null) {
        next.remove(itemId);
      } else {
        next.clear();
      }
      return pet.copyWith(
        bonusHappiness: 0,
        equippedItems: next,
      );
    });

    // Tắt cờ trong inventory.
    await _db
        .collection('couples')
        .doc(code)
        .collection('inventory')
        .doc(inventoryDocId)
        .update({'inUse': false})
        .timeout(_timeout);
  }

  /// Gỡ toàn bộ bonus vật phẩm khỏi pet.
  Future<PetState> clearItemBonus(String code) {
    return _mutate(code, (pet) => pet.copyWith(
          bonusHappiness: 0,
          equippedItems: const {},
        ));
  }

  static String _messageForItem(String itemId, bool leveledUp, int level) {
    switch (itemId) {
      case 'item_milk_bottle':
        return leveledUp
            ? '🍼 Mochi no rồi! Và lên level $level nữa!'
            : '🍼 Bình Sữa Siêu Cấp đã hồi 100% độ no cho Mochi!';
      case 'item_hat_pink':
        return '🎩 Mũ Rơm Trái Tim đã tăng 20% điểm vui vẻ cho Mochi!';
      case 'item_bell_gold':
        return '🔔 Vòng Cổ Chuông Vàng đã tăng 25% điểm vui vẻ cho Mochi!';
      default:
        return '✨ Đã dùng vật phẩm Pet!';
    }
  }

  static String _formatDuration(Duration d) {
    if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes % 60}p';
    if (d.inMinutes > 0) return '${d.inMinutes}p';
    return '${d.inSeconds}s';
  }
}

/// Kết quả một thao tác lên pet.
class PetResult {
  final PetState pet;
  final bool leveledUp;
  final String message;

  const PetResult({
    required this.pet,
    required this.leveledUp,
    required this.message,
  });
}

class PetException implements Exception {
  final String message;
  const PetException(this.message);
  @override
  String toString() => message;
}
