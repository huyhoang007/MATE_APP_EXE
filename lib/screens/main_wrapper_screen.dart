import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../constants/mate_theme.dart';
import '../models/couple_model.dart';
import '../services/notification_service.dart';
import 'tabs/map_tab.dart';
import 'tabs/pet_tab.dart';
import 'tabs/memories_tab.dart';
import 'tabs/chat_tab.dart';
import 'tabs/profile_tab.dart';

/// ============================================================
/// MainWrapperScreen - App Shell chính của MATE
///
/// Nhận:
///   - coupleId: ID document Firestore (vd: "ABC123")
///   - currentUserId: ID thiết bị của user hiện tại
///
/// - Responsive: max-width 430px, canh giữa trên web/desktop.
/// - 5 tab: Bản đồ / Pet / Khoảnh khắc / Nhắn tin / Hồ sơ.
/// ============================================================

class MainWrapperScreen extends StatefulWidget {
  final String coupleId;
  final String currentUserId;

  const MainWrapperScreen({
    super.key,
    required this.coupleId,
    required this.currentUserId,
  });

  @override
  State<MainWrapperScreen> createState() => _MainWrapperScreenState();
}

class _MainWrapperScreenState extends State<MainWrapperScreen> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    // Khởi tạo NotificationService stream cho couple này.
    NotificationService.instance.init(widget.coupleId);
    _coupleStream = _buildStream();
  }

  /// Stream Firestore của document cặp đôi.
  ///
  /// Được tạo 1 lần trong [initState] (không tạo trong `build`) để tránh
  /// subscribe/unsubscribe liên tục mỗi lần rebuild.
  late Stream<DocumentSnapshot<Map<String, dynamic>>> _coupleStream;

  Stream<DocumentSnapshot<Map<String, dynamic>>> _buildStream() {
    return FirebaseFirestore.instance
        .collection('couples')
        .doc(widget.coupleId)
        .snapshots();
  }

  /// Tạo lại stream (dùng khi người dùng bấm "Thử lại").
  void _reload() {
    setState(() {
      _coupleStream = _buildStream();
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _coupleStream,
      builder: (context, snap) {
        // [LỖI LOADING VÔ HẠN] `snap.hasData` là false cả khi stream đang
        // loading LẪN khi xảy ra lỗi (VD: mất phiên đăng nhập → Firestore
        // trả về permission-denied). Nếu chỉ kiểm tra `hasData` thì app
        // sẽ kẹt ở CircularProgressIndicator vĩnh viễn.
        //
        // → Phân biệt rõ 3 trạng thái: loading / lỗi / có dữ liệu.
        if (snap.hasError) {
          return _CoupleLoadErrorScreen(error: snap.error, onRetry: _reload);
        }

        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final coupleDoc = snap.data;
        if (coupleDoc == null || !coupleDoc.exists) {
          return _CoupleLoadErrorScreen(error: null, onRetry: _reload);
        }

        // [BUG-1] Cast Timestamp an toàn — không dùng dynamic.toDate() rủi ro.
        // daysTogether được tính trong CoupleData.daysLoved, không cần tính lại ở đây.
        final coupleData = CoupleData.fromDoc(
          coupleDoc,
          currentUid: widget.currentUserId,
        );

        final tabs = <Widget>[
          MapTab(
            coupleId: widget.coupleId,
            currentUserId: widget.currentUserId,
            coupleData: coupleData,
            // Tien ich "Khoanh khac" tren Map se goi callback nay de
            // chuyen sang Tab 3 (index 2) qua cung co che setState(_index).
            onChangeTab: (i) {
              if (!mounted) return;
              setState(() => _index = i);
            },
          ),
          PetTab(
            coupleId: widget.coupleId,
            currentUserId: widget.currentUserId,
            coupleData: coupleData,
          ),
          MemoriesTab(
            coupleId: widget.coupleId,
            currentUserId: widget.currentUserId,
            coupleData: coupleData,
          ),
          // Tab 4 (Nhắn tin): khi được chọn, Bottom Navigation sẽ
          // được ẩn hoàn toàn để Message Input Bar chiếm vị trí đó.
          // Nhấn Back (trên Header hoặc Android system back) sẽ
          // quay về Tab 1 – Bản đồ.
          ChatTab(
            coupleId: widget.coupleId,
            currentUserId: widget.currentUserId,
            coupleData: coupleData,
            onBack: () {
              if (!mounted) return;
              setState(() => _index = 0);
            },
          ),
          // Tab 5: Hồ sơ cặp đôi — truyền cùng dữ liệu với MapTab/MemoriesTab
          // để hiển thị 2 avatar, thống kê và dòng thời gian thực tế.
          ProfileTab(
            coupleId: widget.coupleId,
            currentUserId: widget.currentUserId,
            coupleData: coupleData,
          ),
        ];

        // Ẩn Bottom Navigation khi đang ở Tab Nhắn tin (index == 3).
        final bool showDock = _index != 3;

        // MobileFrame đã bọc ở MaterialApp.builder (main.dart), nên ở đây
        // chỉ cần Scaffold thường — mọi tab và mọi route push (Games, ...)
        // đều nằm trong cùng khung mobile 430px.
        return Scaffold(
          backgroundColor: const Color(0xFFFCE4EC),
          extendBody: true,
          body: IndexedStack(index: _index, children: tabs),
          // Truyền null khi ở tab Chat để Scaffold không render dock,
          // đồng thời tự động dồn body lên tận đáy (vẫn giữ
          // resizeToAvoidBottomInset mặc định = true).
          bottomNavigationBar: showDock
              ? _FloatingDock(
                  currentIndex: _index,
                  onTap: (i) => setState(() => _index = i),
                )
              : null,
        );
      },
    );
  }
}

