import 'package:flutter/material.dart';

import '../constants/mate_theme.dart';
import '../models/root_route_policy.dart';
import '../services/auth_service.dart';
import 'main_wrapper_screen.dart';
import 'onboarding_screen.dart';

/// ============================================================
/// AppRootScreen - Cổng điều hướng gốc của ứng dụng.
///
/// Đây là route `home` của MaterialApp nên nó LUÔN tồn tại suốt vòng
/// đời app. Nhờ vậy khi user đăng xuất ta chỉ cần cập nhật trạng thái
/// auth, màn hình sẽ tự quay về trang ghép đôi — không bị kẹt ở màn
/// hình loading và không cần push/pop thủ công.
///
/// Luồng:
///   1. Boot: đăng nhập anonymous + đọc hồ sơ.
///   2. Có `coupleCode`  -> MainWrapperScreen (vào thẳng cặp đôi).
///   3. Không có         -> OnboardingScreen (trang ghép đôi).
///   4. Đăng xuất        -> quay lại OnboardingScreen (trang ghép đôi).
///
/// [LƯU Ý] KHÔNG dùng `pushReplacement` để vào MainWrapperScreen.
/// Nếu push thì route gốc bị thay thế → mất cơ chế quan sát trạng
/// thái đăng nhập → đăng xuất không thể quay lại trang ghép đôi.
/// ============================================================
class AppRootScreen extends StatefulWidget {
  const AppRootScreen({super.key});

  @override
  State<AppRootScreen> createState() => _AppRootScreenState();
}

class _AppRootScreenState extends State<AppRootScreen> {
  /// Đang khởi tạo session (đăng nhập + đọc hồ sơ).
  bool _booting = true;
  String? _bootError;

  /// Mã cặp đôi hiện tại — null nghĩa là đang ở màn ghép đôi.
  String? _coupleCode;

  /// UID user hiện tại (dùng cho MainWrapperScreen).
  String? _uid;

  @override
  void initState() {
    super.initState();
    // Lắng nghe trạng thái đăng nhập để phản ứng khi user đăng xuất.
    AuthService.instance.addListener(_onAuthChanged);
    _bootstrap();
  }

  @override
  void dispose() {
    AuthService.instance.removeListener(_onAuthChanged);
    super.dispose();
  }

  /// Phản ứng với thay đổi trạng thái đăng nhập.
  ///
  /// Mục tiêu chính: khi user ĐĂNG XUẤT thì app phải quay lại trang
  /// ghép đôi (Onboarding) thay vì kẹt ở màn hình loading.
  ///
  /// [THẬN TRỌNG] KHÔNG tự động vào MainWrapperScreen khi hồ sơ có
  /// `coupleCode`, vì trong luồng ghép đôi `PairService.createRoom` gọi
  /// `AuthService.linkCouple()` NGAY khi tạo phòng (trước khi đối tác
  /// ghép nối). Nếu tự vào main ở đây thì user sẽ bị nhảy vào app chính
  /// khi mới vừa tạo mã, chưa có cặp đôi.
  ///
  /// Các luồng khác (ghép đôi xong, khôi phục tài khoản) đã tự gọi
  /// [_onCompleted] nên không cần xử lý ở đây.
  void _onAuthChanged() {
    if (!mounted || _booting) return;
    final auth = AuthService.instance;
    final nextUid = auth.uid;
    final profileCode = auth.coupleCode;
    final nextCode = (profileCode != null && profileCode.isNotEmpty) ? profileCode : null;

    // Đăng xuất (hoặc Firebase tự revoke session) → về trang ghép đôi.
    if (!auth.isSignedIn) {
      if (_coupleCode == null && _uid == null) return;
      setState(() {
        _coupleCode = null;
        _uid = null;
      });
      return;
    }

    // Đang ở màn hình chính nhưng hồ sơ KHÔNG còn mã cặp đôi
    // (vừa bấm "Huỷ kết nối" ở màn Quản lý kết nối) → quay về trang ghép đôi.
    if (_coupleCode != null && nextCode == null) {
      setState(() {
        _coupleCode = null;
        _uid = nextUid;
      });
      return;
    }

    // Còn lại: chỉ đồng bộ uid, KHÔNG tự điều hướng.
    if (nextUid != _uid) {
      setState(() => _uid = nextUid);
    }
  }

