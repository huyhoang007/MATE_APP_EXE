// ============================================================
// LocationSharingControl - UI cho tinh nang "Chia se vi tri" +
// "Tam dung chia se vi tri" trong MapSettingsSheet.
//
// Luong:
//   - Toggle "Chia se vi tri voi nguoi ay" -> goi enableSharing /
//     disableSharing tren LocationSharingService.
//   - Khi dang tam dung -> hien dem nguoc + nut "Bat lai ngay".
//   - Bam "Tam dung chia se vi tri" -> mo LocationPauseSheet de chon
//     15 phut / 1 gio / Den khi bat lai.
//
// Backend that su: Firestore `couples/{code}/locationSharing/{uid}`
// + Rules chan ghi toa do khi tam dung.
// ============================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../constants/mate_theme.dart';
import '../../services/location_sharing_service.dart';
import 'location_pause_sheet.dart';

class LocationSharingControl extends StatefulWidget {
  final String coupleId;
  final String currentUserId;
  final String? partnerId;

  /// Ban ghi hien tai (neu cha co -> widget tu subscribe).
  final LocationSharingRecord? record;

  const LocationSharingControl({
    super.key,
    required this.coupleId,
    required this.currentUserId,
    this.partnerId,
    this.record,
  });

  @override
  State<LocationSharingControl> createState() => _LocationSharingControlState();
}

