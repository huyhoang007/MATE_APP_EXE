// ============================================================
// settings_widgets.dart — Widget dùng chung cho các màn hình Cài đặt
// (Thông tin cá nhân / Thông tin cặp đôi / Quản lý kết nối).
//
// Gom các primitive UI lặp lại vào 1 chỗ để 3 màn hình đồng nhất
// với design language của MATE: hồng pastel, card bo góc, shadow mềm.
//
// LƯU Ý: KHÔNG sửa lại màn hình Profile chính. Các widget ở đây chỉ
// dùng cho màn hình Settings mới.
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/mate_theme.dart';

/// Header chung cho màn hình Settings: nút back + tiêu đề + subtitle.
///
/// Đặt trong `AppBar` để mọi màn hình có nút quay lại rõ ràng.
class SettingsAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const SettingsAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(subtitle != null ? 76 : 60);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      automaticallyImplyLeading: false,
      leading: IconButton(
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.arrow_back_ios_new_rounded),
        color: MateColors.plum,
        iconSize: 20,
        tooltip: 'Quay lại',
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: MateColors.plum,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              style: TextStyle(
                color: MateColors.rose.withAlpha(204),
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
      actions: [?trailing, const SizedBox(width: 8)],
    );
  }
}

/// Card trắng bo góc có shadow mềm — dùng để gom nội dung.
class SettingsCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;

  const SettingsCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: color ?? MateColors.cardBg,
        borderRadius: BorderRadius.circular(MateRadius.card),
        border: Border.all(color: MateColors.border, width: 1.2),
        boxShadow: MateShadows.soft,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(MateRadius.card),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Tiêu đề nhóm nội dung.
class SettingsSectionTitle extends StatelessWidget {
  final String title;
  final IconData? icon;

  const SettingsSectionTitle({super.key, required this.title, this.icon});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: MateColors.pink),
            const SizedBox(width: 6),
          ],
          Text(
            title,
            style: const TextStyle(
              color: MateColors.plum,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

/// TextField theo style MATE.
class SettingsTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final int maxLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final bool enabled;
  final String? helperText;
  final IconData? prefixIcon;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;

  /// Hàm kiểm tra giá trị — trả về message lỗi hoặc null nếu hợp lệ.
  final String? Function(String?)? validator;

  const SettingsTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.maxLines = 1,
    this.maxLength,
    this.keyboardType,
    this.enabled = true,
    this.helperText,
    this.prefixIcon,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    // Dùng TextFormField (không phải TextField) vì cần `validator` để
    // validate trong Form. Nếu không có Form ancestor thì validator
    // không được gọi — vẫn render bình thường.
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      maxLength: maxLength,
      keyboardType: keyboardType,
      enabled: enabled,
      textCapitalization: textCapitalization,
      inputFormatters: inputFormatters,
      validator: validator,
      style: const TextStyle(
        color: MateColors.plum,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helperText,
        helperMaxLines: 2,
        prefixIcon: prefixIcon == null
            ? null
            : Icon(prefixIcon, size: 18, color: MateColors.rose),
        counterText: '',
        filled: true,
        fillColor: MateColors.fieldBg,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MateRadius.field),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MateRadius.field),
          borderSide: const BorderSide(color: MateColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MateRadius.field),
          borderSide: const BorderSide(color: MateColors.pink, width: 1.6),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MateRadius.field),
          borderSide: const BorderSide(color: MateColors.border),
        ),
        labelStyle: TextStyle(
          color: MateColors.rose.withAlpha(204),
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        hintStyle: TextStyle(
          color: MateColors.rose.withAlpha(128),
          fontSize: 13,
        ),
      ),
    );
  }
}

