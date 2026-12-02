import 'package:flutter/material.dart';

import '../../constants/mate_theme.dart';
import '../../models/couple_model.dart';
import '../../services/couple_service.dart';
import '../../widgets/settings_widgets.dart';

/// ============================================================
/// CoupleInformationScreen — Màn hình "Thông tin cặp đôi".
///
/// Quản lý dữ liệu CHUNG của cặp đôi (không phải hồ sơ cá nhân):
///   • Tên + avatar của cả 2 người (đọc, không sửa ở đây).
///   • Ngày bắt đầu yêu — SỬA ĐƯỢC (ảnh hưởng "Bên nhau N ngày").
///   • Thời gian yêu nhau (tự tính từ ngày bắt đầu).
///   • Kỷ niệm sắp tới (tự tính).
///   • Ghi chú chung của cặp đôi (coupleNote).
///
/// NGUỒN SỰ THẬT: `couples/{code}` — cả 2 người đều đọc/ghi được,
/// nên mọi thay đổi đều đồng bộ 2 chiều qua Firestore realtime.
/// ============================================================

class CoupleInformationScreen extends StatefulWidget {
  final String coupleId;
  final String currentUserId;
  final CoupleData? coupleData;

  const CoupleInformationScreen({
    super.key,
    required this.coupleId,
    required this.currentUserId,
    this.coupleData,
  });

  @override
  State<CoupleInformationScreen> createState() =>
      _CoupleInformationScreenState();
}

class _CoupleInformationScreenState extends State<CoupleInformationScreen> {
  final _noteCtrl = TextEditingController();

  bool _savingNote = false;
  bool _savingDate = false;
  bool _editingNote = false;
  DateTime? _pendingStartDate;

  static const int _maxNote = 200;

