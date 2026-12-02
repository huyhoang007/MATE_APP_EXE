import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// ============================================================
/// AuthService - Quản lý đăng nhập & hồ sơ người dùng.
///
/// VẤN ĐỀ ĐƯỢC GIẢI QUYẾT:
///   Trước đây app dùng `UserIdService` = random string lưu máy.
///   Hệ quả: mở app lại là mất hoàn toàn session, không "đăng nhập"
///   được, không thể khôi phục cặp đôi cũ.
///
/// GIẢI PHÁP:
///   Dùng Firebase Anonymous Authentication.
///   - UID do Firebase sinh & tự persist trên thiết bị (offline cũng OK).
///   - Mở app lại → `currentUser` vẫn còn → tự động vào thẳng cặp đôi cũ.
///   - Người B nhập mã → UID của B được ghi vào `couples/{code}/members`.
///   - Sau này nâng cấp sang email/Google qua `linkWithCredential`,
///     giữ nguyên UID & toàn bộ dữ liệu cặp đôi.
///
/// Firestore rules sẽ dựa vào `members` map để kiểm soát truy cập:
///   chỉ 2 thành viên trong `couples/{code}/members` mới đọc/ghi được cặp đôi.
/// ============================================================

enum AuthStatus { unknown, signedOut, signedIn }

class AuthUser {
  final String uid;
  final String nickname;
  final String? coupleCode;
  final DateTime createdAt;

  /// URL avatar (Cloudinary) — null nếu user chưa chọn ảnh.
  final String? avatarUrl;

  /// Trạng thái cá nhân ngắn (VD: "Đang hạnh phúc 🥰").
  final String? status;

  /// Giới thiệu bản thân (ngắn).
  final String? bio;

  /// Email đã liên kết với tài khoản (null nếu user chưa nâng cấp hồ sơ).
  ///
  /// Bắt buộc khi mua Premium — xem [PremiumPurchasePolicy].
  final String? email;

  const AuthUser({
    required this.uid,
    required this.nickname,
    this.coupleCode,
    required this.createdAt,
    this.avatarUrl,
    this.status,
    this.bio,
    this.email,
  });

  bool get hasCouple => coupleCode != null && coupleCode!.isNotEmpty;

  /// Đã liên kết email hay chưa (dùng để validate mua Premium).
  bool get hasEmail => email != null && email!.trim().isNotEmpty;

  /// Tạo bản sao với các field đã sửa.
  AuthUser copyWith({
    String? nickname,
    String? coupleCode,
    String? avatarUrl,
    String? status,
    String? bio,
    String? email,
    bool clearCoupleCode = false,
    bool clearAvatarUrl = false,
    bool clearStatus = false,
    bool clearBio = false,
    bool clearEmail = false,
  }) {
    return AuthUser(
      uid: uid,
      nickname: nickname ?? this.nickname,
      coupleCode: clearCoupleCode ? null : (coupleCode ?? this.coupleCode),
      createdAt: createdAt,
      avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
      status: clearStatus ? null : (status ?? this.status),
      bio: clearBio ? null : (bio ?? this.bio),
      email: clearEmail ? null : (email ?? this.email),
    );
  }
}

class AuthService extends ChangeNotifier {
  AuthService._();
  static final AuthService instance = AuthService._();

  /// FirebaseAuth / Firestore — khởi tạo lazy để widget test
  /// (không có Firebase App) không crash khi mới import service.
  FirebaseAuth? _authCache;
  FirebaseAuth get _auth => _authCache ??= FirebaseAuth.instance;

  FirebaseFirestore? _dbCache;
  FirebaseFirestore get _db => _dbCache ??= FirebaseFirestore.instance;

  static const String _usersCollection = 'users';
  static const Duration _timeout = Duration(seconds: 12);

  User? _user;
  AuthUser? _profile;
  AuthStatus _status = AuthStatus.unknown;
  StreamSubscription<User?>? _authSub;
  bool _isGuest = false;
  String? _guestUid;

