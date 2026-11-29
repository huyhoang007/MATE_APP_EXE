import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../constants/mate_theme.dart';
import '../../models/couple_model.dart';
import '../../models/pet_visual.dart';
import '../../services/inventory_service.dart';
import '../../services/pet_service.dart';
import '../../widgets/mate_cloud.dart';
import '../../widgets/pet_character.dart';

/// ============================================================
/// PetTab - Tab 2: Nhà của Pet
///
/// Kết nối realtime với Firestore qua PetService:
///   - Đọc pet state từ couples/{coupleId}.pet
///   - feedPet / playWithPet / usePetItem dùng transaction (atomic).
///   - Nhân vật hiển thị bằng video asset theo trạng thái (PetCharacter).
///
/// Vật phẩm Pet:
///   - Đọc từ couples/{coupleId}/inventory với category == 'pet'.
///   - Vật phẩm `inUse == true` đang được áp dụng cho pet.
/// ============================================================

class PetTab extends StatefulWidget {
  final String coupleId;
  final String currentUserId;
  final CoupleData? coupleData;

  const PetTab({
    super.key,
    required this.coupleId,
    required this.currentUserId,
    this.coupleData,
  });

  @override
  State<PetTab> createState() => _PetTabState();
}

class _PetTabState extends State<PetTab> {
  bool _isFeeding = false;
  bool _isPlaying = false;
  bool _isUsingItem = false;

  /// Hành động tạm thời đang chạy.
  PetAction _action = PetAction.none;

  /// Token tăng mỗi lần trigger để phát lại cùng hành động.
  int _actionToken = 0;

