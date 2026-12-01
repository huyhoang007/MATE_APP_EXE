// Test cho cơ chế hành động tạm thời của Pet.
//
// Mục tiêu:
//   1. Nhân vật mặc định ở `pet_idle.webp` — KHÔNG tự chạy animation
//      theo chỉ số hunger/happiness.
//   2. Bấm nút hành động → đổi sang animation tương ứng.
//   3. Sau ~3 giây → tự trở về `pet_idle.webp`.
//   4. Timer được hủy an toàn khi widget bị dispose.
//
// KHÔNG cần Firestore — chỉ test phần state của PetCharacter.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mate_couple_app/models/pet_visual.dart';
import 'package:mate_couple_app/widgets/pet_character.dart';

/// Tìm asset đang được hiển thị bởi [PetCharacter].
String? _currentAsset(WidgetTester tester) {
  final image = tester.widget<Image>(find.byType(Image));
  return image.image as AssetImage == null ? null : null;
}

/// Trích xuất tên file asset từ widget Image.
String? _assetName(WidgetTester tester) {
  final image = tester.widgetList<Image>(find.byType(Image)).firstOrNull;
  if (image == null) return null;
  final asset = image.image;
  if (asset is AssetImage) {
    return asset.assetName;
  }
  return null;
}

void main() {
  group('PetCharacter — hành động tạm thời', () {
    testWidgets('mặc định dùng pet_idle.webp', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PetCharacter(baseState: PetVisualState.idle, size: 160),
          ),
        ),
      );
      await tester.pump();

      expect(_assetName(tester), 'assets/pet/pet_idle.webp');
    });

    testWidgets('action = wave → hiển thị pet_wave.webp', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PetCharacter(
              baseState: PetVisualState.idle,
              action: PetAction.wave,
              size: 160,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(_assetName(tester), 'assets/pet/pet_wave.webp');
    });

    testWidgets('action = surprised → hiển thị pet_surprised.webp',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PetCharacter(
              baseState: PetVisualState.idle,
              action: PetAction.surprised,
              size: 160,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(_assetName(tester), 'assets/pet/pet_surprised.webp');
    });

    testWidgets('action = happy → hiển thị pet_happy.webp', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PetCharacter(
              baseState: PetVisualState.idle,
              action: PetAction.happy,
              size: 160,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(_assetName(tester), 'assets/pet/pet_happy.webp');
    });

    testWidgets('chạm vào nhân vật → tự phát "chào" rồi tự về idle',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PetCharacter(baseState: PetVisualState.idle, size: 160),
          ),
        ),
      );
      await tester.pump();
      expect(_assetName(tester), 'assets/pet/pet_idle.webp');

      // Chạm vào nhân vật.
      await tester.tap(find.byType(PetCharacter));
      await tester.pump();
      expect(_assetName(tester), 'assets/pet/pet_wave.webp');

      // Sau 3 giây → trở về idle.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(_assetName(tester), 'assets/pet/pet_idle.webp');
    });

    testWidgets('onTapAction được gọi khi chạm (không tự phát wave)',
        (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PetCharacter(
              baseState: PetVisualState.idle,
              size: 160,
              onTapAction: () => tapped++,
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(PetCharacter));
      await tester.pump();

      expect(tapped, 1);
      // Không tự đổi animation — parent chịu trách nhiệm.
      expect(_assetName(tester), 'assets/pet/pet_idle.webp');
    });

    testWidgets('dispose trong lúc timer đang chạy → không crash',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PetCharacter(baseState: PetVisualState.idle, size: 160),
          ),
        ),
      );
      await tester.pump();

      // Chạm → bật timer 3 giây.
      await tester.tap(find.byType(PetCharacter));
      await tester.pump();

      // Tháo widget trước khi timer kết thúc.
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump(const Duration(seconds: 5));

      // Không có exception nào xảy ra.
      expect(tester.takeException(), isNull);
    });
  });

  group('PetVisuals — suy ra mood từ chỉ số', () {
    test('đói → sad', () {
      expect(
        PetVisuals.fromStats(hunger: 0.1, happiness: 0.9),
        PetVisualState.sad,
      );
    });

    test('buồn → sad', () {
      expect(
        PetVisuals.fromStats(hunger: 0.9, happiness: 0.1),
        PetVisualState.sad,
      );
    });

    test('vui + no → happy', () {
      expect(
        PetVisuals.fromStats(hunger: 0.8, happiness: 0.9),
        PetVisualState.happy,
      );
    });

    test('mức trung bình → idle', () {
      expect(
        PetVisuals.fromStats(hunger: 0.5, happiness: 0.3),
        PetVisualState.idle,
      );
    });

    test('moodLabel phân biệt các mức', () {
      expect(PetVisuals.moodLabel(hunger: 0.1, happiness: 0.9), 'Đói');
      expect(PetVisuals.moodLabel(hunger: 0.9, happiness: 0.1), 'Buồn');
      expect(PetVisuals.moodLabel(hunger: 0.25, happiness: 0.9), 'Đang đói');
      expect(PetVisuals.moodLabel(hunger: 0.9, happiness: 0.8), 'Vui vẻ');
      expect(PetVisuals.moodLabel(hunger: 0.9, happiness: 0.5), 'Hài lòng');
      expect(PetVisuals.moodLabel(hunger: 0.9, happiness: 0.3), 'Bình thường');
    });

    test('moodEmoji trả về emoji khác nhau theo mức', () {
      final hungry = PetVisuals.moodEmoji(hunger: 0.1, happiness: 0.9);
      final happy = PetVisuals.moodEmoji(hunger: 0.9, happiness: 0.9);
      expect(hungry, isNot(happy));
    });
  });

  group('PetVisuals — đường dẫn asset', () {
    test('mọi trạng thái đều có asset .webp có alpha', () {
      for (final state in PetVisualState.values) {
        expect(
          PetVisuals.assetPath(state),
          endsWith('.webp'),
          reason: '$state phải dùng Animated WebP (có alpha)',
        );
      }
    });

    test('fromAction ánh xạ đúng', () {
      expect(PetVisuals.fromAction(PetAction.wave), PetVisualState.wave);
      expect(PetVisuals.fromAction(PetAction.happy), PetVisualState.happy);
      expect(
        PetVisuals.fromAction(PetAction.surprised),
        PetVisualState.surprised,
      );
      expect(PetVisuals.fromAction(PetAction.none), PetVisualState.idle);
    });
  });
}