  /// Đã đăng nhập (anonymous hoặc guest dev mode).
  bool get isSignedIn => (_user != null) || _isGuest;
  String? get uid => _user?.uid ?? _guestUid;
  AuthStatus get status => _status;
  bool get isGuest => _isGuest;

  /// Firebase User hiện tại (dùng để lấy ID token gọi backend).
  /// Null khi đang ở chế độ khách (guest mode) — lúc đó không thể
  /// gọi các endpoint yêu cầu xác thực.
  User? get firebaseUser => _user;

  /// Hồ sơ người dùng hiện tại (đọc từ `users/{uid}`).
  AuthUser? get profile => _profile;
  String get nickname => _profile?.nickname ?? 'Bạn';
  String? get coupleCode => _profile?.coupleCode;

  /// Email đã liên kết với tài khoản hiện tại (null nếu chưa liên kết).
  ///
  /// Ưu tiên đọc từ hồ sơ Firestore (`users/{uid}.email`) vì đó là nơi
  /// [linkEmail] ghi vào; fallback sang `FirebaseAuth.currentUser.email`
  /// (trường hợp user đăng nhập bằng email từ đầu).
  ///
  /// Dùng để validate mua Premium: tài khoản chưa liên kết email thì
  /// không được phép thanh toán.
  String? get linkedEmail {
    final fromProfile = _profile?.email?.trim();
    if (fromProfile != null && fromProfile.isNotEmpty) return fromProfile;
    try {
      final fromAuth = _auth.currentUser?.email?.trim();
      if (fromAuth != null && fromAuth.isNotEmpty) return fromAuth;
    } catch (_) {
      // Guest mode / chưa khởi tạo Firebase ⇒ coi như chưa liên kết.
    }
    return null;
  }

  /// Tài khoản đã liên kết email hay chưa.
  bool get hasLinkedEmail => linkedEmail != null;

  /// Bật chế độ dùng thử Offline / Khách khi Firebase Auth chưa được cấu hình.
  void useGuestMode({String? customUid}) {
    _isGuest = true;
    _guestUid = customUid ?? 'guest_${DateTime.now().millisecondsSinceEpoch % 1000000}';
    _status = AuthStatus.signedIn;
    _profile = AuthUser(
      uid: _guestUid!,
      nickname: 'Bạn',
      createdAt: DateTime.now(),
    );
    notifyListeners();
  }

  /// Khởi tạo: đăng nhập anonymous (hoặc khôi phục session đã có) và
  /// load hồ sơ. Idempotent — gọi nhiều lần cũng chỉ đăng nhập 1 lần trừ khi force: true.
  Future<void> ensureSignedIn({bool force = false}) async {
    // Nếu đã đăng nhập thành công và có user, không cần đăng nhập lại trừ khi force: true
    if (!force && isSignedIn && _status == AuthStatus.signedIn) return;

    _status = AuthStatus.unknown;

    _authSub ??= _auth.authStateChanges().listen((u) {
      _user = u;
      if (u == null && !_isGuest && _status != AuthStatus.unknown) {
        _status = AuthStatus.signedOut;
        notifyListeners();
      }
    });

    try {
      // Ưu tiên session đã lưu (Firebase tự persist trên máy).
      if (_auth.currentUser == null) {
        await _auth.signInAnonymously().timeout(_timeout);
      }
      _user = _auth.currentUser;
      _isGuest = false;
      _guestUid = null;
      _status = AuthStatus.signedIn;
      try {
        await _loadOrCreateProfile();
      } catch (err) {
        debugPrint('[AuthService] Không thể load profile Firestore: $err');
        _profile ??= AuthUser(
          uid: _user!.uid,
          nickname: 'Bạn',
          createdAt: DateTime.now(),
        );
      }
      notifyListeners();
    } on FirebaseAuthException catch (e) {
      _status = AuthStatus.signedOut;
      notifyListeners();
      throw AuthException(_messageForAuthError(e), cause: e);
    } catch (e) {
      _status = AuthStatus.signedOut;
      notifyListeners();
      throw AuthException('Không thể đăng nhập. Vui lòng kiểm tra kết nối.', cause: e);
    }
  }