  final _characterKey = GlobalKey<PetCharacterViewState>();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: MateColors.bgGradient),
      child: Stack(
        children: [
          const Positioned(left: -40, top: 100, child: MateCloud(size: 140)),
          const Positioned(right: -50, top: 350, child: MateCloud(size: 120)),
          const Positioned(left: -30, bottom: 150, child: MateCloud(size: 150)),

          SafeArea(
            child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('couples')
                  .doc(widget.coupleId)
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(color: MateColors.pink),
                  );
                }

                final data = snap.data!.data() ?? {};
                final pet =
                    PetState.fromMap(data['pet'] as Map<String, dynamic>?);

                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                  child: Column(
                    children: [
                      _buildPetHeader(pet),
                      const SizedBox(height: 16),
                      _buildPetAvatar(pet),
                      const SizedBox(height: 20),
                      _buildStatsGrid(pet),
                      const SizedBox(height: 16),
                      _buildActionButtons(pet),
                      const SizedBox(height: 16),
                      _buildPetInfo(pet),
                      const SizedBox(height: 16),
                      _buildPetItems(),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // Header
  // ------------------------------------------------------------

  Widget _buildPetHeader(PetState pet) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: MateColors.cardBg,
        borderRadius: BorderRadius.circular(MateRadius.cardLg),
        border: Border.all(color: MateColors.border, width: 1.2),
        boxShadow: MateShadows.soft,
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: MateColors.heroGradient,
            ),
            child: const Center(
              child: Text('🦌', style: TextStyle(fontSize: 22)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pet.name,
                  style: GoogleFonts.beVietnamPro(
                    color: MateColors.plum,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'Level ${pet.level} • EXP: ${pet.exp}/100',
                  style: const TextStyle(
                    color: MateColors.rose,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _rename,
            icon: const Icon(Icons.edit_rounded),
            color: MateColors.pink,
            tooltip: 'Đổi tên',
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // Avatar — nhân vật hươu cao cổ theo trạng thái
  // ------------------------------------------------------------

  Widget _buildPetAvatar(PetState pet) {
    final baseState = PetVisuals.fromStats(
      hunger: pet.hunger,
      happiness: pet.effectiveHappiness,
    );

    return Column(
      children: [
        PetCharacterView(
          key: _characterKey,
          baseState: baseState,
          action: _action,
          actionToken: _actionToken,
          size: 160,
        ),
        const SizedBox(height: 8),
        // Nhãn trạng thái hiện tại.
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(230),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: MateColors.border),
          ),
          child: Text(
            PetVisuals.label(
              _action != PetAction.none
                  ? PetVisuals.fromAction(_action)
                  : baseState,
            ),
            style: const TextStyle(
              color: MateColors.plum,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------
  // Stats
  // ------------------------------------------------------------

  Widget _buildStatsGrid(PetState pet) {
    return Row(
      children: [
        Expanded(
          child: _statCard(
            '🍖 Hunger',
            pet.hunger,
            pet.hunger >= 0.5 ? MateColors.online : MateColors.rose,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _statCard(
            '😊 Happiness',
            pet.effectiveHappiness,
            pet.effectiveHappiness >= 0.5 ? MateColors.pink : MateColors.rose,
          ),
        ),
      ],
    );
  }

  Widget _statCard(String label, double value, Color barColor) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MateColors.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: MateColors.border, width: 1),
        boxShadow: MateShadows.soft,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: MateColors.plum,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: value.clamp(0.0, 1.0),
              backgroundColor: MateColors.fieldBg,
              valueColor: AlwaysStoppedAnimation(barColor),
              minHeight: 10,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${(value * 100).round()}%',
            style: TextStyle(
              color: barColor,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // Action buttons
  // ------------------------------------------------------------

  Widget _buildActionButtons(PetState pet) {
    final busy = _isFeeding || _isPlaying;
    return Row(
      children: [
        Expanded(
          child: _actionButton(
            icon: Icons.restaurant_rounded,
            label: 'Cho ăn',
            isLoading: _isFeeding,
            enabled: !busy,
            onTap: () => _feed(pet),
            gradient: MateColors.primaryGradient,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _actionButton(
            icon: Icons.sports_esports_rounded,
            label: 'Chơi cùng',
            isLoading: _isPlaying,
            enabled: !busy,
            onTap: () => _play(pet),
            gradient: MateColors.heroGradient,
          ),
        ),
      ],
    );
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    required bool isLoading,
    required bool enabled,
    required VoidCallback onTap,
    required Gradient gradient,
  }) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: AnimatedOpacity(
        opacity: enabled ? 1.0 : 0.6,
        duration: const Duration(milliseconds: 200),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(16),
            boxShadow: MateShadows.cta,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isLoading)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              else
                Icon(icon, color: Colors.white, size: 22),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------
  // Info
  // ------------------------------------------------------------

  Widget _buildPetInfo(PetState pet) {
    final lastFedStr = pet.lastFed != null
        ? '${pet.lastFed!.hour.toString().padLeft(2, '0')}:${pet.lastFed!.minute.toString().padLeft(2, '0')} - ${pet.lastFed!.day}/${pet.lastFed!.month}'
        : 'Chưa bao giờ';
    final lastPlayedStr = pet.lastPlayed != null
        ? '${pet.lastPlayed!.hour.toString().padLeft(2, '0')}:${pet.lastPlayed!.minute.toString().padLeft(2, '0')} - ${pet.lastPlayed!.day}/${pet.lastPlayed!.month}'
        : 'Chưa bao giờ';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: MateColors.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: MateColors.border, width: 1),
        boxShadow: MateShadows.soft,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Thông tin Pet',
            style: GoogleFonts.beVietnamPro(
              color: MateColors.plum,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          _infoRow('🍽️ Ăn lần cuối', lastFedStr),
          _infoRow('🎮 Chơi lần cuối', lastPlayedStr),
          _infoRow('⭐ Level', 'Lv. ${pet.level}'),
          _infoRow('✨ EXP', '${pet.exp}/100'),
          if (pet.bonusHappiness > 0)
            _infoRow('🎁 Bonus vật phẩm',
                '+${(pet.bonusHappiness * 100).round()}% vui vẻ'),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(
              color: MateColors.rose,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: const TextStyle(
              color: MateColors.plum,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // Vật phẩm Pet (inventory category == 'pet')
  // ------------------------------------------------------------

  Widget _buildPetItems() {
    return StreamBuilder<List<InventoryItem>>(
      stream: InventoryService.instance.watchPetItems(widget.coupleId),
      builder: (context, snap) {
        final items = snap.data ?? [];
        final active = items.where((i) => i.inUse).toList();

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: MateColors.cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: MateColors.border, width: 1),
            boxShadow: MateShadows.soft,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('🎁', style: TextStyle(fontSize: 15)),
                  const SizedBox(width: 6),
                  Text(
                    'Vật phẩm Pet',
                    style: GoogleFonts.beVietnamPro(
                      color: MateColors.plum,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  if (active.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: MateColors.pink.withAlpha(31),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${active.length} đang dùng',
                        style: const TextStyle(
                          color: MateColors.pinkDeep,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Chưa có vật phẩm Pet nào. Mua ở Cửa hàng nhé!',
                    style: TextStyle(color: MateColors.rose, fontSize: 12.5),
                  ),
                )
              else
                ...items.map((item) => _buildPetItemTile(item)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPetItemTile(InventoryItem item) {
    final isActive = item.inUse;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isActive ? MateColors.subtlePink : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isActive ? MateColors.pink : MateColors.border,
            width: isActive ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: MateColors.border),
              ),
              alignment: Alignment.center,
              child: Text(
                _iconForItem(item),
                style: const TextStyle(fontSize: 18),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.name,
                          style: const TextStyle(
                            color: MateColors.plum,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (isActive) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.check_circle_rounded,
                            size: 14, color: MateColors.pink),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _effectLabel(item.itemId),
                    style: const TextStyle(
                      color: MateColors.rose,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _itemActionButton(item),
          ],
        ),
      ),
    );
  }

  Widget _itemActionButton(InventoryItem item) {
    final isActive = item.inUse;

    if (isActive) {
      // Vật phẩm đang dùng → nút "Bỏ dùng".
      return OutlinedButton(
        onPressed: _isUsingItem
            ? null
            : () => _unequipItem(item),
        style: OutlinedButton.styleFrom(
          foregroundColor: MateColors.rose,
          side: const BorderSide(color: MateColors.rose, width: 1.2),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MateRadius.pill),
          ),
        ),
        child: const Text(
          'Bỏ dùng',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
        ),
      );
    }

    return OutlinedButton(
      onPressed: _isUsingItem ? null : () => _useItem(item),
      style: OutlinedButton.styleFrom(
        foregroundColor: MateColors.pink,
        side: const BorderSide(color: MateColors.pink, width: 1.2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MateRadius.pill),
        ),
      ),
      child: const Text(
        'Dùng',
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
      ),
    );
  }

  static String _iconForItem(InventoryItem item) {
    switch (item.icon) {
      case 'pets':
        return '🎩';
      case 'notifications_active':
        return '🔔';
      case 'local_cafe':
        return '🍼';
      default:
        return '✨';
    }
  }

  static String _effectLabel(String itemId) {
    switch (itemId) {
      case 'item_hat_pink':
        return '+20% điểm vui vẻ (2 giờ)';
      case 'item_bell_gold':
        return '+25% điểm vui vẻ (2 giờ)';
      case 'item_milk_bottle':
        return 'Hồi 100% độ no + EXP';
      default:
        return 'Vật phẩm cho Pet';
    }
  }

  // ------------------------------------------------------------
  // Actions
  // ------------------------------------------------------------

  void _triggerAction(PetAction action) {
    setState(() {
      _action = action;
      _actionToken++;
    });
  }

  Future<void> _feed(PetState pet) async {
    if (_isFeeding || _isPlaying) return;
    setState(() => _isFeeding = true);
    try {
      final result = await PetService.instance.feedPet(widget.coupleId);
      _characterKey.currentState?.bounce();
      _triggerAction(PetAction.happy);
      _showResult(result);
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _isFeeding = false);
    }
  }

  Future<void> _play(PetState pet) async {
    if (_isFeeding || _isPlaying) return;
    setState(() => _isPlaying = true);
    try {
      final result = await PetService.instance.playWithPet(widget.coupleId);
      _characterKey.currentState?.bounce();
      _triggerAction(PetAction.happy);
      _showResult(result);
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _isPlaying = false);
    }
  }

  Future<void> _useItem(InventoryItem item) async {
    if (_isUsingItem) return;
    setState(() => _isUsingItem = true);
    try {
      final result = await PetService.instance.usePetItem(
        widget.coupleId,
        inventoryDocId: item.id,
        itemId: item.itemId,
      );
      _characterKey.currentState?.bounce();
      _triggerAction(result.leveledUp ? PetAction.surprised : PetAction.happy);
      _showResult(result);
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _isUsingItem = false);
    }
  }

  Future<void> _unequipItem(InventoryItem item) async {
    if (_isUsingItem) return;
    setState(() => _isUsingItem = true);
    try {
      await PetService.instance.unequipPetItem(
        widget.coupleId,
        inventoryDocId: item.id,
      );
      await PetService.instance.clearItemBonus(widget.coupleId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Đã bỏ dùng "${item.name}".'),
            backgroundColor: MateColors.rose,
          ),
        );
      }
    } catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _isUsingItem = false);
    }
  }

  void _showResult(PetResult result) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: result.leveledUp ? MateColors.pinkDeep : MateColors.pink,
      ),
    );
  }

  void _showError(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(e.toString()),
        backgroundColor: MateColors.danger,
      ),
    );
  }

  Future<void> _rename() async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Đổi tên Pet',
          style: GoogleFonts.beVietnamPro(
            fontWeight: FontWeight.w800,
            color: MateColors.plum,
          ),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 20,
          decoration: InputDecoration(
            hintText: 'Nhập tên mới...',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              if (ctrl.text.trim().isNotEmpty) {
                Navigator.pop(ctx, ctrl.text.trim());
              }
            },
            child: const Text('Đổi tên'),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty) {
      try {
        await PetService.instance.renamePet(widget.coupleId, result);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✨ Pet đã được đổi tên thành "$result"!'),
              backgroundColor: MateColors.pink,
            ),
          );
        }
      } catch (e) {
        _showError(e);
      }
    }
    ctrl.dispose();
  }
}