/// Nút hành động chính (gradient hồng).
class SettingsPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;

  const SettingsPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: enabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: MateColors.pinkDeep,
          foregroundColor: Colors.white,
          disabledBackgroundColor: MateColors.pink.withAlpha(102),
          disabledForegroundColor: Colors.white70,
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MateRadius.field),
          ),
          elevation: 0,
        ),
        child: loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: Colors.white,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18),
                    const SizedBox(width: 8),
                  ],
                  // Flexible ⇒ chữ dài sẽ xuống dòng thay vì tràn
                  // (RenderFlex overflow) khi nút hẹp.
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Nút phụ (nền trắng, viền hồng).
class SettingsSecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? foreground;
  final bool loading;

  const SettingsSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.foreground,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: (onPressed == null || loading) ? null : onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: foreground ?? MateColors.pinkDeep,
          side: BorderSide(
            color: foreground == MateColors.danger
                ? MateColors.danger.withAlpha(128)
                : MateColors.border,
          ),
          padding: const EdgeInsets.symmetric(vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MateRadius.field),
          ),
        ),
        child: loading
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: foreground ?? MateColors.pinkDeep,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Hàng thông tin chỉ đọc (label + giá trị).
class SettingsInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  final Widget? trailing;

  const SettingsInfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: MateColors.subtlePink,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 16, color: MateColors.pinkDeep),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: MateColors.rose.withAlpha(204),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    color: valueColor ?? MateColors.plum,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Trạng thái rỗng (chưa ghép đôi / chưa có dữ liệu).
class SettingsEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const SettingsEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                gradient: MateColors.heroGradient,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 38, color: MateColors.pinkDeep),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: MateColors.plum,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: MateColors.rose.withAlpha(217),
                fontSize: 13,
                height: 1.5,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: 20),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: action!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Avatar tròn hiển thị ảnh (URL Cloudinary hoặc ảnh local) hoặc chữ cái đầu.
///
/// [avatarUrl]  — URL ảnh trên mạng (Cloudinary). Null = không có.
/// [imageProvider] — provider cho ảnh LOCAL (đã chọn nhưng chưa upload).
///   Dùng để preview ngay khi user vừa chọn ảnh trong thư viện.
///   Ưu tiên hơn [avatarUrl] khi khác null.
class SettingsAvatar extends StatelessWidget {
  final String? avatarUrl;
  final ImageProvider? imageProvider;
  final String name;
  final double size;
  final VoidCallback? onTap;

  const SettingsAvatar({
    super.key,
    required this.avatarUrl,
    this.imageProvider,
    required this.name,
    this.size = 96,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isNotEmpty
        ? name.trim()[0].toUpperCase()
        : '?';

    // Ảnh local (đang chọn) được ưu tiên hơn URL cũ trên server.
    final localImage = imageProvider;
    final remoteImage = (avatarUrl?.isNotEmpty ?? false)
        ? NetworkImage(avatarUrl!)
        : null;
    final image = localImage ?? remoteImage;

    Widget avatar = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: MateColors.heroGradient,
        boxShadow: MateShadows.avatar,
      ),
      alignment: Alignment.center,
      child: image != null
          ? ClipOval(
              child: Image(
                image: image,
                fit: BoxFit.cover,
                width: size,
                height: size,
                // Ảnh lỗi (URL hỏng / ảnh local đã bị xoá) ⇒ fallback
                // về chữ cái đầu thay vì vỡ layout.
                errorBuilder: (context, error, stackTrace) => Container(
                  width: size,
                  height: size,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: MateColors.heroGradient,
                  ),
                  child: Text(
                    initial,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: size * 0.36,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            )
          : Text(
              initial,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.36,
                fontWeight: FontWeight.w800,
              ),
            ),
    );

    if (onTap != null) {
      avatar = GestureDetector(
        onTap: onTap,
        child: Stack(
          children: [
            avatar,
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: size * 0.34,
                height: size * 0.34,
                decoration: BoxDecoration(
                  color: MateColors.pinkDeep,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                ),
                child: Icon(
                  Icons.camera_alt_rounded,
                  size: size * 0.18,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return avatar;
  }
}

/// Hiển thị SnackBar theo style MATE.
void showSettingsSnack(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: isError ? MateColors.danger : MateColors.pink,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}
