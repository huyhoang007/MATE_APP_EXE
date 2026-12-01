// ============================================================
// SheetCloseButton - Nut X dong chuan cho cac bottom sheet.
//
// VAN DE GIUP LAI:
//   Truoc day moi sheet tu viet IconButton + Align(centerRight)
//   voi padding 0 => nut X "dinh" sat mep phai cua popup, tach
//   xa khoi tieu de, nhin rat rong.
//   Nut naygom dung 1 kieu, co vien nho + khoang cach hop ly.
//
// DUNG:
//   Stack(
//     children: [
//       Center(child: title),
//       const Positioned(right: 12, top: 0, bottom: 0, child: SheetCloseButton()),
//     ],
//   )
// ============================================================

import 'package:flutter/material.dart';

import '../constants/mate_theme.dart';

class SheetCloseButton extends StatelessWidget {
  /// Kich thuoc icon X (mac dinh 20).
  final double iconSize;

  /// Callback khi nhan. Mac dinh: dong sheet hien tai.
  final VoidCallback? onPressed;

  const SheetCloseButton({
    super.key,
    this.iconSize = 20,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Đóng',
      child: Material(
        color: Colors.white.withValues(alpha: 0.72),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed ?? () => Navigator.of(context).maybePop(),
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(
              Icons.close_rounded,
              size: iconSize,
              color: MateColors.plum,
            ),
          ),
        ),
      ),
    );
  }
}
