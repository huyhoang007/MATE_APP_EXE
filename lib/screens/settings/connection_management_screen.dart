import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../constants/mate_theme.dart';
import '../../models/couple_model.dart';
import '../../services/auth_service.dart';
import '../../services/pair_service.dart';
import '../../widgets/settings_widgets.dart';

/// ============================================================
/// ConnectionManagementScreen — Màn hình "Quản lý kết nối".
///
/// TÁI SỬ DỤNG hệ thống ghép đôi sẵn có (`PairService`) — KHÔNG tạo
/// hệ thống mới, KHÔNG tạo collection mới.
///
/// KHI CHƯA GHÉP ĐÔI:
///   • Hiện mã ghép đôi hiện tại (nếu có) + Copy + Chia sẻ.
///   • Tạo mã ghép đôi mới.
///   • Nhập mã của người khác để ghép đôi (validate qua PairService).
///   • Từ chối mã không hợp lệ / hết hạn / đã dùng / tự ghép.
///
/// KHI ĐÃ GHÉP ĐÔI:
///   • Thông tin người yêu + trạng thái + ngày ghép đôi.
///   • Quản lý mã mời (copy / chia sẻ).
///   • Nút "Huỷ kết nối" — CÓ XÁC NHẬN trước khi thực hiện.
///
/// [BẢO MẬT] Mọi thao tác ghép đôi đi qua `PairService` (transaction
/// Firestore) ⇒ an toàn với race condition. Client KHÔNG tự ghi
/// `status: 'paired'` — chỉ Admin/transaction mới set được.
/// ============================================================

class ConnectionManagementScreen extends StatefulWidget {
  final String coupleId;
  final String currentUserId;
  final CoupleData? coupleData;

  const ConnectionManagementScreen({
    super.key,
    required this.coupleId,
    required this.currentUserId,
    this.coupleData,
  });

  @override
  State<ConnectionManagementScreen> createState() =>
      _ConnectionManagementScreenState();
}

