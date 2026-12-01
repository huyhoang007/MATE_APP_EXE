// ============================================================
// FavoritesService - Quản lý danh sách địa điểm yêu thích.
//
// VÌ SAO CẦN FILE NÀY?
// --------------------
// Nút "Lưu yêu thích" ở các màn chi tiết địa điểm (Affiliate +
// Date Planner) trước đây chỉ hiện SnackBar "Đã lưu vào danh sách
// yêu thích 💕" — KHÔNG lưu thật, không có chỗ nào xem lại.
//
// Service này lưu thật để 2 vợ chồng cùng xem / lọc / sửa / xóa.
//
// FIRESTORE
// ---------
//   couples/{coupleId}/favorites/{docId}
//     {
//       placeId: String      (id trong collection `places`)
//       name: String         (snapshot để hiển thị offline)
//       address: String
//       categoryId: String
//       area: String
//       imageAsset: String
//       imageUrl: String?
//       priceText: String
//       note: String         (ghi chú cá nhân)
//       createdAt: Timestamp
//       updatedAt: Timestamp
//     }
//
// docId = coupleId + '_' + placeId → 1 địa điểm chỉ có 1 bản ghi,
// 2 người cùng bấm "Lưu yêu thích" sẽ dùng chung 1 doc.
//
// THIẾT KẾ "WRITE-THROUGH" + CACHE LOCAL
// ---------------------------------------
//   1. Mọi thay đổi ghi NGAY vào SharedPreferences (cache local, theo
//      từng coupleId) → UI phản hồi tức thì, không phụ thuộc mạng.
//   2. Đồng thời ghi lên Firestore (best-effort) → 2 người cùng thấy.
//   3. Một ValueNotifier giữ state trong RAM; UI listen vào nó nên
//      đổi trạng thái là đồng bộ tức thì (không cần reload).
//   4. Khi Firestore trả về dữ liệu (realtime), merge với cache local
//      để không mất mục đã lưu offline.
// ============================================================

import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/date_planner/date_models.dart';

/// Một mục yêu thích.
class FavoritePlace {
  /// Id địa điểm trong collection `places`.
  final String placeId;

  final String name;
  final String address;
  final String categoryId;
  final String area;

  /// Asset nội bộ (fallback khi không có ảnh mạng).
  final String imageAsset;

  /// Ảnh thật từ CDN (có thể null).
  final String? imageUrl;

  final String priceText;

  /// Ghi chú cá nhân của người lưu.
  final String note;

  final DateTime createdAt;
  final DateTime updatedAt;

  const FavoritePlace({
    required this.placeId,
    required this.name,
    this.address = '',
    this.categoryId = 'eat',
    this.area = '',
    this.imageAsset = 'assets/images/affiliate/eat.jpg',
    this.imageUrl,
    this.priceText = '',
    this.note = '',
    required this.createdAt,
    required this.updatedAt,
  });

  /// Ảnh để hiển thị: ưu tiên URL thật, fallback asset nội bộ.
  String get displayImage => imageUrl ?? imageAsset;

