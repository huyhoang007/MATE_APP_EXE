// =====================================================================
// Favorites Screen - Danh sách địa điểm yêu thích
// =====================================================================
//
// MỞ TỪ: Tab Hồ sơ → ⚙ Cài đặt hồ sơ → "Xem lưu yêu thích"
//
// Cho phép cặp đôi:
//   - Xem danh sách địa điểm đã lưu (realtime, 2 người cùng thấy)
//   - Lọc theo danh mục
//   - Sửa tên / địa chỉ / ghi chú cá nhân
//   - Xóa khỏi danh sách
// =====================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import '../../constants/mate_theme.dart';
import '../../services/auth_service.dart';
import '../../services/favorites_service.dart';

class FavoritesScreen extends StatefulWidget {
  /// Mã cặp đôi. Nếu null sẽ lấy từ [AuthService].
  final String? coupleId;

  const FavoritesScreen({super.key, this.coupleId});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  String _category = 'all';
  StreamSubscription<List<FavoritePlace>>? _sub;

  String get _coupleId =>
      widget.coupleId ?? AuthService.instance.coupleCode ?? '';

  List<String> _categoriesOf(List<FavoritePlace> list) {
    final set = <String>{};
    for (final f in list) {
      set.add(f.categoryId);
    }
    final out = set.toList()..sort();
    return out;
  }

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  /// Lắng nghe Firestore realtime + nạp cache local.
  void _subscribe() {
    final coupleId = _coupleId;
    if (coupleId.isEmpty) return;
    _sub = FavoritesService.instance
        .watchFavorites(coupleId)
        .listen((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final coupleId = _coupleId;

    if (coupleId.isEmpty) {
      return Scaffold(
        backgroundColor: const Color(0xFFFFEBF1),
        body: SafeArea(
          child: Column(
            children: [
              const _FavHeader(),
              Expanded(child: _message(
                icon: Icons.link_off_rounded,
                title: 'Chưa ghép đôi',
                subtitle:
                    'Kết nối phòng cặp đôi để lưu và xem yêu thích cùng nhau.',
              )),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFFFEBF1),
      body: SafeArea(
        child: Column(
          children: [
            const _FavHeader(),
            Expanded(
              child: ValueListenableBuilder<List<FavoritePlace>>(
                valueListenable: FavoritesService.instance.listenable,
                builder: (context, all, _) {
                  final list = _category == 'all'
                      ? all
                      : all.where((f) => f.categoryId == _category).toList();

                  if (all.isEmpty) {
                    return _message(
                      icon: Icons.favorite_border_rounded,
                      title: 'Chưa có yêu thích nào',
                      subtitle:
                          'Bấm "Lưu yêu thích" ở các địa điểm trong Tiện ích '
                          'hoặc trong Date Planner để lưu lại tại đây.',
                    );
                  }

                  return Column(
                    children: [
                      _CategoryFilter(
                        categories: _categoriesOf(all),
                        selected: _category,
                        onSelect: (v) => setState(() => _category = v),
                      ),
                      Expanded(
                        child: list.isEmpty
                            ? _message(
                                icon: Icons.filter_alt_off_rounded,
                                title: 'Không có mục nào',
                                subtitle:
                                    'Chưa có địa điểm nào trong danh mục này.',
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.fromLTRB(
                                    16, 4, 16, 24),
                                itemCount: list.length,
                                itemBuilder: (_, i) => Padding(
                                  padding:
                                      const EdgeInsets.only(bottom: 10),
                                  child: _FavoriteCard(
                                    fav: list[i],
                                    onDelete: () => _delete(list[i]),
                                    onEdit: () => _edit(list[i]),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _delete(FavoritePlace fav) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Xóa yêu thích?'),
        content: Text('"${fav.name}" sẽ bị xóa khỏi danh sách.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              'Xóa',
              style: TextStyle(color: Color(0xFFEF4444)),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await FavoritesService.instance.removeFavorite(_coupleId, fav.placeId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã xóa khỏi danh sách yêu thích 💔'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _edit(FavoritePlace fav) async {
    final nameCtrl = TextEditingController(text: fav.name);
    final addrCtrl = TextEditingController(text: fav.address);
    final noteCtrl = TextEditingController(text: fav.note);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Sửa yêu thích'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _field(nameCtrl, 'Tên địa điểm'),
              const SizedBox(height: 10),
              _field(addrCtrl, 'Địa chỉ'),
              const SizedBox(height: 10),
              _field(noteCtrl, 'Ghi chú của bạn', maxLines: 3),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Lưu',
              style: TextStyle(color: MateColors.pink),
            ),
          ),
        ],
      ),
    );

    final name = nameCtrl.text.trim();
    final address = addrCtrl.text.trim();
    final note = noteCtrl.text.trim();
    nameCtrl.dispose();
    addrCtrl.dispose();
    noteCtrl.dispose();

    if (saved != true) return;

    await FavoritesService.instance.updateFavorite(
      _coupleId,
      fav.copyWith(
        name: name.isEmpty ? fav.name : name,
        address: address,
        note: note,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã cập nhật yêu thích 💕'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label, {
    int maxLines = 1,
  }) {
    return TextField(
      controller: ctrl,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          color: MateColors.plum.withOpacity(0.7),
          fontSize: 13,
        ),
        filled: true,
        fillColor: MateColors.cream,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MateRadius.field),
          borderSide: const BorderSide(color: MateColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(MateRadius.field),
          borderSide: const BorderSide(color: MateColors.border),
        ),
      ),
    );
  }

  Widget _message({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: MateColors.rose),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: MateColors.plum,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: MateColors.plum.withOpacity(0.6),
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================================
// Header
// =====================================================================

class _FavHeader extends StatelessWidget {
  const _FavHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFC1D3), Color(0xFFFFEBF1)],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(8, 8, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: MateColors.plum,
                ),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withOpacity(0.7),
                  shape: const CircleBorder(),
                ),
              ),
              const SizedBox(width: 4),
              const Expanded(
                child: Text(
                  'Lưu yêu thích 💕',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: MateColors.plum,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              'Những địa điểm hai bạn đã lưu lại để lên kế hoạch',
              style: TextStyle(
                fontSize: 13,
                color: MateColors.plum.withOpacity(0.7),
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================================
// Filter theo danh mục
// =====================================================================

class _CategoryFilter extends StatelessWidget {
  final List<String> categories;
  final String selected;
  final ValueChanged<String> onSelect;

  const _CategoryFilter({
    required this.categories,
    required this.selected,
    required this.onSelect,
  });

  static const Map<String, String> _labels = {
    'eat': 'Ăn uống',
    'play': 'Đi chơi',
    'movie': 'Xem phim',
    'outdoor': 'Ngoài trời',
    'gift': 'Quà tặng',
  };

  static const Map<String, IconData> _icons = {
    'eat': Icons.restaurant_rounded,
    'play': Icons.attractions_rounded,
    'movie': Icons.movie_rounded,
    'outdoor': Icons.park_rounded,
    'gift': Icons.card_giftcard_rounded,
  };

  String _label(String id) => _labels[id] ?? id;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        children: [
          _chip('all', 'Tất cả', Icons.favorite_rounded),
          ...categories.map((c) => _chip(c, _label(c), _icons[c])),
        ],
      ),
    );
  }

  Widget _chip(String id, String label, IconData? icon) {
    final isSelected = selected == id;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () => onSelect(id),
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: isSelected ? MateColors.pink : Colors.white,
            borderRadius: BorderRadius.circular(MateRadius.pill),
            border: Border.all(
              color: isSelected ? MateColors.pink : MateColors.border,
              width: isSelected ? 1.4 : 1,
            ),
            boxShadow: isSelected ? MateShadows.cta : [],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 15,
                  color: isSelected ? Colors.white : MateColors.rose,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? Colors.white : MateColors.plum,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// Card 1 mục yêu thích
// =====================================================================

class _FavoriteCard extends StatelessWidget {
  final FavoritePlace fav;
  final VoidCallback onDelete;
  final VoidCallback onEdit;

  const _FavoriteCard({
    required this.fav,
    required this.onDelete,
    required this.onEdit,
  });

  static const Map<String, String> _catLabels = {
    'eat': 'Ăn uống',
    'play': 'Đi chơi',
    'movie': 'Xem phim',
    'outdoor': 'Ngoài trời',
    'gift': 'Quà tặng',
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(MateRadius.card),
        border: Border.all(color: MateColors.border),
        boxShadow: MateShadows.soft,
      ),
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 56,
              height: 56,
              child: fav.imageUrl != null
                  ? Image.network(
                      fav.imageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _fallbackThumb(),
                    )
                  : Image.asset(
                      fav.imageAsset,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _fallbackThumb(),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        fav.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: MateColors.plum,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.favorite_rounded,
                      color: MateColors.pink,
                      size: 16,
                    ),
                  ],
                ),
                if (fav.address.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        color: MateColors.rose,
                        size: 13,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          fav.address,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: MateColors.plum.withOpacity(0.65),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _tag(_catLabels[fav.categoryId] ?? fav.categoryId),
                    if (fav.priceText.isNotEmpty) _tag(fav.priceText),
                  ],
                ),
                if (fav.note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.sticky_note_2_outlined,
                        color: MateColors.rose,
                        size: 13,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          fav.note,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontStyle: FontStyle.italic,
                            color: MateColors.plum.withOpacity(0.75),
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onEdit,
                        icon: const Icon(Icons.edit_outlined, size: 15),
                        label: const Text('Sửa'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: MateColors.pink,
                          side: const BorderSide(
                            color: MateColors.pink,
                            width: 1.3,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(MateRadius.pill),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onDelete,
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 15,
                        ),
                        label: const Text('Xóa'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFEF4444),
                          side: const BorderSide(
                            color: Color(0xFFFECACA),
                            width: 1.3,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(MateRadius.pill),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _fallbackThumb() {
    return Container(
      color: MateColors.subtlePink,
      alignment: Alignment.center,
      child: const Icon(
        Icons.place_rounded,
        color: MateColors.pink,
        size: 24,
      ),
    );
  }

  Widget _tag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: MateColors.subtlePink,
        borderRadius: BorderRadius.circular(MateRadius.pill),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: MateColors.rose,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