class _ConnectionManagementScreenState
    extends State<ConnectionManagementScreen> {
  final _codeCtrl = TextEditingController();

  bool _loading = true;
  bool _creating = false;
  bool _joining = false;
  String? _myCode;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final code = await PairService.instance.fetchMyCoupleCode();
      if (!mounted) return;
      setState(() {
        _myCode = code;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  // ------------------------------------------------------------
  // Tạo / chia sẻ mã
  // ------------------------------------------------------------

  Future<void> _createCode() async {
    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      if (!AuthService.instance.isSignedIn) {
        await AuthService.instance.ensureSignedIn(force: true);
      }
      final code = await PairService.instance.createRoom(
        nickname: AuthService.instance.nickname,
        startDate: widget.coupleData?.startDate ?? DateTime.now(),
      );
      if (!mounted) return;
      setState(() {
        _myCode = code;
        _creating = false;
      });
      showSettingsSnack(context, 'Đã tạo mã ghép đôi: $code 💕');
    } on PairException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _creating = false;
      });
      showSettingsSnack(context, e.message, isError: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _creating = false;
      });
      showSettingsSnack(context, 'Lỗi: $e', isError: true);
    }
  }

  Future<void> _copyCode() async {
    final code = _myCode;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) {
      showSettingsSnack(context, 'Đã sao chép mã ghép đôi 💕');
    }
  }

  Future<void> _shareCode() async {
    final code = _myCode;
    if (code == null) return;
    final text =
        '💕 Mình tạo một cặp đôi trên MATE! Mã ghép đôi của mình là: $code\n'
        'Mở app MATE → Quản lý kết nối → Nhập mã để vào cùng nhé!';
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        showSettingsSnack(context, 'Đã sao chép nội dung mời 💕');
      }
    } catch (e) {
      if (mounted) {
        showSettingsSnack(context, 'Không chia sẻ được: $e', isError: true);
      }
    }
  }

  // ------------------------------------------------------------
  // Ghép đôi bằng mã
  // ------------------------------------------------------------

  Future<void> _joinWithCode() async {
    final raw = _codeCtrl.text.trim();
    final validation = PairService.instance.validateCode(raw);
    if (validation != null) {
      showSettingsSnack(context, validation, isError: true);
      return;
    }

    setState(() {
      _joining = true;
      _error = null;
    });

    try {
      if (!AuthService.instance.isSignedIn) {
        await AuthService.instance.ensureSignedIn(force: true);
      }

      final session = await PairService.instance.joinRoom(
        code: raw,
        partnerNickname: AuthService.instance.nickname,
      );

      if (!mounted) return;
      setState(() {
        _joining = false;
        _myCode = session.code;
        _codeCtrl.clear();
      });
      showSettingsSnack(context, 'Ghép đôi thành công! 💕');
    } on PairException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _joining = false;
      });
      showSettingsSnack(context, e.message, isError: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _joining = false;
      });
      showSettingsSnack(context, 'Lỗi: $e', isError: true);
    }
  }

  // ------------------------------------------------------------
  // Huỷ kết nối
  // ------------------------------------------------------------

  Future<void> _confirmDisconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MateRadius.card),
        ),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: MateColors.danger),
            SizedBox(width: 10),
            Text(
              'Huỷ kết nối?',
              style: TextStyle(
                color: MateColors.plum,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        content: Text(
          'Hai bạn sẽ không còn là cặp đôi trên MATE. '
          'Khoảnh khắc, tin nhắn và dữ liệu chung vẫn được giữ, '
          'nhưng bạn sẽ cần mã mới để kết nối lại.\n\n'
          'Bạn có chắc không?',
          style: TextStyle(
            color: MateColors.plum.withAlpha(217),
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            style: TextButton.styleFrom(foregroundColor: MateColors.rose),
            child: const Text('Giữ kết nối'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: MateColors.danger),
            child: const Text(
              'Huỷ kết nối',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _creating = true);
    try {
      await PairService.instance.leaveRoom(code: widget.coupleId);
      if (!mounted) return;
      setState(() {
        _myCode = null;
        _creating = false;
      });
      showSettingsSnack(context, 'Đã huỷ kết nối 💔');
    } on PairException catch (e) {
      if (!mounted) return;
      setState(() => _creating = false);
      showSettingsSnack(context, e.message, isError: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _creating = false);
      showSettingsSnack(context, 'Lỗi: $e', isError: true);
    }
  }

  // ------------------------------------------------------------
  // Build
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final data = widget.coupleData;
    final isPaired = data?.isPaired ?? false;

    return Scaffold(
      backgroundColor: const Color(0xFFFFEBF1),
      appBar: const SettingsAppBar(
        title: 'Quản lý kết nối',
        subtitle: 'Mã ghép đôi & trạng thái cặp',
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: MateColors.pink),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (isPaired)
                  ..._buildPaired(data!)
                else
                  ..._buildNotPaired(),
              ],
            ),
    );
  }

  // ---- Đã ghép đôi ----
  List<Widget> _buildPaired(CoupleData data) {
    final me = _resolveByUid(data, widget.currentUserId);
    final partner = _resolvePartnerByUid(data, widget.currentUserId);

    return [
      SettingsCard(
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: _MiniPerson(
                    avatarUrl: me?.avatarUrl,
                    name: me?.name ?? 'Bạn',
                    role: 'Bạn',
                  ),
                ),
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    gradient: MateColors.primaryGradient,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.favorite_rounded,
                      color: Colors.white, size: 18),
                ),
                Expanded(
                  child: _MiniPerson(
                    avatarUrl: partner?.avatarUrl,
                    name: partner?.name ?? 'Người yêu',
                    role: 'Người yêu',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Divider(color: MateColors.border, height: 1),
            const SizedBox(height: 8),
            SettingsInfoRow(
              icon: Icons.check_circle_rounded,
              label: 'Trạng thái',
              value: 'Đã kết nối',
              valueColor: MateColors.success,
            ),
            SettingsInfoRow(
              icon: Icons.event_available_rounded,
              label: 'Ngày kết nối',
              value: data.connectedAt != null
                  ? _formatDate(data.connectedAt!)
                  : 'Chưa ghi nhận',
            ),
            SettingsInfoRow(
              icon: Icons.favorite_rounded,
              label: 'Thời gian bên nhau',
              value: '${data.daysLoved} ngày',
              valueColor: MateColors.pinkDeep,
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),

      const SettingsSectionTitle(
        title: 'Mã ghép đôi',
        icon: Icons.qr_code_2_rounded,
      ),
      SettingsCard(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                color: MateColors.fieldBg,
                borderRadius: BorderRadius.circular(MateRadius.field),
                border: Border.all(color: MateColors.border),
              ),
              child: Text(
                _myCode ?? data.code,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: MateColors.plum,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 6,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SettingsSecondaryButton(
                    label: 'Sao chép',
                    icon: Icons.copy_rounded,
                    onPressed: _copyCode,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SettingsSecondaryButton(
                    label: 'Chia sẻ',
                    icon: Icons.share_rounded,
                    onPressed: _shareCode,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),

      const SettingsSectionTitle(
        title: 'Nguy hiểm',
        icon: Icons.dangerous_outlined,
      ),
      SettingsCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Huỷ kết nối sẽ ngắt liên kết với người yêu. '
              'Bạn vẫn có thể ghép đôi lại bằng mã mới.',
              style: TextStyle(
                color: MateColors.rose.withAlpha(204),
                fontSize: 12.5,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            SettingsSecondaryButton(
              label: 'Huỷ kết nối',
              icon: Icons.link_off_rounded,
              foreground: MateColors.danger,
              loading: _creating,
              onPressed: _confirmDisconnect,
            ),
          ],
        ),
      ),
    ];
  }

  // ---- Chưa ghép đôi ----
  List<Widget> _buildNotPaired() {
    return [
      // ---- Mã hiện tại ----
      if (_myCode != null) ...[
        const SettingsSectionTitle(
          title: 'Mã ghép đôi của bạn',
          icon: Icons.qr_code_2_rounded,
        ),
        SettingsCard(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: BoxDecoration(
                  color: MateColors.fieldBg,
                  borderRadius: BorderRadius.circular(MateRadius.field),
                  border: Border.all(color: MateColors.border),
                ),
                child: Text(
                  _myCode!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: MateColors.plum,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 6,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Chia sẻ mã này cho người yêu để hai bạn kết nối 💕',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: MateColors.rose.withAlpha(204),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SettingsSecondaryButton(
                      label: 'Sao chép',
                      icon: Icons.copy_rounded,
                      onPressed: _copyCode,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SettingsSecondaryButton(
                      label: 'Chia sẻ',
                      icon: Icons.share_rounded,
                      onPressed: _shareCode,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
      ],

      // ---- Tạo mã mới ----
      const SettingsSectionTitle(
        title: 'Mời người yêu',
        icon: Icons.person_add_alt_rounded,
      ),
      SettingsCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tạo một mã ghép đôi mới rồi gửi cho người yêu.',
              style: TextStyle(
                color: MateColors.rose.withAlpha(204),
                fontSize: 12.5,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            SettingsPrimaryButton(
              label: _creating ? 'Đang tạo...' : 'Tạo mã ghép đôi mới',
              icon: Icons.auto_awesome_rounded,
              loading: _creating,
              onPressed: _creating ? null : _createCode,
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),

      // ---- Nhập mã ----
      const SettingsSectionTitle(
        title: 'Nhập mã ghép đôi',
        icon: Icons.key_rounded,
      ),
      SettingsCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsTextField(
              controller: _codeCtrl,
              label: 'Mã ghép đôi của người yêu',
              hint: 'VD: 6BMKZH',
              prefixIcon: Icons.vpn_key_rounded,
              maxLength: 6,
              textCapitalization: TextCapitalization.characters,
            ),
            const SizedBox(height: 12),
            SettingsPrimaryButton(
              label: _joining ? 'Đang ghép đôi...' : 'Ghép đôi ngay',
              icon: Icons.favorite_rounded,
              loading: _joining,
              onPressed: _joining ? null : _joinWithCode,
            ),
          ],
        ),
      ),

      if (_error != null) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: MateColors.danger.withAlpha(26),
            borderRadius: BorderRadius.circular(MateRadius.field),
            border: Border.all(color: MateColors.danger.withAlpha(77)),
          ),
          child: Row(
            children: [
              const Icon(Icons.error_outline_rounded,
                  color: MateColors.danger, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: MateColors.danger,
                    fontSize: 12.5,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ];
  }

  // ------------------------------------------------------------
  // Helpers
  // ------------------------------------------------------------

  static UserInfo? _resolveByUid(CoupleData data, String uid) {
    if (uid.isEmpty) return data.user1;
    if (data.user1.uid == uid) return data.user1;
    if (data.user2.uid == uid) return data.user2;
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
}

/// Card nhỏ hiển thị 1 người.
class _MiniPerson extends StatelessWidget {
  final String? avatarUrl;
  final String name;
  final String role;

  const _MiniPerson({
    required this.avatarUrl,
    required this.name,
    required this.role,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SettingsAvatar(avatarUrl: avatarUrl, name: name, size: 60),
        const SizedBox(height: 8),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: MateColors.plum,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          role,
          style: TextStyle(
            color: MateColors.rose.withAlpha(204),
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