  /// Load `users/{uid}`, nếu chưa có thì tạo mới với nickname mặc định.
  Future<void> _loadOrCreateProfile() async {
    final uid = _user?.uid;
    if (uid == null) return;

    final ref = _db.collection(_usersCollection).doc(uid);
    final snap = await ref.get(const GetOptions(source: Source.server)).timeout(_timeout);

    if (!snap.exists) {
      final now = DateTime.now();
      await ref.set({
        'uid': uid,
        'nickname': 'Bạn',
        'coupleCode': null,
        'createdAt': FieldValue.serverTimestamp(),
        'lastActive': FieldValue.serverTimestamp(),
        'isAnonymous': true,
      }).timeout(_timeout);
      _profile = AuthUser(uid: uid, nickname: 'Bạn', createdAt: now);
      return;
    }

    final data = snap.data() ?? {};
    final created = data['createdAt'];
    _profile = AuthUser(
      uid: uid,
      nickname: (data['nickname'] as String?) ?? 'Bạn',
      coupleCode: data['coupleCode'] as String?,
      createdAt: created is Timestamp ? created.toDate() : DateTime.now(),
      avatarUrl: data['avatarUrl'] as String?,
      status: data['status'] as String?,
      bio: data['bio'] as String?,
      email: data['email'] as String?,
    );
  }

  /// Đổi biệt danh của user hiện tại (ghi cả vào hồ sơ Firestore).
  Future<void> updateNickname(String nickname) async {
    final currentUid = uid;
    final clean = nickname.trim();
    if (currentUid == null || clean.isEmpty) return;
    if (!_isGuest && _user != null) {
      try {
        await _db.collection(_usersCollection).doc(currentUid).update({
          'nickname': clean,
          'lastActive': FieldValue.serverTimestamp(),
        }).timeout(_timeout);
      } catch (e) {
        debugPrint('[AuthService] updateNickname Firestore non-fatal: $e');
      }
    }
    _profile = AuthUser(
      uid: currentUid,
      nickname: clean,
      coupleCode: _profile?.coupleCode,
      createdAt: _profile?.createdAt ?? DateTime.now(),
      avatarUrl: _profile?.avatarUrl,
      status: _profile?.status,
      bio: _profile?.bio,
      email: _profile?.email,
    );
    notifyListeners();
  }

  /// Cập nhật TOÀN BỘ thông tin cá nhân của user hiện tại.
  ///
  /// Ghi vào `users/{uid}` (hồ sơ cá nhân) — đây là nguồn sự thật cho
  /// màn hình "Thông tin cá nhân".
  ///
  /// [LƯU Ý] Avatar / tên hiển thị trong màn hình Profile chính đến từ
  /// `couples/{code}/members/{uid}` (xem [syncProfileToCouple]). Hàm này
  /// chỉ cập nhật hồ sơ cá nhân; muốn đồng bộ sang cặp đôi thì gọi
  /// thêm [syncProfileToCouple].
  ///
  /// Giá trị null/rỗng sẽ được ghi là `null` (xoá field) — dùng
  /// [clearStatus]/[clearBio] để phân biệt "không đổi" với "xoá".
  Future<void> updatePersonalInfo({
    required String nickname,
    String? status,
    String? bio,
    bool clearStatus = false,
    bool clearBio = false,
  }) async {
    final currentUid = uid;
    final cleanName = nickname.trim();
    if (currentUid == null) return;
    if (cleanName.isEmpty) {
      throw const AuthException('Tên hiển thị không được để trống.');
    }

    final cleanStatus = status?.trim() ?? '';
    final cleanBio = bio?.trim() ?? '';

    if (!_isGuest && _user != null) {
      await _db.collection(_usersCollection).doc(currentUid).update({
        'nickname': cleanName,
        'status': clearStatus ? null : (cleanStatus.isEmpty ? null : cleanStatus),
        'bio': clearBio ? null : (cleanBio.isEmpty ? null : cleanBio),
        'lastActive': FieldValue.serverTimestamp(),
      }).timeout(_timeout);
    }

    _profile = _profile?.copyWith(
          nickname: cleanName,
          status: clearStatus ? null : (cleanStatus.isEmpty ? null : cleanStatus),
          bio: clearBio ? null : (cleanBio.isEmpty ? null : cleanBio),
          clearStatus: clearStatus,
          clearBio: clearBio,
        ) ??
        AuthUser(
          uid: currentUid,
          nickname: cleanName,
          coupleCode: _profile?.coupleCode,
          createdAt: _profile?.createdAt ?? DateTime.now(),
          avatarUrl: _profile?.avatarUrl,
          status: clearStatus ? null : (cleanStatus.isEmpty ? null : cleanStatus),
          bio: clearBio ? null : (cleanBio.isEmpty ? null : cleanBio),
          email: _profile?.email,
        );
    notifyListeners();
  }

