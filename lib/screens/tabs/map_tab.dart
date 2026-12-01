import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../models/couple_model.dart';
import '../../services/daily_challenge_service.dart';
import '../games/games_list_screen.dart';
import '../utilities/utilities_home_screen.dart';
import '../utilities/utilities_screens.dart';
import '../../services/notification_service.dart';
import '../../services/map_preferences_service.dart';
import '../../widgets/notification_center_sheet.dart';
import '../../widgets/map_settings_sheet.dart';

// ============================================================
// MapTab — Tab 1: Bản đồ thời gian thực
//
// Luồng dữ liệu:
//   1. initState → _determinePosition() lấy GPS + đẩy lên Firestore
//      members.{uid}.location.
//   2. CoupleData (truyền từ MainWrapper qua StreamBuilder Firestore)
//      mang vị trí 2 người → vẽ marker.
//   3. MapPreferencesService quản lý các toggle hiển thị — persist
//      SharedPreferences. Bản đồ luôn dùng style sáng.
//   4. DailyChallengeService kiểm tra xem hôm nay đã làm nhiệm vụ
//      chưa trước khi ghi Firestore.
//
// Fix so với phiên bản cũ:
//   - [BUG-1] cast Timestamp an toàn trong MainWrapperScreen (đã sửa đó).
//   - [BUG-2] avatar marker: guard name.isEmpty → hiện '?' thay vì crash.
//   - [BUG-3] nhiệm vụ hằng ngày: guard chống spam via DailyChallengeService.
//   - [BUG-4] _mapController.move() chờ onMapReady callback.
//   - [BUG-5] user2 vô vị trí giả: ẩn marker khi loc chưa valid.
//   - [BUG-6] tính khoảng cách 1 nguồn duy nhất (GeoLocation.distanceKmTo).
//   - [BUG-7] bỏ ensureSeeded() dư thừa trong initState.
//   - [BUG-8] DraggableScrollableSheet thêm snap.
//   - [BUG-9] FAB dùng DraggableScrollableController để tránh bị sheet che.
//   - [QA-1]  withOpacity → withAlpha/withValues.
// ============================================================

class MapTab extends StatefulWidget {
  final String coupleId;
  final String currentUserId;
  final CoupleData? coupleData;
  /// Callback yêu cầu MainWrapper chuyển sang tab có index tương ứng.
  final ValueChanged<int>? onChangeTab;

  const MapTab({
    super.key,
    required this.coupleId,
    required this.currentUserId,
    required this.coupleData,
    this.onChangeTab,
  });

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  final MapController _mapController = MapController();
  /// Controller để theo dõi vị trí sheet → FAB di chuyển theo.
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  LatLng _myLocation = const LatLng(10.8231, 106.6297); // TP.HCM fallback

  // Trạng thái quyền / dịch vụ — dùng cho Map Settings Sheet.
  LocationPermission _locationPermission = LocationPermission.denied;
  bool _locationServiceEnabled = false;

  // Cờ đánh dấu map đã ready để gọi move().
  bool _mapReady = false;

  // Nhiệm vụ hằng ngày: đã làm hôm nay chưa + đang loading.
  bool _challengeDoneToday = false;
  bool _challengeLoading = false;

  @override
  void initState() {
    super.initState();
    _determinePosition();
    MapPreferencesService.instance.ensureLoaded();
    _loadChallengeStatus();
    _sheetController.addListener(_onSheetChanged);
  }

  @override
  void dispose() {
    _sheetController.removeListener(_onSheetChanged);
    _sheetController.dispose();
    super.dispose();
  }