/// =============================================================
/// _CoupleLoadErrorScreen - Hiển thị khi không tải được dữ liệu cặp đôi.
///
/// Quan trọng: thay vì kẹt ở CircularProgressIndicator vô hạn, màn hình
/// này cho user biết có lỗi và có nút "Thử lại".
/// =============================================================
class _CoupleLoadErrorScreen extends StatelessWidget {
  final Object? error;
  final VoidCallback? onRetry;

  const _CoupleLoadErrorScreen({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final msg = error == null
        ? 'Không tìm thấy dữ liệu cặp đôi.'
        : 'Không tải được dữ liệu cặp đôi. Vui lòng kiểm tra kết nối mạng.';

    return Scaffold(
      backgroundColor: const Color(0xFFFCE4EC),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.cloud_off_rounded, color: MateColors.pink, size: 52),
              const SizedBox(height: 14),
              const Text(
                'Chưa tải được dữ liệu',
                style: TextStyle(
                  color: MateColors.plum,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                msg,
                textAlign: TextAlign.center,
                style: const TextStyle(color: MateColors.rose, fontSize: 13.5),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: MateColors.pink,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 22),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(MateRadius.pill),
                    ),
                  ),
                  label: const Text(
                    'Thử lại',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}


// =============================================================
// Floating Dock — 5 icon bottom nav
// =============================================================

class _FloatingDock extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  const _FloatingDock({required this.currentIndex, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Container(
          height: 68,
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(245), // ~96%
            borderRadius: BorderRadius.circular(MateRadius.dock),
            border: Border.all(color: MateColors.border, width: 1.5),
            boxShadow: MateShadows.dock,
          ),
          child: Row(
            children: [
              _DockItem(
                icon: Icons.explore_outlined,
                selectedIcon: Icons.explore,
                label: 'Bản đồ',
                selected: currentIndex == 0,
                onTap: () => onTap(0),
              ),
              _DockItem(
                icon: Icons.pets_outlined,
                selectedIcon: Icons.pets,
                label: 'Pet',
                selected: currentIndex == 1,
                onTap: () => onTap(1),
              ),
              _DockItem(
                icon: Icons.camera_alt_outlined,
                selectedIcon: Icons.camera_alt,
                label: 'Khoảnh khắc',
                selected: currentIndex == 2,
                onTap: () => onTap(2),
              ),
              _DockItem(
                icon: Icons.chat_bubble_outline,
                selectedIcon: Icons.chat_bubble,
                label: 'Nhắn tin',
                selected: currentIndex == 3,
                onTap: () => onTap(3),
              ),
              _DockItem(
                icon: Icons.person_outline,
                selectedIcon: Icons.person,
                label: 'Hồ sơ',
                selected: currentIndex == 4,
                onTap: () => onTap(4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _DockItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
          margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: BoxDecoration(
            gradient: selected ? MateColors.primaryGradient : null,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? selectedIcon : icon,
                color: selected ? Colors.white : MateColors.rose,
                size: 22,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.white : MateColors.rose,
                  fontSize: 9,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
