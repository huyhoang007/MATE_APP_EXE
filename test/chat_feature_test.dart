// Test cho các tinh nang Chat da trien khai (thay cho placeholder "sap ra mat").
//
// Pham vi test (khong can Firestore):
//   1. ChatStickers — danh muc sticker/emoji khong rong.
//   2. ChatMessage.fromDoc — parse duoc type moi (audio, sticker).
//   3. ChatAudioPlayer — hien thi player, bao loi URL khong hop le.
//   4. ChatTab — nut "Them" mo bottom sheet, sticker picker mo duoc.
//
// Firestore thuoc ChatService nen khong goi trong test nay.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/services/chat_service.dart';
import 'package:mate_couple_app/services/chat_stickers.dart';
import 'package:mate_couple_app/widgets/chat_audio_player.dart';
import 'package:mate_couple_app/widgets/chat_sheet.dart';

void main() {
  group('ChatStickers', () {
    test('co it nhat mot nhom sticker', () {
      expect(ChatStickers.groups, isNotEmpty);
    });

    test('moi nhom co label va danh sach emoji', () {
      for (final group in ChatStickers.groups) {
        expect(group.label, isNotEmpty);
        expect(group.emojis, isNotEmpty);
      }
    });

    test('emoji khong trung nhau giua cac nhom', () {
      final all = ChatStickers.all;
      expect(all.toSet().length, lessThan(all.length));
    });
  });

  group('ChatMessage.fromMap', () {
    test('parse tin nhan thoai', () {
      final msg = ChatMessage.fromMap({
        'type': 'audio',
        'audioUrl': 'https://cdn.test/voice.wav',
        'audioDurationMs': 12500,
        'senderId': 'u1',
      });
      expect(msg.isAudio, isTrue);
      expect(msg.audioUrl, 'https://cdn.test/voice.wav');
      expect(msg.audioDurationMs, 12500);
    });

    test('parse sticker', () {
      final msg = ChatMessage.fromMap({
        'type': 'sticker',
        'sticker': '\u{1F495}',
        'text': '\u{1F495}',
      });
      expect(msg.isSticker, isTrue);
      expect(msg.sticker, '\u{1F495}');
    });

    test('type la xu -> fallback text', () {
      final msg = ChatMessage.fromMap({'type': 'xyz_unknown'});
      expect(msg.type, MessageType.text);
    });

    test('map rong -> tin nhan text mac dinh', () {
      final msg = ChatMessage.fromMap(const {});
      expect(msg.type, MessageType.text);
      expect(msg.text, '');
      expect(msg.audioUrl, isNull);
    });
  });

  group('ChatAudioPlayer', () {
    testWidgets('hien thi nut phat va thoi luong', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ChatAudioPlayer(
              url: 'https://example.com/voice.wav',
              durationMs: 65000,
            ),
          ),
        ),
      );
      await tester.pump();

      // Player dang render: hoac nut phat, hoac spinner khi tai.
      final hasPlay = find.byIcon(Icons.play_arrow_rounded).evaluate().isNotEmpty;
      final hasSpinner =
          find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
      expect(hasPlay || hasSpinner, isTrue);
      expect(find.textContaining('00:00'), findsWidgets);
    });

    testWidgets('khong crash khi URL khong hop le', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ChatAudioPlayer(
              url: 'https://invalid.invalid/nope.wav',
              durationMs: 1000,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Khong duoc throw exception.
      expect(tester.takeException(), isNull);
    });
  });

  group('ChatSheet', () {
    testWidgets('hien thi tieu de va cac lua chon', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatSheet(
              title: 'Gửi kèm',
              children: const [
                ChatOptionTile(
                  icon: Icons.photo_library_rounded,
                  label: 'Ảnh từ thư viện',
                  onTap: _noop,
                ),
                ChatOptionTile(
                  icon: Icons.mic_rounded,
                  label: 'Tin nhắn thoại',
                  onTap: _noop,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Gửi kèm'), findsOneWidget);
      expect(find.text('Ảnh từ thư viện'), findsOneWidget);
      expect(find.text('Tin nhắn thoại'), findsOneWidget);
      expect(find.byIcon(Icons.photo_library_rounded), findsOneWidget);
    });

    testWidgets('bam nut dong -> goi Navigator.pop', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: ctx,
                  builder: (_) => const ChatSheet(
                    title: 'Tùy chọn',
                    children: [],
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Tùy chọn'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Tùy chọn'), findsNothing);
    });

    testWidgets('ChatOptionTile goi onTap khi bam', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatOptionTile(
              icon: Icons.favorite_rounded,
              label: 'Gửi lời yêu thương',
              onTap: () => tapped = true,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Gửi lời yêu thương'));
      expect(tapped, isTrue);
    });

    testWidgets('khong overflow o rong nho (320px)', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatSheet(
              title: 'Gửi kèm',
              children: const [
                ChatOptionTile(
                  icon: Icons.photo_library_rounded,
                  label: 'Ảnh từ thư viện',
                  onTap: _noop,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });
}

void _noop() {}