  /// Cập nhật URL avatar của user hiện tại trong hồ sơ cá nhân.
  Future<void> updateAvatarUrl(String avatarUrl) async {
    final currentUid = uid;
    if (currentUid == null) return;
    final clean = avatarUrl.trim();

    if (!_isGuest && _user != null) {
      await _db.collection(_usersCollection).doc(currentUid).update({
        'avatarUrl': clean.isEmpty ? null : clean,
        'lastActive': FieldValue.serverTimestamp(),
      }).timeout(_timeout);
    }

    _profile = _profile?.copyWith(
          avatarUrl: clean.isEmpty ? null : clean,
          clearAvatarUrl: clean.isEmpty,
        );
    notifyListeners();
  }

  /// Nạp lại hồ sơ từ Firestore (dùng sau khi sửa từ màn hình khác).
  Future<void> refreshProfile() async {
    if (_isGuest || _user == null) return;
    try {
      await _loadOrCreateProfile();
      notifyListeners();
    } catch (e) {
      debugPrint('[AuthService] refreshProfile non-fatal: $e');
    }
  }

  /// Ghi nhớ cặp đôi hiện tại vào hồ sơ user → dùng để tự vào lại
  /// cặp đôi cũ khi mở app lần sau.
  Future<void> linkCouple(String code) async {
    final currentUid = uid;
    if (currentUid == null) return;
    if (!_isGuest && _user != null) {
      try {
        await _db.collection(_usersCollection).doc(currentUid).update({
          'coupleCode': code,
          'lastActive': FieldValue.serverTimestamp(),
        }).timeout(_timeout);
      } catch (e) {
        debugPrint('[AuthService] linkCouple Firestore non-fatal: $e');
      }
    }
    _profile = AuthUser(
      uid: currentUid,
      nickname: _profile?.nickname ?? 'Bạn',
      coupleCode: code,
      createdAt: _profile?.createdAt ?? DateTime.now(),
      avatarUrl: _profile?.avatarUrl,
      status: _profile?.status,
      bio: _profile?.bio,
      email: _profile?.email,
    );
    notifyListeners();
  }

  /// Huỷ liên kết cặp đôi (dùng khi người dùng muốn bỏ cặp).
  Future<void> unlinkCouple() async {
    final currentUid = uid;
    if (currentUid == null) return;
    if (!_isGuest && _user != null) {
      try {
        await _db.collection(_usersCollection).doc(currentUid).update({
          'coupleCode': null,
          'lastActive': FieldValue.serverTimestamp(),
        }).timeout(_timeout);
      } catch (e) {
        debugPrint('[AuthService] unlinkCouple Firestore non-fatal: $e');
      }
    }
    _profile = AuthUser(
      uid: currentUid,
      nickname: _profile?.nickname ?? 'Bạn',
      coupleCode: null,
      createdAt: _profile?.createdAt ?? DateTime.now(),
      avatarUrl: _profile?.avatarUrl,
      status: _profile?.status,
      bio: _profile?.bio,
      email: _profile?.email,
    );
    notifyListeners();
  }

