import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_service.dart';

/// ============================================================
/// OtpService — Gửi & xác thực mã OTP qua email khi liên kết tài khoản
///
/// Backend (sepay-webhook-server):
///   POST /api/auth/send-otp    { email }              → gửi mail 6 số
///   POST /api/auth/verify-otp  { email, code }        → xác thực
///
/// Cả 2 endpoint đều yêu cầu Firebase ID token của user hiện tại
/// (`Authorization: Bearer <token>`) → server biết chính xác uid,
/// không ai có thể dùng uid của người khác.
///
/// BASE URL:
///   - Production (mặc định): https://sepay-webhook-server-pi.vercel.app
///     Backend production trên Vercel (project: mate-sepay-webhook).
///     Dùng chung cho mọi người dùng/anh em trong team → không cần chạy
///     server local, không cần VPN, không cần cùng mạng LAN.
///
///   - Ghi đè khi cần (dev local / staging):
///       flutter run --dart-define=MATE_API_BASE=http://localhost:3000
///       flutter run --dart-define=MATE_API_BASE=http://10.0.2.2:3000  # Android emulator
///     → giá trị truyền vào LUÔN thắng giá trị default ở trên.
/// ============================================================

class OtpException implements Exception {
  final String message;
  const OtpException(this.message);
  @override
  String toString() => message;
}

class OtpService {
  OtpService._();
  static final OtpService instance = OtpService._();

  /// Base URL của backend MATE.
  ///
  /// Mặc định trỏ tới **production backend trên Vercel**:
  ///   https://sepay-webhook-server-pi.vercel.app
  ///
  /// Có thể ghi đè bằng `--dart-define` khi build/run:
  ///   flutter run --dart-define=MATE_API_BASE=http://localhost:3000
  static const String _baseUrl = String.fromEnvironment(
    'MATE_API_BASE',
    defaultValue: 'https://sepay-webhook-server-pi.vercel.app',
  );

  static const Duration _timeout = Duration(seconds: 20);

  /// Lấy Firebase ID token hiện tại (làm mới nếu token đã cũ).
  Future<String> _idToken() async {
    final user = AuthService.instance.firebaseUser;
    if (user == null) {
      throw const OtpException('Chưa đăng nhập. Vui lòng tải lại app.');
    }
    try {
      final token = await user.getIdToken();
      if (token == null || token.isEmpty) {
        throw const OtpException(
          'Không lấy được phiên đăng nhập. Vui lòng tải lại app.',
        );
      }
      return token;
    } catch (e) {
      if (e is OtpException) rethrow;
      throw const OtpException(
        'Không lấy được phiên đăng nhập. Vui lòng tải lại app.',
      );
    }
  }

  /// POST helper — trả về Map body đã parse.
  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final token = await _idToken();

    late http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$_baseUrl$path'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(body),
          )
          .timeout(_timeout);
    } catch (_) {
      throw const OtpException(
        'Không kết nối được máy chủ. Vui lòng kiểm tra Internet và thử lại.',
      );
    }

    Map<String, dynamic> parsed;
    try {
      parsed = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw OtpException(
        'Máy chủ trả về dữ liệu không hợp lệ (${res.statusCode}).',
      );
    }

    if (res.statusCode != 200 || parsed['success'] != true) {
      throw OtpException(
        (parsed['error'] as String?) ??
            'Gửi OTP thất bại (${res.statusCode}). Vui lòng thử lại.',
      );
    }
    return parsed;
  }

  /// Gửi mã OTP 6 số về [email].
  /// Trả về số phút mã còn hiệu lực.
  Future<int> sendOtp(String email) async {
    final res = await _post('/api/auth/send-otp', {'email': email});
    return (res['expiresInMinutes'] as int?) ?? 10;
  }

  /// Xác thực mã OTP. Trả về true nếu mã đúng.
  Future<bool> verifyOtp(String email, String code) async {
    final res = await _post('/api/auth/verify-otp', {
      'email': email,
      'code': code,
    });
    return res['verified'] == true;
  }

  // ── Đăng nhập lại bằng email (không cần mật khẩu) ──────────
  //
  // Khác với luồng liên kết: các endpoint này KHÔNG cần Firebase
  // ID token (user chưa đăng nhập) → dùng `_postPublic`.

  /// Gửi mã OTP đăng nhập tới [email].
  Future<int> sendSigninOtp(String email) async {
    final res = await _postPublic('/api/auth/send-signin-otp', {'email': email});
    return (res['expiresInMinutes'] as int?) ?? 10;
  }

  /// Xác thực mã OTP đăng nhập → trả về Firebase custom token.
  Future<String> verifySigninOtp(String email, String code) async {
    final res = await _postPublic('/api/auth/verify-signin-otp', {
      'email': email,
      'code': code,
    });
    final token = res['customToken'] as String?;
    if (token == null || token.isEmpty) {
      throw const OtpException('Máy chủ không trả về token đăng nhập.');
    }
    return token;
  }

  /// POST không cần Authorization header.
  Future<Map<String, dynamic>> _postPublic(
    String path,
    Map<String, dynamic> body,
  ) async {
    late http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$_baseUrl$path'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(_timeout);
    } catch (_) {
      throw const OtpException(
        'Không kết nối được máy chủ. Vui lòng kiểm tra Internet và thử lại.',
      );
    }

    Map<String, dynamic> parsed;
    try {
      parsed = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw OtpException(
        'Máy chủ trả về dữ liệu không hợp lệ (${res.statusCode}).',
      );
    }

    if (res.statusCode != 200 || parsed['success'] != true) {
      throw OtpException(
        (parsed['error'] as String?) ??
            'Thao tác thất bại (${res.statusCode}). Vui lòng thử lại.',
      );
    }
    return parsed;
  }
}
