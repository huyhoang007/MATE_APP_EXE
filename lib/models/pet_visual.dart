/// ============================================================
/// PetVisualState / PetAction - Trạng thái hiển thị của nhân vật Pet.
///
/// Được dùng bởi:
///   - lib/widgets/pet_character.dart  (chọn asset + phát animation)
///   - lib/screens/tabs/pet_tab.dart   (suy ra trạng thái từ chỉ số)
///
/// Tài nguyên tương ứng (được sinh bởi tools/prepare_pet_assets.ps1):
///   assets/pet/pet_idle.mp4       → nhàn rỗi / mặc định
///   assets/pet/pet_happy.mp4      → vui vẻ / cho ăn / chơi cùng
///   assets/pet/pet_surprised.mp4  → ngạc nhiên / lên level
///   assets/pet/pet_wave.mp4       → chào / chạm vào pet
///   assets/pet/pet_sad.mp4        → buồn / đói / chỉ số thấp
library;

// ignore_for_file: dangling_library_doc_comments

/// Trạng thái tĩnh của pet, suy ra từ hunger + happiness.
enum PetVisualState { idle, happy, surprised, wave, sad }

/// Hành động tạm thời (ghi đè trạng thái tĩnh trong ~3 giây).
enum PetAction { none, wave, happy, surprised }

class PetVisuals {
  PetVisuals._();

  /// Đường dẫn asset video cho từng trạng thái.
  static const Map<PetVisualState, String> assetPaths = {
    PetVisualState.idle: 'assets/pet/pet_idle.mp4',
    PetVisualState.happy: 'assets/pet/pet_happy.mp4',
    PetVisualState.surprised: 'assets/pet/pet_surprised.mp4',
    PetVisualState.wave: 'assets/pet/pet_wave.mp4',
    PetVisualState.sad: 'assets/pet/pet_sad.mp4',
  };

  /// Emoji dự phòng — hiển thị khi asset chưa được sinh ra hoặc lỗi load.
  static const Map<PetVisualState, String> fallbackEmojis = {
    PetVisualState.idle: '🦌',
    PetVisualState.happy: '🥰',
    PetVisualState.surprised: '😮',
    PetVisualState.wave: '👋',
    PetVisualState.sad: '🥺',
  };

  /// Nhãn tiếng Việt hiển thị trên UI.
  static const Map<PetVisualState, String> labels = {
    PetVisualState.idle: 'Đang nhàn rỗi',
    PetVisualState.happy: 'Vui vẻ',
    PetVisualState.surprised: 'Ngạc nhiên',
    PetVisualState.wave: 'Đang chào',
    PetVisualState.sad: 'Đang buồn',
  };

  /// Đường dẫn asset của một trạng thái.
  static String assetPath(PetVisualState state) =>
      assetPaths[state] ?? assetPaths[PetVisualState.idle]!;

  /// Emoji dự phòng của một trạng thái.
  static String fallbackEmoji(PetVisualState state) =>
      fallbackEmojis[state] ?? fallbackEmojis[PetVisualState.idle]!;

  /// Nhãn tiếng Việt của một trạng thái.
  static String label(PetVisualState state) =>
      labels[state] ?? labels[PetVisualState.idle]!;

  /// Suy ra trạng thái tĩnh từ chỉ số (hunger 0..1, happiness 0..1).
  ///
  /// Quy tắc (giữ đúng thứ tự ưu tiên của UI cũ):
  ///   1. Đói/buồn nặng  → sad
  ///   2. Vui + no       → happy
  ///   3. Vui vừa        → happy
  ///   4. Còn lại         → idle
  static PetVisualState fromStats({
    required double hunger,
    required double happiness,
  }) {
    if (hunger <= 0.15 || happiness <= 0.20) return PetVisualState.sad;
    if (happiness >= 0.40 && hunger >= 0.30) return PetVisualState.happy;
    if (happiness >= 0.70 && hunger >= 0.50) return PetVisualState.happy;
    return PetVisualState.idle;
  }

  /// Ánh xạ hành động tạm thời → trạng thái hiển thị.
  static PetVisualState fromAction(PetAction action) {
    switch (action) {
      case PetAction.wave:
        return PetVisualState.wave;
      case PetAction.happy:
        return PetVisualState.happy;
      case PetAction.surprised:
        return PetVisualState.surprised;
      case PetAction.none:
        return PetVisualState.idle;
    }
  }
}
