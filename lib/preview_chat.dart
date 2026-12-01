// Preview-only entry point: mo ChatTab voi du lieu gia lap de kiem
// tra giao dien khong can Firebase.
//
// KHONG dung trong production — chi de verify UI trong trinh duyet.
//
// Chay:  flutter run -d chrome -t lib/preview_chat.dart

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'constants/mate_theme.dart';
import 'models/couple_model.dart';
import 'screens/tabs/chat_tab.dart';
import 'services/chat_service.dart';

/// Danh sach tin nhan gia lap.
List<ChatMessage> _demoMessages() {
  final now = DateTime.now();
  return [
    ChatMessage(
      id: 'm1',
      text: 'Chào buổi sáng anh yêu! ☀️',
      senderId: 'partner',
      senderName: 'Bạn',
      createdAt: now.subtract(const Duration(minutes: 12)),
    ),
    ChatMessage(
      id: 'm2',
      text: 'Dạo với em đi anh 🥰',
      senderId: 'me',
      senderName: 'Tôi',
      createdAt: now.subtract(const Duration(minutes: 10)),
    ),
    ChatMessage(
      id: 'm3',
      text: '',
      senderId: 'partner',
      senderName: 'Bạn',
      type: MessageType.sticker,
      sticker: '\u{1F495}',
      createdAt: now.subtract(const Duration(minutes: 8)),
    ),
    ChatMessage(
      id: 'm4',
      text: '',
      senderId: 'me',
      senderName: 'Tôi',
      type: MessageType.audio,
      audioUrl: 'https://res.cloudinary.com/lqn9cl9w/raw/upload/demo.wav',
      audioDurationMs: 7200,
      createdAt: now.subtract(const Duration(minutes: 5)),
    ),
    ChatMessage(
      id: 'm5',
      text: 'Em gửi anh ảnh nè',
      senderId: 'partner',
      senderName: 'Bạn',
      type: MessageType.image,
      imageUrl:
          'https://res.cloudinary.com/lqn9cl9w/image/upload/w_400,q_70/sample.jpg',
      createdAt: now.subtract(const Duration(minutes: 2)),
    ),
  ];
}

void main() {
  runApp(const _ChatPreviewApp());
}

class _ChatPreviewApp extends StatelessWidget {
  const _ChatPreviewApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: MateColors.cream,
        colorScheme: ColorScheme.fromSeed(seedColor: MateColors.pink),
        textTheme: GoogleFonts.beVietnamProTextTheme(),
      ),
      home: Scaffold(
        body: ChatTab(
          coupleId: 'preview_couple',
          currentUserId: 'me',
          coupleData: CoupleData(
            code: 'preview_couple',
            startDate: DateTime.now().subtract(const Duration(days: 100)),
            user1: const UserInfo(name: 'Minh Anh', uid: 'me', isOnline: true),
            user2: const UserInfo(name: 'Thu Hà', uid: 'partner'),
            pet: const PetState(),
            currentUid: 'me',
          ),
          messagesStream: Stream.value(_demoMessages()),
        ),
      ),
    );
  }
}