  void _onSheetChanged() {
    // Trigger rebuild để FAB cập nhật vị trí theo sheet.
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------------
  // GPS
  // ------------------------------------------------------------------

  /// Public: MapSettingsSheet gọi khi nhấn "Làm mới vị trí".
  Future<bool> refreshLocation() => _determinePosition();

  Future<bool> _determinePosition() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!mounted) return false;
      setState(() => _locationServiceEnabled = enabled);
      if (!enabled) return false;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted) return false;
      setState(() => _locationPermission = permission);

      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
          ),
        );
        if (!mounted) return false;
        setState(() {
          _myLocation = LatLng(pos.latitude, pos.longitude);
        });

        // [BUG-4] Chỉ gọi move() khi map đã ready.
        if (_mapReady) {
          _mapController.move(_myLocation, 14.5);
        }

        // Đẩy vị trí lên Firestore.
        try {
          await FirebaseFirestore.instance
              .collection('couples')
              .doc(widget.coupleId)
              .update({
            'members.${widget.currentUserId}.location': {
              'lat': pos.latitude,
              'lng': pos.longitude,
            },
            'members.${widget.currentUserId}.lastActive':
                FieldValue.serverTimestamp(),
            'members.${widget.currentUserId}.isOnline': true,
          });
        } catch (e) {
          debugPrint('Lỗi ghi Firestore location: $e');
          return false;
        }
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Lỗi lấy vị trí: $e');
      if (mounted) setState(() => _locationServiceEnabled = false);
      return false;
    }
  }

  // ------------------------------------------------------------------
  // Nhiệm vụ hằng ngày
  // ------------------------------------------------------------------

  Future<void> _loadChallengeStatus() async {
    final done = await DailyChallengeService.isDoneToday(widget.coupleId);
    if (mounted) setState(() => _challengeDoneToday = done);
  }

  Future<void> _doChallenge() async {
    if (_challengeDoneToday || _challengeLoading) return;
    setState(() => _challengeLoading = true);

    final success = await DailyChallengeService.completeToday(widget.coupleId);

    if (!mounted) return;
    setState(() {
      _challengeLoading = false;
      if (success) _challengeDoneToday = true;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          success
              ? '🎉 +5 điểm thân mật! Nhiệm vụ hôm nay hoàn thành!'
              : 'Bạn đã làm nhiệm vụ hôm nay rồi nhé 💕',
        ),
        duration: const Duration(seconds: 2),
        backgroundColor:
            success ? const Color(0xFF0D9488) : const Color(0xFFB45309),
      ),
    );
  }

  // ------------------------------------------------------------------
  // Khoảng cách — [BUG-6] dùng GeoLocation.distanceKmTo (Haversine) duy nhất.
  // ------------------------------------------------------------------

  double? _getDistanceKm(LatLng p1, LatLng? p2) {
    if (p2 == null) return null;
    final g1 = GeoLocation(lat: p1.latitude, lng: p1.longitude);
    final g2 = GeoLocation(lat: p2.latitude, lng: p2.longitude);
    return g1.distanceKmTo(g2);
  }

  // ------------------------------------------------------------------
  // Build
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final u1 = widget.coupleData?.user1 ?? const UserInfo(name: 'Bạn');
    final u2 = widget.coupleData?.user2 ?? const UserInfo(name: 'Người ấy');

    final loc1 = u1.location;
    final loc2 = u2.location;

    // User 1 (mình): fallback về GPS hiện tại.
    final pos1 = loc1.isValid ? LatLng(loc1.lat, loc1.lng) : _myLocation;

    // [BUG-5] User 2: null khi chưa có vị trí thực → không vẽ marker giả.
    final LatLng? pos2 = loc2.isValid ? LatLng(loc2.lat, loc2.lng) : null;

    // [BUG-6] Khoảng cách 1 nguồn duy nhất.
    final distanceKm = _getDistanceKm(pos1, pos2);

    return Scaffold(
      body: AnimatedBuilder(
        animation: MapPreferencesService.instance,
        builder: (context, _) {
          final prefs = MapPreferencesService.instance;
          return _buildBody(
            context: context,
            u1: u1,
            u2: u2,
            pos1: pos1,
            pos2: pos2,
            distanceKm: distanceKm,
            prefs: prefs,
          );
        },
      ),
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required UserInfo u1,
    required UserInfo u2,
    required LatLng pos1,
    required LatLng? pos2,
    required double? distanceKm,
    required MapPreferencesService prefs,
  }) {
    // [BUG-9] Tính vị trí FAB dựa theo sheet hiện tại.
    final screenH = MediaQuery.of(context).size.height;
    double sheetSize = 0.32;
    if (_sheetController.isAttached) {
      sheetSize = _sheetController.size;
    }
    final fabBottom = screenH * sheetSize + 12;

    return Stack(
      children: [
        // 1. BẢN ĐỒ THẬT NỀN TOÀN MÀN HÌNH
        Positioned.fill(
          child: FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: pos1,
              initialZoom: 13.5,
              // [BUG-4] Callback khi map đã sẵn sàng để nhận lệnh move().
              onMapReady: () {
                _mapReady = true;
                _mapController.move(_myLocation, 14.5);
              },
            ),
            children: [
              TileLayer(
                urlTemplate: prefs.tileUrl,
                maxZoom: 20,
                userAgentPackageName: 'com.mateapp.app',
                // Tắt cache disk để không chiếm bộ nhớ quá mức trên mobile.
                evictErrorTileStrategy: EvictErrorTileStrategy.dispose,
              ),
              // Đường kết nối 2 vị trí (chỉ khi có đủ 2 vị trí thực).
              if (prefs.showConnectionLine && pos2 != null)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: [pos1, pos2],
                      color: const Color(0xFFC084FC),
                      strokeWidth: 3.5,
                      pattern: StrokePattern.dashed(segments: const [8, 8]),
                    ),
                  ],
                ),
              // Markers
              MarkerLayer(
                markers: [
                  // Marker User 1 (luôn hiện)
                  if (prefs.showBothMarkers)
                    Marker(
                      point: pos1,
                      width: 90,
                      height: 90,
                      child: _buildAvatarMarker(
                        // [BUG-2] guard name rỗng.
                        u1.name.isNotEmpty ? u1.name[0] : '?',
                        u1.name,
                        u1.stayMinutes ?? 0,
                        const Color(0xFFFF5C8A),
                        isMe: true,
                      ),
                    ),
                  // [BUG-5] Marker User 2: chỉ vẽ khi có vị trí thực.
                  if (prefs.showBothMarkers && pos2 != null)
                    Marker(
                      point: pos2,
                      width: 90,
                      height: 90,
                      child: _buildAvatarMarker(
                        u2.name.isNotEmpty ? u2.name[0] : '?',
                        u2.name,
                        u2.stayMinutes ?? 0,
                        const Color(0xFF7EC8E3),
                        isMe: false,
                      ),
                    ),
                  // Badge khoảng cách — chỉ khi có đủ 2 vị trí.
                  if (prefs.showDistanceBadge &&
                      pos2 != null &&
                      distanceKm != null)
                    Marker(
                      point: LatLng(
                        (pos1.latitude + pos2.latitude) / 2,
                        (pos1.longitude + pos2.longitude) / 2,
                      ),
                      width: 110,
                      height: 36,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFC084FC),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: const [
                              BoxShadow(
                                  color: Colors.black26, blurRadius: 6)
                            ],
                          ),
                          child: Text(
                            distanceKm < 1
                                ? '${(distanceKm * 1000).round()} m'
                                : '${distanceKm.toStringAsFixed(1)} km',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),

        // 2. HEADER ĐẾM NGÀY NỔI
        SafeArea(
          child: Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Nút cài đặt bản đồ
                _HeaderIconBtn(
                  icon: Icons.settings_outlined,
                  tooltip: 'Cài đặt bản đồ',
                  onPressed: () => MapSettingsSheet.show(
                    context,
                    onRefreshLocation: refreshLocation,
                    locationPermission: _locationPermission,
                    locationServiceEnabled: _locationServiceEnabled,
                  ),
                ),

                // Badge đếm ngày bên nhau
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(242), // ~95%
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [
                      BoxShadow(color: Colors.black12, blurRadius: 10)
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.favorite,
                          color: Colors.pinkAccent, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        'Bên nhau ${widget.coupleData?.daysLoved ?? 0} ngày 💕',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),

                // Chuông thông báo + badge chưa đọc
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _HeaderIconBtn(
                      icon: Icons.notifications_none,
                      tooltip: 'Thông báo',
                      onPressed: () => NotificationCenterSheet.show(
                        context,
                        onChangeTab: widget.onChangeTab,
                      ),
                    ),
                    Positioned(
                      top: -2,
                      right: -2,
                      child: AnimatedBuilder(
                        animation: NotificationService.instance,
                        builder: (context, _) {
                          final unread =
                              NotificationService.instance.unreadCount;
                          if (unread == 0) return const SizedBox.shrink();
                          return _UnreadBadge(count: unread);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // 3. NÚT ĐỊNH VỊ GPS — [BUG-9] vị trí động theo sheet.
        AnimatedPositioned(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          right: 16,
          bottom: fabBottom,
          child: FloatingActionButton.small(
            heroTag: 'map_location_fab',
            backgroundColor: Colors.white,
            elevation: 4,
            onPressed: () {
              if (_mapReady) {
                _mapController.move(_myLocation, 15.0);
              }
            },
            child: const Icon(Icons.my_location, color: Colors.pinkAccent),
          ),
        ),

        // 4. BOTTOM SHEET TRƯỢT
        // [BUG-8] Thêm snap để sheet dừng ở các điểm cố định.
        DraggableScrollableSheet(
          controller: _sheetController,
          initialChildSize: 0.32,
          minChildSize: 0.18,
          maxChildSize: 0.82,
          snap: true,
          snapSizes: const [0.18, 0.32, 0.55, 0.82],
          builder: (context, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius:
                    BorderRadius.vertical(top: Radius.circular(32)),
                boxShadow: [
                  BoxShadow(color: Colors.black12, blurRadius: 15)
                ],
              ),
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.symmetric(
                    horizontal: 20, vertical: 12),
                children: [
                  // Drag handle
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ---- Banner Premium ----
                  _PremiumBanner(coupleId: widget.coupleId),
                  const SizedBox(height: 16),

                  // ---- 4 Nút tiện ích ----
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildAction(
                        Icons.location_on,
                        'Vị trí',
                        const Color(0xFFCCFBF1),
                        const Color(0xFF0D9488),
                        onTap: () async {
                          final success = await refreshLocation();
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                success
                                    ? 'Đã cập nhật vị trí mới nhất! 📍'
                                    : 'Không thể lấy vị trí. Vui lòng bật GPS và cấp quyền!',
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        },
                      ),
                      _buildAction(
                        Icons.auto_stories,
                        'Khoảnh khắc',
                        const Color(0xFFFCE7F3),
                        const Color(0xFFE11D48),
                        onTap: () => widget.onChangeTab?.call(2),
                      ),
                      _buildAction(
                        Icons.videogame_asset,
                        'Chơi',
                        const Color(0xFFF3E8FF),
                        const Color(0xFF9333EA),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                GamesListScreen(coupleId: widget.coupleId),
                          ),
                        ),
                      ),
                      _buildAction(
                        Icons.widgets,
                        'Tiện ích',
                        const Color(0xFFFEF9C3),
                        const Color(0xFFD97706),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => UtilitiesHomeScreen(
                                coupleId: widget.coupleId),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ---- Trạng thái partner ----
                  if (widget.coupleData?.user2 != null)
                    _PartnerStatusCard(
                      partner: widget.coupleData!.user2,
                      hasLocation: pos2 != null,
                      distanceKm: distanceKm,
                    ),
                  if (widget.coupleData?.user2 != null)
                    const SizedBox(height: 16),

                  // ---- Nhiệm vụ hằng ngày ----
                  const Text(
                    'Trái Tim Mỗi Ngày',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 10),
                  // [BUG-3] Guard chống spam + hiển thị trạng thái.
                  _DailyChallengeCard(
                    done: _challengeDoneToday,
                    loading: _challengeLoading,
                    onTap: _doChallenge,
                  ),
                  // Padding bottom để không bị dock che.
                  const SizedBox(height: 90),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  // ------------------------------------------------------------------
  // Helper widgets
  // ------------------------------------------------------------------

  Widget _buildAvatarMarker(
    String initial,
    String fullName,
    int stayMins,
    Color color, {
    required bool isMe,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            boxShadow: const [
              BoxShadow(color: Colors.black12, blurRadius: 4)
            ],
          ),
          child: Text(
            isMe ? 'Bạn' : (stayMins > 0 ? '${stayMins} phút' : 'Người ấy'),
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: color.withAlpha(102), // 40%
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Text(
            // [BUG-2] initial đã được guard ở caller.
            initial,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 20,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAction(
    IconData icon,
    String label,
    Color bg,
    Color iconColor, {
    VoidCallback? onTap,
  }) {
    final col = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(icon, color: iconColor),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
        ),
      ],
    );
    if (onTap == null) return col;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: col,
    );
  }
}

// =============================================================
// _HeaderIconBtn — CircleAvatar + IconButton dùng lại trong header
// =============================================================
class _HeaderIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  const _HeaderIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(20),
            blurRadius: 8,
          ),
        ],
      ),
      child: IconButton(
        padding: EdgeInsets.zero,
        icon: Icon(icon, color: Colors.black87, size: 20),
        tooltip: tooltip,
        onPressed: onPressed,
      ),
    );
  }
}