  @override
  void initState() {
    super.initState();
    _noteCtrl.text = widget.coupleData?.coupleNote ?? '';
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------
  // Ngày bắt đầu
  // ------------------------------------------------------------

  Future<void> _pickStartDate() async {
    final current = widget.coupleData?.startDate ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      helpText: 'Chọn ngày bắt đầu yêu',
      cancelText: 'Huỷ',
      confirmText: 'Chọn',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(
            primary: MateColors.pink,
            onPrimary: Colors.white,
            surface: Colors.white,
            onSurface: MateColors.plum,
          ),
        ),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _pendingStartDate = picked);
  }

  Future<void> _saveStartDate() async {
    final date = _pendingStartDate;
    if (date == null) return;

    setState(() => _savingDate = true);
    try {
      await CoupleService.instance.updateStartDate(widget.coupleId, date);
      if (!mounted) return;
      setState(() => _pendingStartDate = null);
      showSettingsSnack(context, 'Đã cập nhật ngày bắt đầu 💕');
    } catch (e) {
      if (mounted) {
        showSettingsSnack(context, 'Lỗi khi lưu ngày: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _savingDate = false);
    }
  }

  // ------------------------------------------------------------
  // Ghi chú chung
  // ------------------------------------------------------------

  Future<void> _saveNote() async {
    final note = _noteCtrl.text.trim();
    setState(() => _savingNote = true);
    try {
      await CoupleService.instance.updateCoupleNote(widget.coupleId, note);
      if (!mounted) return;
      setState(() => _editingNote = false);
      showSettingsSnack(
        context,
        note.isEmpty ? 'Đã xoá ghi chú' : 'Đã lưu ghi chú 💕',
      );
    } catch (e) {
      if (mounted) {
        showSettingsSnack(context, 'Lỗi khi lưu ghi chú: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _savingNote = false);
    }
  }

  // ------------------------------------------------------------
  // Build
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final data = widget.coupleData;

    // ---- Chưa ghép đôi: empty state ----
    if (data == null || !data.isPaired) {
      return Scaffold(
        backgroundColor: const Color(0xFFFFEBF1),
        appBar: const SettingsAppBar(title: 'Thông tin cặp đôi'),
        body: SettingsEmptyState(
          icon: Icons.favorite_border_rounded,
          title: 'Chưa có thông tin cặp đôi',
          message:
              'Hãy ghép đôi với người yêu để cùng quản lý ngày yêu nhau, '
              'kỷ niệm và ghi chú riêng cho hai bạn.',
          action: SettingsPrimaryButton(
            label: 'Quản lý kết nối',
            icon: Icons.handshake_rounded,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      );
    }

    final me = _resolveByUid(data, widget.currentUserId);
    final partner = _resolvePartnerByUid(data, widget.currentUserId);

    final startDate = _pendingStartDate ?? data.startDate;
    final daysLoved = DateTime.now().difference(startDate).inDays.abs();
    final nextAnniversary = _nextAnniversary(startDate);
    final daysToAnniversary =
        nextAnniversary?.difference(DateTime.now()).inDays;

    return Scaffold(
      backgroundColor: const Color(0xFFFFEBF1),
      appBar: const SettingsAppBar(
        title: 'Thông tin cặp đôi',
        subtitle: 'Dữ liệu chung của hai bạn',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // ---- 2 người ----
          SettingsCard(
            child: Row(
              children: [
                Expanded(
                  child: _PartnerColumn(
                    avatarUrl: me?.avatarUrl,
                    name: me?.name ?? 'Bạn',
                    role: 'Bạn',
                    status: me?.status,
                  ),
                ),
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: MateColors.primaryGradient,
                    shape: BoxShape.circle,
                    boxShadow: MateShadows.cta,
                  ),
                  child: const Icon(Icons.favorite_rounded,
                      color: Colors.white, size: 20),
                ),
                Expanded(
                  child: _PartnerColumn(
                    avatarUrl: partner?.avatarUrl,
                    name: partner?.name ?? 'Người yêu',
                    role: 'Người yêu',
                    status: partner?.status,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // ---- Ngày bắt đầu ----
          const SettingsSectionTitle(
            title: 'Ngày bắt đầu yêu',
            icon: Icons.event_rounded,
          ),
          SettingsCard(
            child: Column(
              children: [
                SettingsInfoRow(
                  icon: Icons.calendar_month_rounded,
                  label: 'Ngày yêu nhau',
                  value: _formatDate(startDate),
                ),
                SettingsInfoRow(
                  icon: Icons.favorite_rounded,
                  label: 'Thời gian bên nhau',
                  value: '$daysLoved ngày',
                  valueColor: MateColors.pinkDeep,
                ),
                if (nextAnniversary != null)
                  SettingsInfoRow(
                    icon: Icons.celebration_rounded,
                    label: 'Kỷ niệm sắp tới',
                    value:
                        '${_formatDate(nextAnniversary)}'
                        '${daysToAnniversary != null && daysToAnniversary >= 0 ? ' (còn $daysToAnniversary ngày)' : ''}',
                  ),
                const SizedBox(height: 8),
                if (_pendingStartDate == null)
                  SettingsSecondaryButton(
                    label: 'Thay đổi ngày bắt đầu',
                    icon: Icons.edit_calendar_rounded,
                    onPressed: _savingDate ? null : _pickStartDate,
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: SettingsSecondaryButton(
                          label: 'Huỷ',
                          onPressed:
                              _savingDate ? null : () => setState(() => _pendingStartDate = null),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SettingsPrimaryButton(
                          label: 'Lưu',
                          loading: _savingDate,
                          onPressed: _savingDate ? null : _saveStartDate,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // ---- Ghi chú chung ----
          const SettingsSectionTitle(
            title: 'Ghi chú chung',
            icon: Icons.sticky_note_2_outlined,
          ),
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_editingNote) ...[
                  SettingsTextField(
                    controller: _noteCtrl,
                    label: 'Ghi chú cho cặp đôi',
                    hint: 'Kỷ niệm, kế hoạch, lời hẹn...',
                    maxLines: 4,
                    maxLength: _maxNote,
                    helperText: 'Cả hai bạn đều thấy và sửa được',
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: SettingsSecondaryButton(
                          label: 'Huỷ',
                          onPressed: _savingNote
                              ? null
                              : () => setState(() {
                                    _editingNote = false;
                                    _noteCtrl.text =
                                        widget.coupleData?.coupleNote ?? '';
                                  }),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SettingsPrimaryButton(
                          label: 'Lưu',
                          loading: _savingNote,
                          onPressed: _savingNote ? null : _saveNote,
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  Text(
                    _noteCtrl.text.trim().isEmpty
                        ? 'Chưa có ghi chú nào cho cặp đôi.'
                        : _noteCtrl.text.trim(),
                    style: TextStyle(
                      color: _noteCtrl.text.trim().isEmpty
                          ? MateColors.rose.withAlpha(178)
                          : MateColors.plum,
                      fontSize: 13.5,
                      height: 1.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SettingsSecondaryButton(
                    label: 'Chỉnh sửa ghi chú',
                    icon: Icons.edit_outlined,
                    onPressed: () => setState(() => _editingNote = true),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),

          // ---- Mốc thời gian ----
          const SettingsSectionTitle(
            title: 'Mốc thời gian',
            icon: Icons.history_rounded,
          ),
          SettingsCard(
            child: Column(
              children: [
                SettingsInfoRow(
                  icon: Icons.calendar_today_rounded,
                  label: 'Ngày tạo cặp đôi',
                  value: data.connectedAt != null
                      ? _formatDate(data.connectedAt!)
                      : 'Chưa ghi nhận',
                ),
                SettingsInfoRow(
                  icon: Icons.hourglass_bottom_rounded,
                  label: 'Số ngày bên nhau',
                  value: '$daysLoved ngày',
                ),
                SettingsInfoRow(
                  icon: Icons.auto_awesome_rounded,
                  label: 'Số năm yêu nhau',
                  value: '${_yearsTogether(startDate)} năm',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // Helpers
  // ------------------------------------------------------------

  static UserInfo? _resolveByUid(CoupleData data, String uid) {
    if (uid.isEmpty) return data.user1;
    if (data.user1.uid == uid) return data.user1;
    if (data.user2.uid == uid) return data.user2;
    // Tìm trong map members (fallback cho dữ liệu legacy).
    return data.members[uid];
  }

  static UserInfo? _resolvePartnerByUid(CoupleData data, String uid) {
    if (uid.isEmpty) return data.user2;
    if (data.user1.uid == uid) return data.user2;
    if (data.user2.uid == uid) return data.user1;
    for (final entry in data.members.entries) {
      if (entry.key != uid) return entry.value;
    }
    return data.user2;
  }

  static String _formatDate(DateTime d) {
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    return '$dd/$mm/${d.year}';
  }

  /// Ngày kỷ niệm tiếp theo (tháng/năm giống startDate).
  static DateTime? _nextAnniversary(DateTime startDate) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    var candidate = _anniversaryIn(startDate, now.year);
    if (!candidate.isAfter(today)) {
      candidate = _anniversaryIn(startDate, now.year + 1);
    }
    return candidate;
  }

  static DateTime _anniversaryIn(DateTime startDate, int year) {
    final lastDay = DateTime(year, startDate.month + 1, 0).day;
    final safeDay =
        startDate.day > lastDay ? lastDay : startDate.day;
    return DateTime(year, startDate.month, safeDay);
  }

  static int _yearsTogether(DateTime startDate) {
    final now = DateTime.now();
    var years = now.year - startDate.year;
    final anniv = _anniversaryIn(startDate, now.year);
    if (anniv.isBefore(DateTime(now.year, now.month, now.day))) years -= 1;
    return years < 0 ? 0 : years;
  }
}

/// Cột hiển thị 1 người trong card "2 người".
class _PartnerColumn extends StatelessWidget {
  final String? avatarUrl;
  final String name;
  final String role;
  final String? status;

  const _PartnerColumn({
    required this.avatarUrl,
    required this.name,
    required this.role,
    this.status,
  });

  @override
  Widget build(BuildContext context) {
    // Dart không tự promote `status` (final field) trong `&&` ⇒ dùng
    // biến local để kiểm tra an toàn null.
    final hasStatus = status != null && status!.isNotEmpty;

    return Column(
      children: [
        SettingsAvatar(
          avatarUrl: avatarUrl,
          name: name,
          size: 72,
        ),
        const SizedBox(height: 8),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: MateColors.plum,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          hasStatus ? status! : role,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: hasStatus
                ? MateColors.pinkDeep
                : MateColors.rose.withAlpha(204),
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
