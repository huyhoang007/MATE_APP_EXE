import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../constants/mate_theme.dart';
import '../../models/couple_model.dart';
import '../../services/auth_service.dart';
import '../../services/cloudinary_service.dart';
import '../../services/couple_service.dart';
import '../../utils/media_file.dart';
import '../../utils/media_preview.dart';
import '../../widgets/settings_widgets.dart';

/// ============================================================
/// PersonalInformationScreen — Màn hình "Thông tin cá nhân".
///
/// Cho phép user chỉnh sửa thông tin CỦ MÌNH:
///   • Avatar (đổi từ thư viện thiết bị → upload Cloudinary)
///   • Tên hiển thị
///   • Trạng thái cá nhân (ngắn)
///   • Giới thiệu bản thân (ngắn)
///
/// NGUỒN SỰ THẬT & ĐỒNG BỘ:
///   • `users/{uid}` — hồ sơ cá nhân (đọc/ghi bởi chính user đó).
///   • `couples/{code}/members/{uid}` — thông tin hiển thị cho BẠN NHÂN
///     (tên, avatar, status, bio). Màn hình Profile chính đọc từ đây.
///
///   ⇒ Khi lưu, ta ghi CẢ HAI nơi ⇒ mọi màn hình khác (Profile, Chat,
///   Map…) cập nhật ngay nhờ Firestore realtime.
///
/// [BẢO MẬT] Không thể sửa thông tin của người yêu: mọi ghi vào
/// `members` đều dùng đúng UID của chính mình, và Firestore Rules
/// chặn ghi `members` của user khác.
/// ============================================================

class PersonalInformationScreen extends StatefulWidget {
  final String coupleId;
  final String currentUserId;

  /// Thông tin hiện tại của user (từ `CoupleData.members`).
  ///
  /// Có thể null nếu user chưa ghép đôi → khi đó chỉ sửa được
  /// hồ sơ cá nhân trong `users/{uid}`.
  final UserInfo? member;

  const PersonalInformationScreen({
    super.key,
    required this.coupleId,
    required this.currentUserId,
    this.member,
  });

  @override
  State<PersonalInformationScreen> createState() =>
      _PersonalInformationScreenState();
}