// =============================================================
// _PremiumBanner — Banner mua Premium
// =============================================================
class _PremiumBanner extends StatelessWidget {
  final String coupleId;
  const _PremiumBanner({required this.coupleId});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFEEF2), Color(0xFFFDE8EC)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFFFFB6CE),
          width: 1.2,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '1 Đăng ký',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              Text(
                '2 Người Dùng 💕',
                style: TextStyle(
                  color: Colors.pink,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF18181B),
              shape: const StadiumBorder(),
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PremiumScreen()),
            ),
            child: const Text(
              'MUA NGAY',
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================
// _PartnerStatusCard — Hiển thị trạng thái online/vị trí partner
// =============================================================
class _PartnerStatusCard extends StatelessWidget {
  final UserInfo partner;
  final bool hasLocation;
  final double? distanceKm;

  const _PartnerStatusCard({
    required this.partner,
    required this.hasLocation,
    required this.distanceKm,
  });

  @override
  Widget build(BuildContext context) {
    final isOnline = partner.isOnline;
    final lastActive = partner.lastActive;

    String statusText;
    Color statusColor;
    if (isOnline) {
      statusText = 'Đang online';
      statusColor = const Color(0xFF4CD964);
    } else if (lastActive != null) {
      final mins = DateTime.now().difference(lastActive).inMinutes;
      if (mins < 60) {
        statusText = '$mins phút trước';
      } else if (mins < 1440) {
        statusText = '${(mins / 60).floor()} giờ trước';
      } else {
        statusText = '${(mins / 1440).floor()} ngày trước';
      }
      statusColor = const Color(0xFFA86E7E);
    } else {
      statusText = 'Chưa kết nối';
      statusColor = const Color(0xFFB7B7B7);
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF0F5),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFFB6CE), width: 1.2),
      ),
      child: Row(
        children: [
          // Avatar partner
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF7EC8E3),
              border: Border.all(color: Colors.white, width: 2),
            ),
            alignment: Alignment.center,
            child: Text(
              partner.name.isNotEmpty ? partner.name[0] : '?',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Tên + trạng thái
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  partner.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Color(0xFF5C1D2E),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      statusText,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Khoảng cách
          if (hasLocation && distanceKm != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Icon(
                  Icons.social_distance,
                  color: Color(0xFFE11D48),
                  size: 18,
                ),
                const SizedBox(height: 2),
                Text(
                  distanceKm! < 1
                      ? '${(distanceKm! * 1000).round()} m'
                      : '${distanceKm!.toStringAsFixed(1)} km',
                  style: const TextStyle(
                    color: Color(0xFFE11D48),
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ],
            )
          else
            const Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Icon(Icons.location_off_outlined,
                    color: Color(0xFFB7B7B7), size: 18),
                SizedBox(height: 2),
                Text(
                  'Chưa có\nvị trí',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFFB7B7B7),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// =============================================================
// _DailyChallengeCard — [BUG-3] Nhiệm vụ hằng ngày có guard spam
// =============================================================
class _DailyChallengeCard extends StatelessWidget {
  final bool done;
  final bool loading;
  final VoidCallback onTap;

  const _DailyChallengeCard({
    required this.done,
    required this.loading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        color: done ? const Color(0xFFECFDF5) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: done ? const Color(0xFF34D399) : const Color(0xFFFFE0EA),
          width: 1.4,
        ),
      ),
      child: ListTile(
        leading: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: done
              ? const Icon(Icons.check_circle,
                  color: Color(0xFF059669), key: ValueKey('done'))
              : const Icon(Icons.favorite_border,
                  color: Colors.pinkAccent, key: ValueKey('todo')),
        ),
        title: Text(
          done ? 'Đã hoàn thành hôm nay! 🎉' : 'Thử thách ăn ý',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 14,
            color: done ? const Color(0xFF059669) : const Color(0xFF5C1D2E),
          ),
        ),
        subtitle: Text(
          done ? 'Hẹn gặp lại vào ngày mai nhé 💕' : '+5 điểm thân mật',
          style: TextStyle(
            color: done
                ? const Color(0xFF059669).withAlpha(180)
                : const Color(0xFFA86E7E),
            fontSize: 12,
          ),
        ),
        trailing: done
            ? null
            : ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.black,
                  shape: const StadiumBorder(),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                ),
                onPressed: loading ? null : onTap,
                child: loading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Làm',
                        style: TextStyle(color: Colors.white, fontSize: 12),
                      ),
              ),
      ),
    );
  }
}

// =============================================================
// _UnreadBadge — Badge số thông báo chưa đọc
// =============================================================
class _UnreadBadge extends StatelessWidget {
  final int count;
  const _UnreadBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    final text = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFFF3B69),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: const [
          BoxShadow(
              color: Colors.black26, blurRadius: 4, offset: Offset(0, 1)),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          height: 1.1,
        ),
      ),
    );
  }
}
