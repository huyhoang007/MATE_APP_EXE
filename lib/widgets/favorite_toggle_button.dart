// =====================================================================
// FavoriteToggleButton - Nút "Lưu yêu thích" có trạng thái thật
// =====================================================================
//
// TRƯỚC ĐÂY:
//   Nút "Lưu yêu thích" chỉ hiện SnackBar "Đã lưu vào danh sách yêu
//   thích 💕" — bấm xong không có gì thay đổi, icon vẫn là outline,
//   chữ vẫn mảnh → user không biết đã lưu chưa.
//
// SAU NÀY:
//   - Widget này tự theo dõi trạng thái (đã lưu / chưa lưu).
//   - Khi đã lưu: icon đổi sang `favorite_rounded` (đỏ đậm), chữ
//     in đậm (w900), nền nút đổi màu hồng đậm → nổi bật "focus".
//   - Bấm lần 2 sẽ BỎ lưu (toggle).
//   - Dùng chung cho cả Date Planner và Affiliate nên UI đồng nhất.
//
// LƯU Ý:
//   `coupleId` lấy từ AuthService nếu không truyền. Nếu chưa ghép đôi
//   thì nút bị disable và hiện tooltip "Cần ghép đôi để lưu yêu thích".
// =====================================================================

import 'package:flutter/material.dart';
import '../../constants/mate_theme.dart';
import '../../services/auth_service.dart';
import '../../services/favorites_service.dart';

class FavoriteToggleButton extends StatefulWidget {
  /// Id của địa điểm (trong collection `places` hoặc id nội bộ).
  final String placeId;

  final String name;
  final String address;
  final String categoryId;
  final String area;
  final String imageAsset;
  final String? imageUrl;
  final String priceText;

  /// Mã cặp đôi. Nếu null sẽ lấy từ [AuthService].
  final String? coupleId;

  /// Hiển thị dạng icon tròn (nhỏ) thay vì nút rộng.
  final bool compact;

  /// Nhãn khi chưa lưu.
  final String label;

  /// Nhãn khi đã lưu.
  final String activeLabel;

  const FavoriteToggleButton({
    super.key,
    required this.placeId,
    required this.name,
    this.address = '',
    this.categoryId = 'eat',
    this.area = '',
    this.imageAsset = 'assets/images/affiliate/eat.jpg',
    this.imageUrl,
    this.priceText = '',
    this.coupleId,
    this.compact = false,
    this.label = 'Lưu yêu thích',
    this.activeLabel = 'Đã lưu yêu thích',
  });

  @override
  State<FavoriteToggleButton> createState() => _FavoriteToggleButtonState();
}

class _FavoriteToggleButtonState extends State<FavoriteToggleButton> {
  bool _busy = false;

  String get _coupleId =>
      widget.coupleId ?? AuthService.instance.coupleCode ?? '';

  @override
  void initState() {
    super.initState();
    _syncState();
  }

  @override
  void didUpdateWidget(covariant FavoriteToggleButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.placeId != widget.placeId ||
        oldWidget.coupleId != widget.coupleId) {
      _syncState();
    }
  }

  /// Đọc trạng thái hiện tại từ Firestore (1 lần khi mở).
  Future<void> _syncState() async {
    if (_coupleId.isEmpty) return;
    await FavoritesService.instance.isFavorite(_coupleId, widget.placeId);
  }

  Future<void> _toggle() async {
    if (_busy) return;
    final coupleId = _coupleId;
    if (coupleId.isEmpty) {
      _toast('Cần ghép đôi để lưu yêu thích 💕', error: true);
      return;
    }

    setState(() => _busy = true);

    final fav = FavoritePlace.fromRaw(
      placeId: widget.placeId,
      name: widget.name,
      address: widget.address,
      categoryId: widget.categoryId,
      area: widget.area,
      imageAsset: widget.imageAsset,
      imageUrl: widget.imageUrl,
      priceText: widget.priceText,
    );

    final now = await FavoritesService.instance.toggleFavorite(coupleId, fav);
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(now
        ? 'Đã lưu vào danh sách yêu thích 💕'
        : 'Đã bỏ lưu khỏi danh sách yêu thích');
  }

  void _toast(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(seconds: 2),
          backgroundColor: error ? MateColors.rose : null,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    // Lắng nghe state chung → nhiều nút (list + detail) luôn khớp nhau.
    return ValueListenableBuilder<List<FavoritePlace>>(
      valueListenable: FavoritesService.instance.listenable,
      builder: (context, favs, _) {
        final active = favs.any((f) => f.placeId == widget.placeId);
        return _buildButton(context, active);
      },
    );
  }

  Widget _buildButton(BuildContext context, bool active) {
    // Bản icon tròn (dùng ở góc thumbnail / hero).
    if (widget.compact) {
      return Tooltip(
        message: active ? widget.activeLabel : widget.label,
        child: Material(
          color: active ? MateColors.pink : Colors.white.withOpacity(0.85),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _toggle,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 38,
              height: 38,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Icon(
                  active
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  key: ValueKey(active),
                  size: 20,
                  color: active ? Colors.white : MateColors.pink,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Bản nút rộng (như hiện tại ở màn chi tiết).
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: _busy ? null : _toggle,
        icon: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Icon(
            active
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            key: ValueKey(active),
            size: 18,
            color: active ? Colors.white : MateColors.pink,
          ),
        ),
        label: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Text(
            active ? widget.activeLabel : widget.label,
            key: ValueKey(active),
            style: TextStyle(
              fontSize: 13.5,
              // ĐÃ LƯU → in đậm hơn (w900) để nổi bật "focus".
              fontWeight: active ? FontWeight.w900 : FontWeight.w800,
            ),
          ),
        ),
        style: OutlinedButton.styleFrom(
          // ĐÃ LƯU → nền hồng đậm + chữ trắng (nổi bật).
          foregroundColor: active ? Colors.white : MateColors.pink,
          backgroundColor: active ? MateColors.pink : Colors.transparent,
          side: BorderSide(
            color: MateColors.pink,
            width: active ? 2 : 1.5,
          ),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MateRadius.pill),
          ),
        ),
      ),
    );
  }
}