class _PersonalInformationScreenState extends State<PersonalInformationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _statusCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  final _picker = ImagePicker();

  /// Avatar đang chờ upload (null = chưa đổi).
  XFile? _pendingAvatar;

  /// URL avatar hiện tại (từ Firestore).
  String? _avatarUrl;

  bool _saving = false;
  bool _uploadingAvatar = false;

  /// Giới hạn độ dài.
  static const int _maxName = 30;
  static const int _maxStatus = 40;
  static const int _maxBio = 160;
  static const int _maxAvatarBytes = 5 * 1024 * 1024; // 5 MB

  @override
  void initState() {
    super.initState();
    final m = widget.member;
    final profile = AuthService.instance.profile;

    _nameCtrl.text = m?.name ?? profile?.nickname ?? '';
    _statusCtrl.text = m?.status ?? profile?.status ?? '';
    _bioCtrl.text = m?.bio ?? profile?.bio ?? '';
    _avatarUrl = m?.avatarUrl ?? profile?.avatarUrl;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _statusCtrl.dispose();
    _bioCtrl.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------
  // Avatar
  // ------------------------------------------------------------

  Future<void> _pickAvatar() async {
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1024,
      );
      if (picked == null || !mounted) return;

      // Kiểm tra kích thước trước khi upload.
      final size = await picked.length();
      if (size > _maxAvatarBytes) {
        final mb = (size / (1024 * 1024)).toStringAsFixed(1);
        if (mounted) {
          showSettingsSnack(
            context,
            'Ảnh quá lớn ($mb MB). Giới hạn ${_maxAvatarBytes ~/ (1024 * 1024)} MB.',
            isError: true,
          );
        }
        return;
      }

      setState(() => _pendingAvatar = picked);
    } catch (e) {
      if (mounted) {
        showSettingsSnack(context, 'Không mở được thư viện ảnh: $e',
            isError: true);
      }
    }
  }

  /// Upload avatar lên Cloudinary và trả về URL.
  ///
  /// Dùng `mate/{coupleId}/avatars/{uid}` làm folder + public_id ⇒ mỗi
  /// user có đúng 1 avatar.
  ///
  /// [QUAN TRỌNG] `overwrite: true` ⇒ đổi avatar sẽ GHI ĐÈ file cũ trên
  /// Cloudinary thay vì tạo file mới (`avatar_uid`, `avatar_uid1`, ...).
  /// Nếu không có `overwrite`, mỗi lần đổi avatar sẽ tích tụ 1 file rác.
  ///
  /// [CACHE-BUSTING] Vì `public_id` không đổi nên `secure_url` cũng không
  /// đổi ⇒ trình duyệt/mobile cache lại ảnh cũ ⇒ user thấy avatar không
  /// thay đổi. Thêm `?v=<timestamp>` vào URL để ép tải ảnh mới.
  Future<String> _uploadAvatar(XFile file) async {
    final url = await CloudinaryService.instance.uploadMedia(
      file: MediaFile(file),
      coupleId: widget.coupleId,
      momentId: 'avatar_${widget.currentUserId}',
      isVideo: false,
      overwrite: true,
      folderOverride: 'mate/${widget.coupleId}/avatars',
    );

    final sep = url.contains('?') ? '&' : '?';
    final version = DateTime.now().millisecondsSinceEpoch;
    return '$url${sep}v=$version';
  }

  // ------------------------------------------------------------
  // Lưu
  // ------------------------------------------------------------

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final name = _nameCtrl.text.trim();
    final status = _statusCtrl.text.trim();
    final bio = _bioCtrl.text.trim();

    setState(() => _saving = true);

    try {
      // 1. Upload avatar (nếu có avatar mới).
      var avatarUrl = _avatarUrl;
      if (_pendingAvatar != null) {
        setState(() => _uploadingAvatar = true);
        avatarUrl = await _uploadAvatar(_pendingAvatar!);
        if (!mounted) return;
        setState(() => _uploadingAvatar = false);
      }

      // 2. Lưu hồ sơ cá nhân `users/{uid}`.
      await AuthService.instance.updatePersonalInfo(
        nickname: name,
        status: status,
        bio: bio,
        clearStatus: status.isEmpty,
        clearBio: bio.isEmpty,
      );

      // 3. Lưu URL avatar vào hồ sơ cá nhân.
      if (avatarUrl != null && _pendingAvatar != null) {
        await AuthService.instance.updateAvatarUrl(avatarUrl);
      }

      // 4. Đồng bộ sang `couples/{code}/members/{uid}` để màn hình
      //    Profile + mọi nơi khác cập nhật ngay.
      await CoupleService.instance.syncPersonalInfo(
        widget.coupleId,
        uid: widget.currentUserId,
        name: name,
        avatarUrl: _pendingAvatar != null ? avatarUrl : null,
        status: status,
        bio: bio,
        clearStatus: status.isEmpty,
        clearBio: bio.isEmpty,
      );

      if (!mounted) return;
      setState(() {
        _avatarUrl = avatarUrl;
        _pendingAvatar = null;
      });
      showSettingsSnack(context, 'Đã cập nhật thông tin cá nhân 💕');
    } catch (e) {
      if (mounted) {
        showSettingsSnack(context, 'Lỗi khi lưu: $e', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _uploadingAvatar = false;
        });
      }
    }
  }

  void _cancel() {
    // Hoàn tác các thay đổi chưa lưu.
    final m = widget.member;
    final profile = AuthService.instance.profile;
    setState(() {
      _nameCtrl.text = m?.name ?? profile?.nickname ?? '';
      _statusCtrl.text = m?.status ?? profile?.status ?? '';
      _bioCtrl.text = m?.bio ?? profile?.bio ?? '';
      _avatarUrl = m?.avatarUrl ?? profile?.avatarUrl;
      _pendingAvatar = null;
    });
    Navigator.of(context).maybePop();
  }

  // ------------------------------------------------------------
  // Validate
  // ------------------------------------------------------------

  String? _validateName(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Tên hiển thị không được để trống';
    if (v.length > _maxName) return 'Tên tối đa $_maxName ký tự';
    return null;
  }

  String? _validateStatus(String? value) {
    if ((value ?? '').trim().length > _maxStatus) {
      return 'Trạng thái tối đa $_maxStatus ký tự';
    }
    return null;
  }

  String? _validateBio(String? value) {
    if ((value ?? '').trim().length > _maxBio) {
      return 'Giới thiệu tối đa $_maxBio ký tự';
    }
    return null;
  }

  // ------------------------------------------------------------
  // Build
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final hasChanges = _hasChanges();

    return Scaffold(
      backgroundColor: const Color(0xFFFFEBF1),
      appBar: const SettingsAppBar(
        title: 'Thông tin cá nhân',
        subtitle: 'Cập nhật hồ sơ của bạn',
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            // ---- Avatar ----
            SettingsCard(
              child: Column(
                children: [
                  SettingsAvatar(
                    avatarUrl: _avatarUrl,
                    // Ảnh local đang chọn ⇒ preview ngay (chưa cần upload).
                    imageProvider: _pendingAvatar != null
                        ? buildLocalImageProvider(_pendingAvatar!.path)
                        : null,
                    name: _nameCtrl.text,
                    size: 104,
                    onTap: _uploadingAvatar ? null : _pickAvatar,
                  ),
                  const SizedBox(height: 12),
                  if (_uploadingAvatar)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: MateColors.pinkDeep,
                        ),
                      ),
                    )
                  else
                    TextButton.icon(
                      onPressed: _pickAvatar,
                      icon: const Icon(Icons.photo_library_rounded, size: 18),
                      label: Text(
                        _pendingAvatar != null
                            ? 'Đổi ảnh khác'
                            : (_avatarUrl == null
                                ? 'Chọn ảnh từ thư viện'
                                : 'Đổi ảnh'),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: MateColors.pinkDeep,
                      ),
                    ),
                  if (_pendingAvatar != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: TextButton(
                        onPressed: () =>
                            setState(() => _pendingAvatar = null),
                        style: TextButton.styleFrom(
                          foregroundColor: MateColors.rose,
                        ),
                        child: const Text('Bỏ ảnh đang chọn'),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    'Ảnh sẽ hiển thị cho người yêu của bạn',
                    style: TextStyle(
                      color: MateColors.rose.withAlpha(178),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // ---- Thông tin cơ bản ----
            const SettingsSectionTitle(
              title: 'Thông tin cơ bản',
              icon: Icons.badge_outlined,
            ),
            SettingsCard(
              child: Column(
                children: [
                  SettingsTextField(
                    controller: _nameCtrl,
                    label: 'Tên hiển thị',
                    hint: 'Ví dụ: Minh Anh',
                    prefixIcon: Icons.person_outline_rounded,
                    maxLength: _maxName,
                    validator: _validateName,
                  ),
                  const SizedBox(height: 12),
                  SettingsTextField(
                    controller: _statusCtrl,
                    label: 'Trạng thái',
                    hint: 'Ví dụ: Đang hạnh phúc 🥰',
                    prefixIcon: Icons.mood_rounded,
                    maxLength: _maxStatus,
                    validator: _validateStatus,
                    helperText: 'Trạng thái ngắn hiển thị cạnh tên bạn',
                  ),
                  const SizedBox(height: 12),
                  SettingsTextField(
                    controller: _bioCtrl,
                    label: 'Giới thiệu bản thân',
                    hint: 'Chút về bạn...',
                    prefixIcon: Icons.info_outline_rounded,
                    maxLines: 3,
                    maxLength: _maxBio,
                    validator: _validateBio,
                    helperText: 'Tối đa $_maxBio ký tự',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // ---- Thông tin tài khoản (read-only) ----
            const SettingsSectionTitle(
              title: 'Thông tin tài khoản',
              icon: Icons.lock_outline_rounded,
            ),
            SettingsCard(
              child: Column(
                children: [
                  SettingsInfoRow(
                    icon: Icons.fingerprint_rounded,
                    label: 'ID tài khoản',
                    value: widget.currentUserId,
                  ),
                  SettingsInfoRow(
                    icon: Icons.favorite_rounded,
                    label: 'Mã ghép đôi',
                    value: widget.coupleId,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // ---- Buttons ----
            SettingsPrimaryButton(
              label: 'Lưu thay đổi',
              icon: Icons.check_rounded,
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
            const SizedBox(height: 10),
            SettingsSecondaryButton(
              label: 'Huỷ',
              icon: Icons.close_rounded,
              onPressed: _saving ? null : _cancel,
            ),
            const SizedBox(height: 12),
            if (hasChanges)
              Text(
                'Bạn có thay đổi chưa lưu',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: MateColors.warning,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
  }

  bool _hasChanges() {
    final m = widget.member;
    final profile = AuthService.instance.profile;
    final origName = m?.name ?? profile?.nickname ?? '';
    final origStatus = m?.status ?? profile?.status ?? '';
    final origBio = m?.bio ?? profile?.bio ?? '';
    final origAvatar = m?.avatarUrl ?? profile?.avatarUrl;

    return _nameCtrl.text.trim() != origName ||
        _statusCtrl.text.trim() != origStatus ||
        _bioCtrl.text.trim() != origBio ||
        _pendingAvatar != null ||
        _avatarUrl != origAvatar;
  }
}