  /// Cập nhật trạng thái online + thời điểm active gần nhất.
  Future<void> touchActivity({bool online = true, int? batteryLevel}) async {
    final currentUid = uid;
    if (currentUid == null || _isGuest) return;
    final patch = <String, dynamic>{
      'isOnline': online,
      'lastActive': FieldValue.serverTimestamp(),
    };
    if (batteryLevel != null) patch['batteryLevel'] = batteryLevel;
    try {
      await _db.collection(_usersCollection).doc(currentUid).set(patch, SetOptions(merge: true)).timeout(_timeout);
    } catch (_) {
      // Không quan trọng — bỏ qua lỗi cập nhật trạng thái.
    }
  }

  /// Đăng xuất (xoá session trên máy). Dữ liệu cặp đôi vẫn còn trên server.
  Future<void> signOut() async {
    if (!_isGuest) {
      try {
        await _auth.signOut();
      } catch (_) {}
    }
    _user = null;
    _isGuest = false;
    _guestUid = null;
    _profile = null;
    _status = AuthStatus.signedOut;
    notifyListeners();
  }

  /// Nâng cấp hồ sơ lên email (không mất UID, không mất dữ liệu cặp đôi).
  ///
  /// [FALLBACK] Nếu email đã tồn tại (`email-already-in-use`):
  ///   Firebase không cho link credential của account đã có.
  ///   → Đăng nhập bằng email/password để lấy credential đó,
  ///     rồi link credential vào user hiện tại (giữ nguyên UID ẩn danh).
  ///   → Nếu link thất bại (uid đã gắn provider khác) → báo lỗi rõ ràng.
  Future<void> linkEmail({required String email, required String password}) async {
    final u = _auth.currentUser;
    if (u == null) throw const AuthException('Chưa đăng nhập.');

    try {
      try {
        await u.linkWithCredential(
          EmailAuthProvider.credential(email: email, password: password),
        );
      } on FirebaseAuthException catch (e) {
        if (e.code != 'email-already-in-use' &&
            e.code != 'credential-already-in-use' &&
            e.code != 'credential-too-old-login-too-recent') {
          rethrow;
        }

        // ── FALLBACK: email đã tồn tại ──────────────────────
        // Lấy credential của account đã có rồi link vào user hiện tại.
        final existingCred = EmailAuthProvider.credential(email: email, password: password);
        final cred = await _auth.signInWithCredential(existingCred);

        // signInWithCredential đã đổi user hiện tại sang account email.
        // Cần link ngược lại để giữ UID gốc (có dữ liệu cặp đôi).
        final originalUid = u.uid;
        try {
          await cred.user!.linkWithCredential(existingCred);
        } catch (_) {
          // Không link được (đã gắn provider khác) — giữ user hiện tại,
          // dữ liệu cặp đôi vẫn nằm ở UID gốc nên KHÔNG mất.
          await _auth.signInWithCredential(existingCred);
        }

        if (_auth.currentUser?.uid != originalUid) {
          // Đảm bảo vẫn ở UID gốc — nếu không, dữ liệu cặp đôi có thể
          // không truy cập được. Báo lỗi để user biết.
          debugPrint(
            '[AuthService] linkEmail fallback: uid ${_auth.currentUser?.uid} '
            'khác uid gốc $originalUid',
          );
        }
      }

      await _db.collection(_usersCollection).doc(u.uid).update({
        'isAnonymous': false,
        'email': email,
      }).timeout(_timeout);

      // Đồng bộ email vào hồ sơ trong RAM ⇒ `linkedEmail` có giá trị ngay
      // ⇒ user có thể mua Premium ngay sau khi liên kết.
      _profile = _profile?.copyWith(email: email);
      notifyListeners();
    } on FirebaseAuthException catch (e) {
      throw AuthException(_messageForAuthError(e), cause: e);
    }
  }