  /// Tạo từ 1 [DatePlace] (dùng khi bấm "Lưu yêu thích").
  factory FavoritePlace.fromPlace(DatePlace place) {
    final now = DateTime.now();
    return FavoritePlace(
      placeId: place.id,
      name: place.name,
      address: place.address,
      categoryId: place.category.id,
      area: place.area,
      imageAsset: place.imageAsset,
      imageUrl: place.imageUrl,
      priceText: place.priceText,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Tạo từ dữ liệu thô (dùng cho Affiliate / fallback tĩnh).
  factory FavoritePlace.fromRaw({
    required String placeId,
    required String name,
    String address = '',
    String categoryId = 'eat',
    String area = '',
    String imageAsset = 'assets/images/affiliate/eat.jpg',
    String? imageUrl,
    String priceText = '',
    String note = '',
  }) {
    final now = DateTime.now();
    return FavoritePlace(
      placeId: placeId,
      name: name,
      address: address,
      categoryId: categoryId,
      area: area,
      imageAsset: imageAsset,
      imageUrl: imageUrl,
      priceText: priceText,
      note: note,
      createdAt: now,
      updatedAt: now,
    );
  }

  Map<String, dynamic> toMap() => {
        'placeId': placeId,
        'name': name,
        'address': address,
        'categoryId': categoryId,
        'area': area,
        'imageAsset': imageAsset,
        'imageUrl': imageUrl,
        'priceText': priceText,
        'note': note,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  /// Bản JSON cho fallback local (Timestamp → ISO string).
  Map<String, dynamic> toLocalMap() => {
        ...toMap(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory FavoritePlace.fromMap(Map<String, dynamic> data) {
    final now = DateTime.now();
    DateTime readTs(Object? v) {
      if (v is Timestamp) return v.toDate();
      if (v is DateTime) return v;
      if (v is String) return DateTime.tryParse(v) ?? now;
      return now;
    }

    return FavoritePlace(
      placeId: (data['placeId'] as String?) ?? '',
      name: (data['name'] as String?) ?? 'Địa điểm',
      address: (data['address'] as String?) ?? '',
      categoryId: (data['categoryId'] as String?) ?? 'eat',
      area: (data['area'] as String?) ?? '',
      imageAsset: (data['imageAsset'] as String?) ??
          'assets/images/affiliate/eat.jpg',
      imageUrl: data['imageUrl'] as String?,
      priceText: (data['priceText'] as String?) ?? '',
      note: (data['note'] as String?) ?? '',
      createdAt: readTs(data['createdAt']),
      updatedAt: readTs(data['updatedAt']),
    );
  }

  FavoritePlace copyWith({
    String? name,
    String? address,
    String? note,
    DateTime? updatedAt,
  }) {
    return FavoritePlace(
      placeId: placeId,
      name: name ?? this.name,
      address: address ?? this.address,
      categoryId: categoryId,
      area: area,
      imageAsset: imageAsset,
      imageUrl: imageUrl,
      priceText: priceText,
      note: note ?? this.note,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }
}

class FavoritesService {
  FavoritesService._();
  static final FavoritesService instance = FavoritesService._();

  /// Firestore được khởi tạo lazily: nếu Firebase chưa được init (guest
  /// mode / test) thì service vẫn chạy được với cache local.
  FirebaseFirestore? _db;

  static const Duration _timeout = Duration(seconds: 12);

  /// Prefix key fallback local (kèm coupleId để không lẫn giữa 2 phòng).
  static const String _kLocalPrefix = 'mate_favorites_v1_';

  /// State trong RAM — UI listen vào đây để phản hồi tức thì.
  final ValueNotifier<List<FavoritePlace>> _state =
      ValueNotifier<List<FavoritePlace>>(const []);

  /// Listen-able state cho UI (dùng `ValueListenableBuilder`).
  ValueListenable<List<FavoritePlace>> get listenable => _state;

  /// Trạng thái hiện tại (dùng để kiểm tra nhanh 1 địa điểm).
  List<FavoritePlace> get current => _state.value;

  bool isFavoriteSync(String coupleId, String placeId) {
    if (coupleId.isEmpty) return false;
    return _state.value.any((f) => f.placeId == placeId);
  }

  /// Reset state trong RAM (dùng cho test / đổi phòng).
  @visibleForTesting
  void resetForTest() {
    _state.value = const [];
  }

  /// Firestore instance hoặc null nếu Firebase chưa sẵn sàng.
  FirebaseFirestore? get _firestore {
    if (_db != null) return _db;
    try {
      _db = FirebaseFirestore.instance;
      return _db;
    } catch (_) {
      // Firebase chưa init (guest mode / test) → chỉ dùng cache local.
      return null;
    }
  }

  CollectionReference<Map<String, dynamic>>? _ref(String coupleId) {
    final db = _firestore;
    if (db == null) return null;
    return db.collection('couples').doc(coupleId).collection('favorites');
  }

  /// docId ổn định: 1 địa điểm = 1 bản ghi, 2 người cùng lưu vẫn chung.
  static String _docId(String coupleId, String placeId) =>
      '${coupleId}_$placeId';

  static String _localKey(String coupleId) => '$_kLocalPrefix$coupleId';

  // ------------------------------------------------------------
  // Đọc
  // ------------------------------------------------------------

  /// Stream realtime danh sách yêu thích (mới nhất trước).
  ///
  /// Merge dữ liệu Firestore với cache local để không mất mục đã lưu
  /// khi offline.
  Stream<List<FavoritePlace>> watchFavorites(String coupleId) {
    if (coupleId.isEmpty) return const Stream.empty();

    // Nạp cache local trước để UI có dữ liệu ngay.
    _loadLocal(coupleId).then((local) {
      if (local.isNotEmpty) _mergeIntoState(local);
    });

    final controller = StreamController<List<FavoritePlace>>.broadcast();
    controller.onListen = () {
      controller.add(_state.value);
    };

    final ref = _ref(coupleId);
    if (ref == null) {
      // Firebase chưa sẵn sàng → chỉ dùng cache local.
      return controller.stream;
    }

    final sub = ref
        .orderBy('createdAt', descending: true)
        .snapshots()
        .listen(
      (snap) {
        final remote = snap.docs
            .map((d) => FavoritePlace.fromMap(d.data()))
            .toList();
        _mergeIntoState(remote);
        controller.add(_state.value);
        // Đồng bộ ngược xuống local để lần offline sau có dữ liệu.
        unawaited(_persistLocal(coupleId, _state.value));
      },
      onError: (_) {
        // Firestore lỗi → giữ state local, không crash.
        controller.add(_state.value);
      },
    );

    controller.onCancel = () => sub.cancel();
    return controller.stream;
  }

  /// Lấy 1 lần.
  Future<List<FavoritePlace>> fetchFavorites(String coupleId) async {
    if (coupleId.isEmpty) return const [];
    List<FavoritePlace> out = const [];
    final ref = _ref(coupleId);
    if (ref != null) {
      try {
        final snap = await ref
            .orderBy('createdAt', descending: true)
            .get()
            .timeout(_timeout);
        out = snap.docs.map((d) => FavoritePlace.fromMap(d.data())).toList();
      } catch (_) {
        out = const [];
      }
    }
    final local = await _loadLocal(coupleId);
    final merged = _merge(out, local);
    _setState(merged);
    return merged;
  }

  /// Kiểm tra 1 địa điểm đã được lưu chưa.
  ///
  /// Đồng thời đồng bộ cache local vào state chung để UI phản ánh ngay.
  Future<bool> isFavorite(String coupleId, String placeId) async {
    if (coupleId.isEmpty) return false;

    // Ưu tiên cache trong RAM (đã đồng bộ) → tức thì, không chờ mạng.
    if (isFavoriteSync(coupleId, placeId)) return true;

    bool saved = false;
    final ref = _ref(coupleId);
    if (ref != null) {
      try {
        final doc = await ref
            .doc(_docId(coupleId, placeId))
            .get()
            .timeout(_timeout);
        saved = doc.exists;
      } catch (_) {
        saved = false;
      }
    }
    if (!saved) {
      // Firestore lỗi / chưa có → kiểm tra cache local.
      final local = await _loadLocal(coupleId);
      _mergeIntoState(local);
      saved = local.any((f) => f.placeId == placeId);
    }
    return saved;
  }

  // ------------------------------------------------------------
  // Ghi
  // ------------------------------------------------------------

  /// Lưu 1 địa điểm vào danh sách yêu thích.
  /// Trả về true nếu ghi được lên Firestore.
  Future<bool> addFavorite(
    String coupleId,
    FavoritePlace fav,
  ) async {
    if (coupleId.isEmpty) return false;

    // 1) Cache local + RAM (tức thì).
    final current = _state.value
        .where((f) => f.placeId != fav.placeId)
        .toList()
      ..insert(0, fav);
    _setState(current);
    await _persistLocal(coupleId, current);

    // 2) Firestore (best-effort).
    final ref = _ref(coupleId);
    if (ref == null) return false;
    try {
      await ref
          .doc(_docId(coupleId, fav.placeId))
          .set(fav.toMap())
          .timeout(_timeout);
      return true;
    } catch (_) {
      // Đã lưu local → không mất dữ liệu.
      return false;
    }
  }

  /// Cập nhật (đổi tên / đổi địa chỉ / sửa ghi chú).
  Future<void> updateFavorite(
    String coupleId,
    FavoritePlace fav,
  ) async {
    if (coupleId.isEmpty) return;

    final current = _state.value
        .map((f) => f.placeId == fav.placeId ? fav : f)
        .toList();
    _setState(current);
    await _persistLocal(coupleId, current);

    final ref = _ref(coupleId);
    if (ref == null) return;
    try {
      await ref
          .doc(_docId(coupleId, fav.placeId))
          .set(fav.toMap())
          .timeout(_timeout);
    } catch (_) {
      // Đã lưu local.
    }
  }

  /// Xóa 1 mục khỏi danh sách.
  Future<void> removeFavorite(String coupleId, String placeId) async {
    if (coupleId.isEmpty) return;

    final current = _state.value.where((f) => f.placeId != placeId).toList();
    _setState(current);
    await _persistLocal(coupleId, current);

    final ref = _ref(coupleId);
    if (ref == null) return;
    try {
      await ref
          .doc(_docId(coupleId, placeId))
          .delete()
          .timeout(_timeout);
    } catch (_) {
      // Đã xóa local.
    }
  }

  /// Bật/tắt yêu thích. Trả về trạng thái sau khi thao tác.
  ///
  /// Dùng cho nút toggle ở màn chi tiết địa điểm.
  Future<bool> toggleFavorite(
    String coupleId,
    FavoritePlace fav,
  ) async {
    final saved = await isFavorite(coupleId, fav.placeId);
    if (saved) {
      await removeFavorite(coupleId, fav.placeId);
      return false;
    }
    await addFavorite(coupleId, fav);
    return true;
  }

  // ------------------------------------------------------------
  // State helpers
  // ------------------------------------------------------------

  void _setState(List<FavoritePlace> list) {
    final sorted = [...list]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _state.value = sorted;
  }

  /// Gộp 2 danh sách, ưu tiên bản có `updatedAt` mới hơn.
  List<FavoritePlace> _merge(
    List<FavoritePlace> a,
    List<FavoritePlace> b,
  ) {
    final byId = <String, FavoritePlace>{};
    for (final f in [...a, ...b]) {
      final prev = byId[f.placeId];
      if (prev == null || f.updatedAt.isAfter(prev.updatedAt)) {
        byId[f.placeId] = f;
      }
    }
    return byId.values.toList();
  }

  void _mergeIntoState(List<FavoritePlace> incoming) {
    _setState(_merge(_state.value, incoming));
  }

  // ------------------------------------------------------------
  // Fallback local (SharedPreferences)
  // ------------------------------------------------------------

  Future<void> _persistLocal(
    String coupleId,
    List<FavoritePlace> list,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _localKey(coupleId),
        list.map((f) => jsonEncode(f.toLocalMap())).toList(),
      );
    } catch (_) {
      // ignore
    }
  }

  Future<List<FavoritePlace>> _loadLocal(String coupleId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_localKey(coupleId)) ?? <String>[];
      final out = <FavoritePlace>[];
      for (final s in raw) {
        try {
          final j = jsonDecode(s) as Map<String, dynamic>;
          out.add(FavoritePlace.fromMap(j));
        } catch (_) {
          // Bỏ qua bản ghi hỏng.
        }
      }
      out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return out;
    } catch (_) {
      return const [];
    }
  }
}