class _LocationSharingControlState extends State<LocationSharingControl> {
  LocationSharingRecord? _record;
  StreamSubscription<LocationSharingRecord?>? _sub;
  Timer? _ticker;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _record = widget.record;
    _subscribe();
    _startTicker();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker?.cancel();
    super.dispose();
  }

  void _subscribe() {
    if (widget.coupleId.isEmpty || widget.currentUserId.isEmpty) return;
    _sub = LocationSharingService.instance
        .watchMyRecord(widget.coupleId, widget.currentUserId)
        .listen((record) {
      if (!mounted) return;
      setState(() => _record = record);
    });
  }

  /// Timer 1 giay de dem nguoc thoi gian tam dung.
  void _startTicker() {
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      // Chi rebuild khi dang tam dung co han (dem nguoc).
      final r = _record;
      if (r != null && r.isPaused && r.pauseUntil != null) {
        setState(() {});
      }
    });
  }

  bool get _isPaused => _record?.isPaused ?? false;
  bool get _isSharing => _record?.isSharingNow ?? false;
  bool get _isDisabled => _record?.isDisabled ?? true;

  // ============================================================
  // ACTIONS
  // ============================================================

  Future<void> _toggleSharing(bool value) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (value) {
        await LocationSharingService.instance.enableSharing(
          coupleId: widget.coupleId,
          uid: widget.currentUserId,
          partnerId: widget.partnerId ?? '',
        );
        _showSnack('Đã bật chia sẻ vị trí 💕', MateColors.success);
      } else {
        final confirmed = await _confirm(
          title: 'Tắt chia sẻ vị trí?',
          message:
              'Người ấy sẽ không còn thấy vị trí của bạn. '
              'Bạn có thể bật lại bất cứ lúc nào.',
          confirmLabel: 'Tắt chia sẻ',
        );
        if (!confirmed) return;
        await LocationSharingService.instance.disableSharing(
          coupleId: widget.coupleId,
          uid: widget.currentUserId,
        );
        _showSnack('Đã tắt chia sẻ vị trí', MateColors.rose);
      }
    } on LocationSharingException catch (e) {
      _showSnack(e.message, MateColors.danger);
    } catch (e) {
      _showSnack('Đã xảy ra lỗi: $e', MateColors.danger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pauseSharing() async {
    if (_busy) return;

    final option = await LocationPauseSheet.show(
      context,
      isPaused: _isPaused,
      remaining: _record?.remainingPause,
    );
    if (option == null || !mounted) return;

    final confirmed = await _confirm(
      title: 'Tạm dừng chia sẻ vị trí?',
      message: option.duration == null
          ? 'Chia sẻ vị trí sẽ dừng cho tới khi bạn bật lại. '
              'Người ấy sẽ không thấy vị trí của bạn.'
          : 'Chia sẻ vị trí sẽ dừng trong ${option.label}. '
              'Sau đó hệ thống sẽ tự động bật lại.',
      confirmLabel: 'Tạm dừng',
    );
    if (!confirmed || !mounted) return;

    setState(() => _busy = true);
    try {
      await LocationSharingService.instance.pauseSharing(
        coupleId: widget.coupleId,
        uid: widget.currentUserId,
        duration: option.duration,
      );
      _showSnack(
        option.duration == null
            ? 'Đã tạm dừng chia sẻ vị trí'
            : 'Đã tạm dừng chia sẻ vị trí trong ${option.label}',
        MateColors.warning,
      );
    } on LocationSharingException catch (e) {
      _showSnack(e.message, MateColors.danger);
    } catch (e) {
      _showSnack('Đã xảy ra lỗi: $e', MateColors.danger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resumeNow() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await LocationSharingService.instance.resumeSharing(
        coupleId: widget.coupleId,
        uid: widget.currentUserId,
        partnerId: widget.partnerId,
      );
      _showSnack('Đã bật lại chia sẻ vị trí 💕', MateColors.success);
    } on LocationSharingException catch (e) {
      _showSnack(e.message, MateColors.danger);
    } catch (e) {
      _showSnack('Đã xảy ra lỗi: $e', MateColors.danger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ============================================================
  // HELPERS
  // ============================================================

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        title: Text(
          title,
          style: GoogleFonts.baloo2(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: MateColors.plum,
          ),
        ),
        content: Text(
          message,
          style: GoogleFonts.beVietnamPro(
            fontSize: 14,
            height: 1.45,
            color: MateColors.plum,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Huỷ',
              style: GoogleFonts.beVietnamPro(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: MateColors.rose,
              ),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: MateColors.pinkDeep,
            ),
            child: Text(
              confirmLabel,
              style: GoogleFonts.beVietnamPro(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  void _showSnack(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(color: Colors.white),
        ),
        backgroundColor: color,
      ),
    );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final record = _record;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // --- Hang 1: toggle chia se vi tri ---
        SwitchListTile.adaptive(
          value: _isSharing,
          onChanged: _busy ? null : _toggleSharing,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          secondary: _busy
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: MateColors.pinkDeep,
                  ),
                )
              : const Icon(Icons.share_location, color: MateColors.pinkDeep),
          title: Text(
            'Chia sẻ vị trí với người ấy',
            style: GoogleFonts.beVietnamPro(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: MateColors.plum,
            ),
          ),
          subtitle: Text(
            _statusText(record),
            style: GoogleFonts.beVietnamPro(
              fontSize: 12,
              height: 1.35,
              color: _statusColor(record),
              fontWeight: FontWeight.w600,
            ),
          ),
          activeThumbColor: MateColors.pinkDeep,
        ),

        // --- Hang 2: dem nguoc + bat lai ngay (khi dang tam dung) ---
        if (_isPaused) ...[
          const Divider(height: 1, color: MateColors.border),
          _PausedBanner(
            remaining: record?.remainingPause,
            onResume: _busy ? null : _resumeNow,
          ),
        ],

        // --- Hang 3: tam dung chia se ---
        const Divider(height: 1, color: MateColors.border),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          leading: const Icon(Icons.timer_outlined, color: MateColors.pinkDeep),
          title: Text(
            'Tạm dừng chia sẻ vị trí',
            style: GoogleFonts.beVietnamPro(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: MateColors.plum,
            ),
          ),
          subtitle: Text(
            _isPaused
                ? 'Đang tạm dừng. Chọn để đổi thời hạn.'
                : 'Tạm dừng 15 phút / 1 giờ / Đến khi bật lại.',
            style: GoogleFonts.beVietnamPro(
              fontSize: 12,
              height: 1.35,
              color: MateColors.rose,
            ),
          ),
          trailing: const Icon(Icons.chevron_right, color: MateColors.rose),
          onTap: _busy || _isDisabled ? null : _pauseSharing,
        ),
      ],
    );
  }

  String _statusText(LocationSharingRecord? record) {
    if (record == null) {
      return 'Chưa bật. Người ấy sẽ không thấy vị trí của bạn.';
    }
    if (record.isSharingNow) {
      return 'Đang chia sẻ — người ấy có thể xem vị trí của bạn.';
    }
    if (record.isPaused) {
      final left = record.remainingPause;
      if (left == null) {
        return 'Đang tạm dừng — tới khi bạn bật lại.';
      }
      return 'Đang tạm dừng — còn ${formatDuration(left)}.';
    }
    return 'Đã tắt. Người ấy không thấy vị trí của bạn.';
  }

  Color _statusColor(LocationSharingRecord? record) {
    if (record == null) return MateColors.rose;
    if (record.isSharingNow) return MateColors.success;
    if (record.isPaused) return const Color(0xFFB45309);
    return MateColors.rose;
  }
}

// =============================================================
// _PausedBanner - dem nguoc + nut "Bat lai ngay"
// =============================================================
class _PausedBanner extends StatelessWidget {
  final Duration? remaining;
  final VoidCallback? onResume;

  const _PausedBanner({this.remaining, this.onResume});

  @override
  Widget build(BuildContext context) {
    final text = remaining == null
        ? 'Tạm dừng cho tới khi bạn bật lại'
        : 'Còn ${formatDuration(remaining!)}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF1B6),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            const Icon(Icons.timer_outlined, size: 20, color: Color(0xFF8A6A00)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Đang tạm dừng chia sẻ',
                    style: GoogleFonts.beVietnamPro(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF8A6A00),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    text,
                    style: GoogleFonts.beVietnamPro(
                      fontSize: 12,
                      color: const Color(0xFF8A6A00),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: onResume,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF8A6A00),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Bật lại ngay',
                style: GoogleFonts.beVietnamPro(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
