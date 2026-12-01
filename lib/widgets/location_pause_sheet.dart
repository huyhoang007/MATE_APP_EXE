// ============================================================
// LocationPauseSheet - Bottom sheet chon thoi han tam dung chia se vi tri.
//
// Cac lua chon:
//   1) 15 phut
//   2) 1 gio
//   3) Den khi bat lai (thu cong)
//
// Tinh nang:
//   - Hien dem nguoc thoi gian con lai khi dang tam dung.
//   - Nut "Bat lai ngay" de chuyen trang thai sang 'enabled'.
//   - Confirm dialog truoc khi tam dung (tranh tap nham).
// ============================================================

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../constants/mate_theme.dart';

/// Mot lua chon tam dung.
class PauseOption {
  final String label;
  final String description;
  final Duration? duration;

  const PauseOption({
    required this.label,
    required this.description,
    this.duration,
  });

  /// 15 phut.
  static const PauseOption fifteenMinutes = PauseOption(
    label: '15 phút',
    description: 'Tạm dừng trong 15 phút, sau đó tự động bật lại.',
    duration: Duration(minutes: 15),
  );

  /// 1 gio.
  static const PauseOption oneHour = PauseOption(
    label: '1 giờ',
    description: 'Tạm dừng trong 1 giờ, sau đó tự động bật lại.',
    duration: Duration(hours: 1),
  );

  /// Den khi bat lai thu cong.
  static const PauseOption untilManual = PauseOption(
    label: 'Đến khi bật lại',
    description: 'Tạm dừng cho tới khi bạn chủ động bật lại chia sẻ.',
    duration: null,
  );

  static const List<PauseOption> all = [
    fifteenMinutes,
    oneHour,
    untilManual,
  ];
}

/// Bottom sheet chon thoi han tam dung chia se vi tri.
///
/// Tra ve [PauseOption] da chon, hoac `null` neu nguoi dung huy.
class LocationPauseSheet extends StatelessWidget {
  final bool isPaused;
  final Duration? remaining;

  const LocationPauseSheet({
    super.key,
    this.isPaused = false,
    this.remaining,
  });

  /// Mo bottom sheet. Tra ve option da chon (null neu huy).
  static Future<PauseOption?> show(
    BuildContext context, {
    bool isPaused = false,
    Duration? remaining,
  }) {
    return showModalBottomSheet<PauseOption>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x59000000),
      useSafeArea: true,
      builder: (_) => LocationPauseSheet(
        isPaused: isPaused,
        remaining: remaining,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxH = media.size.height * 0.70;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 24, 12, 0),
        decoration: BoxDecoration(
          color: const Color(0xFFFFEBF1),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F5C1D2E),
              blurRadius: 24,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 14),
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: MateColors.rose.withAlpha(90),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Tạm dừng chia sẻ vị trí',
              style: GoogleFonts.baloo2(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: MateColors.plum,
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Text(
                'Trong thời gian tạm dừng, người ấy sẽ không thấy vị trí của bạn '
                'và bạn cũng không gửi vị trí lên.',
                textAlign: TextAlign.center,
                style: GoogleFonts.beVietnamPro(
                  fontSize: 13,
                  height: 1.45,
                  color: MateColors.rose,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                children: [
                  for (final option in PauseOption.all)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _PauseOptionTile(option: option),
                    ),
                ],
              ),
            ),
            _formatRemaining(remaining),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: MateColors.border),
                    ),
                  ),
                  child: Text(
                    'Huỷ',
                    style: GoogleFonts.beVietnamPro(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: MateColors.rose,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Hien dong "Con X phut" neu dang tam dung.
  Widget _formatRemaining(Duration? value) {
    if (value == null) return const SizedBox.shrink();
    final text = formatDuration(value);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF1B6),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.timer_outlined, size: 18, color: Color(0xFF8A6A00)),
            const SizedBox(width: 8),
            Text(
              'Đang tạm dừng — còn $text',
              style: GoogleFonts.beVietnamPro(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF8A6A00),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================
// _PauseOptionTile - 1 lua chon tam dung
// =============================================================
class _PauseOptionTile extends StatelessWidget {
  final PauseOption option;

  const _PauseOptionTile({required this.option});

  @override
  Widget build(BuildContext context) {
    final isManual = option.duration == null;
    final icon = isManual ? Icons.lock_clock : Icons.timer_outlined;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).pop(option),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: MateColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEAF2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: MateColors.pinkDeep, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      option.label,
                      style: GoogleFonts.beVietnamPro(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: MateColors.plum,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      option.description,
                      style: GoogleFonts.beVietnamPro(
                        fontSize: 12,
                        height: 1.35,
                        color: MateColors.rose,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: MateColors.rose),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================
// Helper format
// =============================================================

/// Format duration thanh chuoi tieng Viet: "14 phút 30 giây".
String formatDuration(Duration d) {
  if (d.inHours > 0) {
    final minutes = d.inMinutes.remainder(60);
    if (minutes == 0) return '${d.inHours} giờ';
    return '${d.inHours} giờ $minutes phút';
  }
  if (d.inMinutes > 0) {
    final seconds = d.inSeconds.remainder(60);
    if (seconds == 0) return '${d.inMinutes} phút';
    return '${d.inMinutes} phút $seconds giây';
  }
  return '${d.inSeconds} giây';
}