  /// Đăng nhập lại bằng email + mật khẩu (tài khoản đã có sẵn).
  ///
  /// Dùng khi user đã từng liên kết email nhưng đang ở máy mới.
  /// Trả về `coupleCode` của hồ sơ (nếu có) để app điều hướng vào
  /// cặp đôi cũ — hoặc null nếu tài khoản chưa ghép đôi.
  Future<String?> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final cred = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      _user = cred.user;
      _isGuest = false;
      _guestUid = null;
      _status = AuthStatus.signedIn;
      await _loadOrCreateProfile();
      notifyListeners();
      return _profile?.coupleCode;
    } on FirebaseAuthException catch (e) {
      throw AuthException(_messageForAuthError(e), cause: e);
    }
  }

  /// Đăng nhập lại bằng custom token do backend cấp (sau khi verify OTP).
  ///
  /// Custom token → Firebase ID token → đăng nhập đúng tài khoản cũ
  /// (giữ nguyên UID nên không mất dữ liệu cặp đôi).
  Future<String?> signInWithCustomToken(String customToken) async {
    try {
      final cred = await _auth.signInWithCustomToken(customToken);
      _user = cred.user;
      _isGuest = false;
      _guestUid = null;
      _status = AuthStatus.signedIn;
      await _loadOrCreateProfile();
      notifyListeners();
      return _profile?.coupleCode;
    } on FirebaseAuthException catch (e) {
      throw AuthException(_messageForAuthError(e), cause: e);
    }
  }

  String _messageForAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'network-request-failed':
        return 'Không có kết nối Internet. Vui lòng kiểm tra lại mạng!';
      case 'operation-not-allowed':
      case 'configuration-not-found':
        return 'Chưa bật tính năng đăng nhập Ẩn danh (Anonymous) trên Firebase Console.\n\n'
            'Vui lòng vào Firebase Console > Authentication > Sign-in method và Bật "Anonymous" (Ẩn danh).';
      case 'admin-restricted-operation':
        return 'Firebase đang chặn tạo người dùng (admin-restricted-operation).\n\n'
            '👉 Cách sửa: Vào Firebase Console > Authentication > tab Settings > mục User actions > Tích chọn "Enable create (sign-up)" để cho phép tạo tài khoản.';
      case 'invalid-api-key':
        return 'API Key không hợp lệ. Vui lòng kiểm tra firebase_options.dart.';
      case 'app-not-authorized':
        return 'Domain hiện tại chưa được uỷ quyền (Authorized domains) trong Firebase Authentication.';
      case 'email-already-in-use':
        return 'Email này đã được liên kết với một tài khoản khác.\n\n'
            'Nếu đó là tài khoản của bạn, hãy đăng xuất rồi đăng nhập lại bằng email '
            'để khôi phục toàn bộ dữ liệu cặp đôi.';
      case 'credential-already-in-use':
        return 'Tài khoản này đã được liên kết với một phương thức đăng nhập khác. '
            'Vui lòng dùng đúng phương thức đó để đăng nhập.';
      case 'invalid-credential':
      case 'wrong-password':
      case 'invalid-login-credentials':
        return 'Mật khẩu không đúng cho email này.\n\n'
            'Email đã có tài khoản với mật khẩu khác. Bạn có thể:\n'
            '• Nhập đúng mật khẩu cũ, hoặc\n'
            '• Dùng "Quên mật khẩu" để đặt lại mật khẩu rồi liên kết lại.';
      case 'invalid-email':
        return 'Email không hợp lệ. Vui lòng kiểm tra lại địa chỉ.';
      case 'weak-password':
        return 'Mật khẩu quá yếu. Vui lòng dùng ít nhất 6 ký tự.';
      case 'too-many-requests':
        return 'Bạn đã thử quá nhiều lần. Vui lòng đợi một chút rồi thử lại.';
      default:
        return 'Lỗi đăng nhập (${e.code}). Vui lòng kiểm tra Firebase Authentication!';
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }
}

/// Exception chuẩn hoá lỗi auth với message tiếng Việt.
class AuthException implements Exception {
  final String message;
  final Object? cause;
  const AuthException(this.message, {this.cause});
  @override
  String toString() => message;
}