  /// Đăng nhập anonymous + tự khôi phục cặp đôi cũ nếu có.
  Future<void> _bootstrap({bool force = false}) async {
    try {
      await AuthService.instance.ensureSignedIn(force: force);
      if (!mounted) return;
      final code = AuthService.instance.coupleCode;
      final uid = AuthService.instance.uid;
      setState(() {
        _booting = false;
        _bootError = null;
        _coupleCode = (code != null && code.isNotEmpty) ? code : null;
        _uid = uid;
      });
    } on AuthException catch (e) {
      if (mounted) setState(() => _bootError = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _bootError =
            'Không thể kết nối. Vui lòng kiểm tra kết nối mạng nhé 💕');
      }
    } finally {
      if (mounted) setState(() => _booting = false);
    }
  }

  void _onCompleted(OnboardingData data) {
    setState(() {
      _coupleCode = data.code;
      _uid = AuthService.instance.uid;
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthService.instance;
    final decision = resolveRootRoute(
      booting: _booting,
      hasError: _bootError != null,
      isSignedIn: auth.isSignedIn,
      coupleCode: _coupleCode,
      userId: _uid,
    );

    Widget child;
    String key;

    switch (decision.route) {
      case RootRoute.booting:
        child = const _BootScreen();
        key = 'boot';
        break;
      case RootRoute.error:
        child = _BootErrorScreen(
          message: _bootError!,
          onRetry: () {
            setState(() {
              _bootError = null;
              _booting = true;
            });
            _bootstrap(force: true);
          },
          onUseGuest: () {
            AuthService.instance.useGuestMode();
            setState(() {
              _bootError = null;
              _booting = false;
            });
          },
        );
        key = 'error';
        break;
      case RootRoute.main:
        child = MainWrapperScreen(
          coupleId: decision.coupleCode!,
          currentUserId: decision.userId!,
        );
        key = 'main_${decision.coupleCode}';
        break;
      case RootRoute.pairing:
        child = OnboardingScreen(onCompleted: _onCompleted);
        key = 'onboarding';
        break;
    }

    // AnimatedSwitcher: fade màn cũ → màn mới.
    //
    // [QUAN TRỌNG] Không dùng `pushReplacement` ở đây. Nếu push thì route
    // gốc bị thay thế → mất cơ chế quan sát trạng thái đăng nhập →
    // đăng xuất không thể quay lại trang ghép đôi.
    //
    // `KeyedSubtree` + `ValueKey` đảm bảo khi đăng xuất, MainWrapperScreen
    // cũ bị dispose ngay (không giữ màn hình loading cũ lại).
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: child,
      ),
      child: KeyedSubtree(key: ValueKey(key), child: child),
    );
  }
}

/// Màn hình chờ trong lúc đăng nhập.
class _BootScreen extends StatelessWidget {
  const _BootScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: MateColors.bgGradient),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.favorite_rounded, color: MateColors.pink, size: 56),
              const SizedBox(height: 16),
              const Text(
                'MATE',
                style: TextStyle(
                  color: MateColors.plum,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 4,
                ),
              ),
              const SizedBox(height: 20),
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: MateColors.pink,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Đang chuẩn bị không gian của hai bạn...',
                style: TextStyle(
                  color: MateColors.rose.withAlpha(230),
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Màn hình lỗi khi không đăng nhập được.
class _BootErrorScreen extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onUseGuest;
  const _BootErrorScreen({
    required this.message,
    required this.onRetry,
    this.onUseGuest,
  });

  @override
  Widget build(BuildContext context) {
    final isConfigError = message.contains('Anonymous') ||
        message.contains('configuration-not-found') ||
        message.contains('admin-restricted-operation');
    final isAdminRestricted = message.contains('admin-restricted-operation');

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: MateColors.bgGradient),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.cloud_off_rounded, color: MateColors.pink, size: 52),
                const SizedBox(height: 14),
                const Text(
                  'Chưa kết nối được',
                  style: TextStyle(
                    color: MateColors.plum,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(230),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: MateColors.border),
                  ),
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: MateColors.plum,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ),
                if (isConfigError) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF0F5),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: MateColors.pink.withAlpha(89)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.tips_and_updates_rounded,
                                color: MateColors.pink, size: 18),
                            SizedBox(width: 8),
                            Text(
                              'Cách khắc phục (1 phút trên Firebase):',
                              style: TextStyle(
                                color: MateColors.plum,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isAdminRestricted
                              ? '1. Mở Firebase Console → Project "mateapp-8d44d"\n'
                                '2. Vào Build > Authentication > tab Settings (Cài đặt)\n'
                                '3. Tìm mục "User actions" (Thao tác của người dùng)\n'
                                '4. Tích BẬT ô "Enable create (sign-up)" rồi bấm Save.\n'
                                '5. Bấm nút "Thử lại kết nối" bên dưới.'
                              : '1. Mở Firebase Console → Project "mateapp-8d44d"\n'
                                '2. Vào Build > Authentication > tab Sign-in method\n'
                                '3. Bấm vào "Anonymous" (Ẩn danh) và gạch Enable\n'
                                '4. Nhấn Save, sau đó bấm nút "Thử lại kết nối" bên dưới.',
                          style: const TextStyle(
                            color: MateColors.rose,
                            fontSize: 12,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: MateColors.pink,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(MateRadius.pill),
                      ),
                      elevation: 2,
                    ),
                    label: const Text(
                      'Thử lại kết nối',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                  ),
                ),
                if (onUseGuest != null) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: onUseGuest,
                      icon: const Icon(Icons.play_circle_outline_rounded,
                          color: MateColors.pink, size: 18),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: MateColors.pink,
                        side: const BorderSide(color: MateColors.pink, width: 1.2),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(MateRadius.pill),
                        ),
                      ),
                      label: const Text(
                        'Dùng thử chế độ Khách (Offline)',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
