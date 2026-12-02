import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'firebase_options.dart';
import 'screens/app_root_screen.dart';
import 'constants/mate_theme.dart';
import 'widgets/mobile_frame.dart';

/// ============================================================
/// MATE - Không Gian Đôi
/// Entry point: khởi tạo Firebase + theme + điều hướng.
///
/// ĐĂNG NHẬP:
///   App dùng Firebase Anonymous Authentication nên user KHÔNG cần
///   đăng ký / đăng nhập thủ công để dùng được. UID được sinh tự động
///   và persist trên thiết bị → mở app lại vẫn giữ đúng cặp đôi cũ.
///
///   Nếu user muốn "lưu đăng nhập" lâu dài hơn (đổi máy, xoá app),
///   họ có thể nâng cấp hồ sơ sang Email/Google trong Tab Hồ sơ →
///   "Tài khoản" (không mất UID, không mất dữ liệu cặp đôi).
///
/// ĐIỀU HƯỚNG:
///   Toàn bộ logic cổng điều hướng nằm trong [AppRootScreen].
///   Route gốc LUÔN tồn tại nên khi đăng xuất app tự quay về
///   trang ghép đôi (Onboarding) — không bị kẹt màn hình loading.
/// ============================================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const MateApp());
}

class MateApp extends StatelessWidget {
  const MateApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MATE - Không Gian Đôi',
      theme: ThemeData(
        textTheme: GoogleFonts.beVietnamProTextTheme(),
        scaffoldBackgroundColor: const Color(0xFFFFEBF1),
        primaryColor: MateColors.pink,
        colorScheme: ColorScheme.fromSeed(
          seedColor: MateColors.pink,
          primary: MateColors.pink,
          secondary: MateColors.rose,
        ),
      ),
      // MobileFrame bọc mọi page trong root Navigator, đảm bảo cả các
      // màn hình push (như Games) đều nằm trong khung mobile 430px
      // khi chạy trên web/desktop, thay vì tràn full-width.
      builder: (context, child) {
        return MobileFrame(
          background: const Color(0xFFFCE4EC),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const AppRootScreen(),
    );
  }
}
