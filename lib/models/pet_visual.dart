/// ============================================================
/// PetVisualState / PetAction - Trạng thái hiển thị của nhân vật Pet.
///
/// Được dùng bởi:
///   - lib/widgets/pet_character.dart  (chọn asset + hiển thị animation)
///   - lib/screens/tabs/pet_tab.dart   (suy ra trạng thái từ chỉ số)
///
/// Tài nguyên (sinh bởi tools/prepare_pet_assets.ps1 + prepare_pet_alpha.ps1):
///   assets/pet/pet_idle.webp      → nhàn rỗi / mặc định        (có alpha)
///   assets/pet/pet_happy.webp     → vui vẻ / cho ăn / chơi cùng (có alpha)
///   assets/pet/pet_surprised.webp → ngạc nhiên / lên level      (có alpha)
///   assets/pet/pet_wave.webp      → chào / chạm vào pet         (có alpha)
///   assets/pet/pet_sad.webp       → buồn / đói / chỉ số thấp   (có alpha)
///
/// File `.png` cùng thư mục là **frame tĩnh** có alpha (dự phòng).
/// File `.mp4` là bản gốc **có nền đặc** (chỉ để tham khảo / nguồn).
/// ============================================================
library;

// ignore_for_file: dangling_library_doc_comments

/// Loại tài nguyên của một trạng thái.
enum PetAssetKind {
  /// Animated WebP có alpha — nền trong suốt, hòa vào gradient hồng.
  animatedWebp,

  /// PNG tĩnh có alpha — dự phòng.
  alphaImage,

  /// Video có nền đặc (MP4) — không khuyến nghị dùng cho UI.
  solidVideo,
}

/// Trạng thái tĩnh của pet, suy ra từ hunger + happiness.
enum PetVisualState { idle, happy, surprised, wave, sad }

/// Hành động tạm thời (ghi đè trạng thái tĩnh trong ~3 giây).
enum PetAction { none, wave, happy, surprised }

class PetVisuals {
  PetVisuals._();

  /// Đường dẫn **Animated WebP** (có alpha) cho từng trạng thái.
  static const Map<PetVisualState, String> animatedWebpPaths = {
    PetVisualState.idle: 'assets/pet/pet_idle.webp',
    PetVisualState.happy: 'assets/pet/pet_happy.webp',
    PetVisualState.surprised: 'assets/pet/pet_surprised.webp',
    PetVisualState.wave: 'assets/pet/pet_wave.webp',
    PetVisualState.sad: 'assets/pet/pet_sad.webp',
  };

  /// Đường dẫn **PNG tĩnh** (có alpha) — dự phòng.
  static const Map<PetVisualState, String> alphaImagePaths = {
    PetVisualState.idle: 'assets/pet/pet_idle.png',
    PetVisualState.happy: 'assets/pet/pet_happy.png',
    PetVisualState.surprised: 'assets/pet/pet_surprised.png',
    PetVisualState.wave: 'assets/pet/pet_wave.png',
    PetVisualState.sad: 'assets/pet/pet_sad.png',
  };

  /// Đường dẫn **MP4** (có nền đặc) — chỉ để tham khảo.
  static const Map<PetVisualState, String> solidVideoPaths = {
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

  /// Đường dẫn asset chính (Animated WebP — có alpha).
  static String assetPath(PetVisualState state) =>
      animatedWebpPaths[state] ?? animatedWebpPaths[PetVisualState.idle]!;

  /// Đường dẫn asset dự phòng (PNG tĩnh — có alpha).
  static String fallbackAssetPath(PetVisualState state) =>
      alphaImagePaths[state] ?? alphaImagePaths[PetVisualState.idle]!;

  /// Đường dẫn video nền đặc (chỉ để tham khảo).
  static String solidAssetPath(PetVisualState state) =>
      solidVideoPaths[state] ?? solidVideoPaths[PetVisualState.idle]!;

  /// Loại tài nguyên của một trạng thái.
  static PetAssetKind assetKind(PetVisualState state) =>
      animatedWebpPaths.containsKey(state)
          ? PetAssetKind.animatedWebp
          : PetAssetKind.solidVideo;

  /// Emoji dự phòng của một trạng thái.
  static String fallbackEmoji(PetVisualState state) =>
      fallbackEmojis[state] ?? fallbackEmojis[PetVisualState.idle]!;

  /// Nhãn tiếng Việt của một trạng thái.
  static String label(PetVisualState state) =>
      labels[state] ?? labels[PetVisualState.idle]!;

  /// Suy ra trạng thái tĩnh từ chỉ số (hunger 0..1, happiness 0..1).
  ///
  /// [LƯU Ý] Kết quả này chỉ dùng để hiển thị **badge / nhãn**, KHÔNG dùng
  /// để chọn animation. Animation chỉ chạy khi người dùng kích hoạt.
  ///
  /// Quy tắc:
  ///   1. Đói/buồn nặng  → sad
  ///   2. Vui + no       → happy
  ///   3. Còn lại         → idle
  static PetVisualState fromStats({
    required double hunger,
    required double happiness,
  }) {
    if (hunger <= 0.15 || happiness <= 0.20) return PetVisualState.sad;
    if (happiness >= 0.40 && hunger >= 0.30) return PetVisualState.happy;
    return PetVisualState.idle;
  }

  /// Nhãn mức chỉ số hiển thị trên badge (chi tiết hơn [label]).
  ///
  /// Phân biệt rõ các mức: Đói / Buồn / Vui vẻ / Bình thường.
  static String moodLabel({
    required double hunger,
    required double happiness,
  }) {
    if (hunger <= 0.15) return 'Đói';
    if (happiness <= 0.20) return 'Buồn';
    if (hunger <= 0.35) return 'Đang đói';
    if (happiness >= 0.70) return 'Vui vẻ';
    if (happiness >= 0.40) return 'Hài lòng';
    return 'Bình thường';
  }

  /// Emoji đi kèm nhãn mức chỉ số.
  static String moodEmoji({
    required double hunger,
    required double happiness,
  }) {
    if (hunger <= 0.15) return '🍽️';
    if (happiness <= 0.20) return '🥺';
    if (hunger <= 0.35) return '🥣';
    if (happiness >= 0.70) return '🥰';
    if (happiness >= 0.40) return '😊';
    return '🦌';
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
