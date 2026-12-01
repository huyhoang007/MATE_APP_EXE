// ChatSheet
//
// Bottom sheet dung chung cho Chat Tab.
// Bo go trang, keo duoc, dung chung cho menu / attach / sticker / emoji.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/mate_theme.dart';

/// Khung bottom sheet trang, bo go 24, co "grip" va nut dong.
class ChatSheet extends StatelessWidget {
  final String title;
  final List<Widget> children;

  /// Ty le chieu cao toi da so voi man hinh.
  final double maxHeightRatio;

  const ChatSheet({
    super.key,
    required this.title,
    required this.children,
    this.maxHeightRatio = 0.5,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * maxHeightRatio,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: MateShadows.soft,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Grip.
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: MateColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Row(
                children: [
                  Text(
                    title,
                    style: GoogleFonts.beVietnamPro(
                      color: MateColors.plum,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: const Icon(
                      Icons.close_rounded,
                      color: MateColors.rose,
                      size: 22,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mot dong lua chon trong bottom sheet.
class ChatOptionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Lau mau do (dung cho hanh dong phuy huy / xoa).
  final bool isDanger;

  const ChatOptionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.isDanger = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = isDanger ? MateColors.danger : MateColors.plum;
    final accent = isDanger ? MateColors.danger : MateColors.pink;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: accent.withAlpha(26),
                borderRadius: BorderRadius.circular(11),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 20, color: accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: MateColors.rose.withAlpha(140),
              size: 22,
            ),
          ],
        ),
      ),
    );
  }
}
