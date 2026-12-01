// ChatStickers
//
// Danh muc sticker emoji dung cho tin nhan.
// Nhom theo cam xuc de nhanh cho nguoi dung.

/// Nhom sticker.
class StickerGroup {
  final String label;
  final List<String> emojis;

  const StickerGroup({required this.label, required this.emojis});
}

/// Danh muc sticker tinh san.
class ChatStickers {
  ChatStickers._();

  static const List<StickerGroup> groups = [
    StickerGroup(
      label: 'Yeu thuong',
      emojis: ['\u2764\uFE0F', '\u{1F970}', '\u{1F60D}', '\u{1F618}', '\u{1F62D}', '\u{1F495}'],
    ),
    StickerGroup(
      label: 'Vui ve',
      emojis: ['\u{1F602}', '\u{1F923}', '\u{1F606}', '\u{1F929}', '\u{1F973}', '\u{1F604}'],
    ),
    StickerGroup(
      label: 'Cam xuc',
      emojis: ['\u{1F622}', '\u{1F62D}', '\u{1F621}', '\u{1F614}', '\u{1F633}', '\u{1F97A}'],
    ),
    StickerGroup(
      label: 'Tinh cam',
      emojis: ['\u{1F62D}', '\u{1F62C}', '\u{1F929}', '\u{1F60F}', '\u{1F911}', '\u{1F525}'],
    ),
  ];

  /// Flatten thanh danh sach emoji.
  static List<String> get all =>
      groups.expand((g) => g.emojis).toList(growable: false);
}
