// Widget test cho ChatTab — kiem tra cac nut da duoc trien khai
// (thay cho placeholder "sap ra mat").
//
// KHONG can Firestore: truyen [ChatTab.messagesStream] de inject data.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/screens/tabs/chat_tab.dart';
import 'package:mate_couple_app/services/chat_service.dart';

/// Pump ChatTab voi stream tin nhang gia lap.
Future<void> _pumpChat(
  WidgetTester tester, {
  List<ChatMessage> messages = const [],
}) async {
  final controller = StreamController<List<ChatMessage>>();
  addTearDown(controller.close);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ChatTab(
          coupleId: 'test_couple',
          currentUserId: 'me',
          messagesStream: controller.stream,
        ),
      ),
    ),
  );

  controller.add(messages);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  group('ChatTab — nut khong con placeholder', () {
    testWidgets('nut Them mo bottom sheet "Gui kem"', (tester) async {
      await _pumpChat(tester);

      // Nut "+" la icon add_rounded.
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Gửi kèm'), findsOneWidget);
      expect(find.text('Ảnh từ thư viện'), findsOneWidget);
      expect(find.text('Chụp ảnh'), findsOneWidget);
      expect(find.text('Sticker'), findsWidgets);
      expect(find.text('Tin nhắn thoại'), findsOneWidget);

      // KHONG con thong bao "sap ra mat".
      expect(find.textContaining('sắp ra mắt'), findsNothing);
    });

    testWidgets('nut Sticker mo bang chon sticker', (tester) async {
      await _pumpChat(tester);

      await tester.tap(find.byIcon(Icons.auto_awesome_motion_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Sticker'), findsWidgets);
      expect(find.textContaining('sắp ra mắt'), findsNothing);
    });

    testWidgets('nut Emoji mo bang chon emoji', (tester) async {
      await _pumpChat(tester);

      await tester.tap(find.byIcon(Icons.emoji_emotions_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Emoji'), findsOneWidget);
      expect(find.textContaining('sắp ra mắt'), findsNothing);
    });

    testWidgets('nut Menu (3 cham) mo sheet "Tuy chon"', (tester) async {
      await _pumpChat(tester);

      await tester.tap(find.byIcon(Icons.more_horiz_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Tùy chọn'), findsOneWidget);
      expect(find.text('Gửi lời yêu thương'), findsOneWidget);
      expect(find.text('Xóa tất cả tin nhắn'), findsOneWidget);
      expect(find.textContaining('sắp ra mắt'), findsNothing);
    });

    testWidgets('khong co chu "sap ra mat" trong man hinh chat',
        (tester) async {
      await _pumpChat(tester);
      expect(find.textContaining('sắp ra mắt'), findsNothing);
      expect(find.textContaining('sắp được ra mắt'), findsNothing);
    });
  });

  group('ChatTab — hien thi tin nhan', () {
    testWidgets('tin nhan thoai hien thi player', (tester) async {
      final now = DateTime.now();
      await _pumpChat(
        tester,
        messages: [
          ChatMessage(
            id: 'a1',
            text: '',
            senderId: 'partner',
            senderName: 'Bạn',
            type: MessageType.audio,
            audioUrl: 'https://cdn.test/voice.wav',
            audioDurationMs: 8000,
            createdAt: now,
          ),
        ],
      );

      // Player co nut phat hoac spinner.
      final hasPlay =
          find.byIcon(Icons.play_arrow_rounded).evaluate().isNotEmpty;
      final hasSpinner =
          find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
      expect(hasPlay || hasSpinner, isTrue);
    });

    testWidgets('tin nhan sticker hien thi emoji lon', (tester) async {
      final now = DateTime.now();
      await _pumpChat(
        tester,
        messages: [
          ChatMessage(
            id: 's1',
            text: '\u{1F495}',
            senderId: 'partner',
            senderName: 'Bạn',
            type: MessageType.sticker,
            sticker: '\u{1F495}',
            createdAt: now,
          ),
        ],
      );

      expect(find.text('\u{1F495}'), findsOneWidget);
    });
  });
}
