import 'dart:async';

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
import '../../services/location_sharing_service.dart';
import '../../widgets/notification_center_sheet.dart';
import '../../widgets/map_settings_sheet.dart';

// ============================================================
// MapTab — Tab 1: Bản đồ thời gian thực
//
// LUỒNG DỮ LIỆU (sau khi tái cấu trúc chia sẻ vị trí):
//
//   1. LocationSharingService quản lý TRẠNG THÁI chia sẻ của tôi
//      trên Firestore: couples/{code}/locationSharing/{myUid}
//        - status: enabled | paused | disabled
//        - pauseUntil / pauseMode / resumeOnExpiry
//        - lat / lng / accuracy
//      Firestore Rules là lớp bảo vệ thật sự (chặn ghi toạ độ khi
//      đang tạm dừng, chặn đọc toạ độ khi không phải 'enabled').
//
//   2. Vị trí của MÌNH: lấy từ GPS thật (geolocator) + đẩy lên
//      Firestore qua `pushLocation` (chỉ khi đang 'enabled').
//
//   3. Vị trí của NGƯỜI ẤY: đọc từ `locationSharing/{partnerUid}`.
//      Khi họ đang tạm dừng / tắt ⇒ KHÔNG có marker (dữ liệu cũng
//      không được đọc theo Rules).
//
//   4. MapPreferencesService quản lý các toggle hiển thị — persist
//      SharedPreferences. Bản đồ luôn dùng style sáng.
//
//   5. DailyChallengeService kiểm tra xem hôm nay đã làm nhiệm vụ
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
//   - [LOC-1] Chia sẻ vị trí có backend thật (locationSharing subcollection).
//   - [LOC-2] Không ghi toạ độ vào `members.*.location` nữa (vị trí cũ
//            của người khác từng bị lộ qua doc `couples/{code}`).
//   - [LOC-3] Vị trí người ấy chỉ hiện khi họ đang 'enabled'.
//   - [LOC-4] Cập nhật vị trí định kỳ qua position stream + throttle.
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

class _MapTabState extends State<MapTab> with WidgetsBindingObserver {
  final MapController _mapController = MapController();
  /// Controller để theo dõi vị trí sheet → FAB di chuyển theo.
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  LatLng _myLocation = const LatLng(10.8231, 106.6297); // TP.HCM fallback

  /// [FIX] GPS da lay thanh cong trong phien hien tai?
  /// Chi khi co = true thi marker "Bạn" dùng `_myLocation` (tuong doi).
  /// Neu false, dung vi tri tu Firestore — va neu cung khong co thi
  /// an marker thay vi ve o TP.HCM gia.
  bool _hasFreshGps = false;

  // Trạng thái quyền / dịch vụ — dùng cho Map Settings Sheet.
  LocationPermission _locationPermission = LocationPermission.denied;
  bool _locationServiceEnabled = false;

  // Cờ đánh dấu map đã ready để gọi move().
  bool _mapReady = false;

  // Nhiệm vụ hằng ngày: đã làm hôm nay chưa + đang loading.
  bool _challengeDoneToday = false;
  bool _challengeLoading = false;

  // ------------------------------------------------------------
  // [LOC-1] Chia sẻ vị trí
  // ------------------------------------------------------------

  /// Trạng thái chia sẻ của CHÍNH tôi (null = chưa có bản ghi).
  LocationSharingRecord? _mySharing;

  /// Trạng thái chia sẻ của người yêu (null = chưa có bản ghi).
  LocationSharingRecord? _partnerSharing;

  /// Subscription cho stream trạng thái (của tôi + của người yêu).
  StreamSubscription<LocationSharingRecord?>? _mySharingSub;
  StreamSubscription<LocationSharingRecord?>? _partnerSharingSub;

  /// Subscription của position stream (theo dõi GPS liên tục).
  StreamSubscription<Position>? _positionSub;

  /// Đã push vị trí gần nhất lúc nào (để throttle theo thời gian).
  DateTime _lastPushAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Toạ độ đã push gần nhất (để so sánh khoảng cách tối thiểu).
  double? _lastPushedLat;
  double? _lastPushedLng;

  /// Khoảng cách tối thiểu (mét) giữa 2 lần push — tránh spam khi
  /// đứng yên / GPS nhảy nhẹ.
  static const double _minPushDistanceMeters = 20;

  /// Chu kỳ gửi vị trí tối thiểu — giới hạn tần suất request.
  static const Duration _minPushInterval = Duration(seconds: 60);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    MapPreferencesService.instance.ensureLoaded();
    _loadChallengeStatus();
    _sheetController.addListener(_onSheetChanged);
    _initLocationSharing();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sheetController.removeListener(_onSheetChanged);
    _sheetController.dispose();
    _teardownLocationSharing();
    super.dispose();
  }

  /// Khởi tạo: đọc trạng thái chia sẻ + theo dõi trạng thái người yêu.
  ///
  /// Chỉ bật position stream khi thực sự đang chia sẻ.
  void _initLocationSharing() {
    final uid = widget.currentUserId;
    final partnerUid = _partnerUid;
    if (widget.coupleId.isEmpty || uid.isEmpty) return;

    // 1. Trạng thái của tôi.
    _mySharingSub = LocationSharingService.instance
        .watchMyRecord(widget.coupleId, uid)
        .listen((record) {
      if (!mounted) return;
      setState(() => _mySharing = record);
      _syncSharingSideEffects(record);
    });

    // 2. Trạng thái của người yêu (để biết có hiện marker hay không).
    if (partnerUid != null && partnerUid.isNotEmpty) {
      _partnerSharingSub = LocationSharingService.instance
          .watchPartnerRecord(widget.coupleId, partnerUid)
          .listen((record) {
        if (!mounted) return;
        setState(() => _partnerSharing = record);
      });
    }
  }

  /// Đồng bộ side-effect theo trạng thái chia sẻ:
  /// đang bật → theo dõi GPS; đang tạm dừng/tắt → ngừng.
  void _syncSharingSideEffects(LocationSharingRecord? record) {
    final shouldTrack = record != null && record.isSharingNow;
    if (shouldTrack) {
      _startPositionTracking();
    } else {
      _stopPositionTracking();
    }
  }

  void _teardownLocationSharing() {
    _mySharingSub?.cancel();
    _partnerSharingSub?.cancel();
    _mySharingSub = null;
    _partnerSharingSub = null;
    _stopPositionTracking();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // [FIX] Khi app quay lai foreground, lam moi vi tri.
    // Truoc day chi lay GPS 1 lan o initState => nguoi doi co the
    // di chuyen ma vi tri tren ban do khong doi, va `isOnline` cu
    // nguyen la true (khong bao gio offline).
    if (state == AppLifecycleState.resumed) {
      _determinePosition();
      // [LOC-4] App chạy nền lâu → position stream có thể bị giết.
      // Khi quay lại foreground, bật lại nếu đang chia sẻ.
      _syncSharingSideEffects(_mySharing);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // [FIX] App chay nen => danh dau offline de nguoi doi biet
      // trang thai that (truoc day `isOnline` kiem hang true).
      _setOnline(false);
      // [LOC-4] Dừng theo dõi GPS khi app nền (tiết kiệm pin).
      _stopPositionTracking();
    }
  }

  /// Cap nhat trang thai online/offline cua chinh minh.
  Future<void> _setOnline(bool online) async {
    final uid = widget.currentUserId;
    if (uid.isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('couples')
          .doc(widget.coupleId)
          .set({
        'members.$uid.isOnline': online,
        'members.$uid.lastActive': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Lỗi cập nhật trạng thái online: $e');
    }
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
          _hasFreshGps = true;
        });

        // [BUG-4] Chỉ gọi move() khi map đã ready.
        if (_mapReady) {
          _mapController.move(_myLocation, 14.5);
        }

        // [LOC-2] Đẩy vị trí lên Firestore CHỐ KHI đang chia sẻ.
        // (Rules cũng chặn — đây lếp phòng thủ phía client.)
        await _pushMyLocation(pos.latitude, pos.longitude, pos.accuracy);

        await _setOnline(true);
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
  // [LOC-4] Theo dõi vị trí liên tục (có throttle)
  // ------------------------------------------------------------------

  /// Bật position stream để cập nhật vị trí khi người dùng di chuyển.
  ///
  /// Chỉ chạy khi đang chia sẻ vị trí (`status = enabled`).
  void _startPositionTracking() {
    if (_positionSub != null) return;

    try {
      _positionSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          // Chỉ báo khi di chuyển >= 10m — giảm số lần callback.
          distanceFilter: 10,
        ),
      ).listen(
        (pos) {
          if (!mounted) return;
          // Cập nhật marker ngay (cục bộ, không tốn request).
          setState(() {
            _myLocation = LatLng(pos.latitude, pos.longitude);
            _hasFreshGps = true;
          });
          // Đẩy lên Firestore (đã throttle bên trong).
          _pushMyLocation(pos.latitude, pos.longitude, pos.accuracy);
        },
        onError: (Object e) {
          debugPrint('Lỗi position stream: $e');
          // Mất GPS / quyền bị thu hồi → dừng theo dõi, không spam lỗi.
          _stopPositionTracking();
        },
        cancelOnError: false,
      );
    } catch (e) {
      debugPrint('Không khởi động được position stream: $e');
    }
  }

  /// Dừng position stream (khi tạm dừng / tắt chia sẻ / rời màn hình).
  void _stopPositionTracking() {
    _positionSub?.cancel();
    _positionSub = null;
  }

  /// Đẩy vị trí của tôi lên Firestore (có throttle để tránh spam).
  ///
  /// Điều kiện: đang chia sẻ (`isSharingNow`) — nếu không thì KHÔNG ghi.
  /// Throttle: tối thiểu [_minPushInterval] giữa 2 lần ghi VÀ phải di
  /// chuyển >= [_minPushDistanceMeters] so với lần ghi trước.
  Future<void> _pushMyLocation(
    double lat,
    double lng,
    double? accuracy,
  ) async {
    final record = _mySharing;
    if (record == null || !record.isSharingNow) return;

    final now = DateTime.now();
    final lastLat = _lastPushedLat;
    final lastLng = _lastPushedLng;

    // Đã di chuyển đủ bao nhiêu để không ghi lại.
    if (lastLat != null && lastLng != null) {
      final moved = Geolocator.distanceBetween(lastLat, lastLng, lat, lng);
      if (moved < _minPushDistanceMeters) return;
    }

    // Đã đủ khoảng cách thời gian để không ghi liên tục.
    if (now.difference(_lastPushAt) < _minPushInterval) return;

    final ok = await LocationSharingService.instance.pushLocation(
      coupleId: widget.coupleId,
      uid: widget.currentUserId,
      lat: lat,
      lng: lng,
      accuracy: accuracy,
    );

    if (ok) {
      _lastPushAt = now;
      _lastPushedLat = lat;
      _lastPushedLng = lng;
    }
    // Mất mạng → không cập nhật mốc → thử lại ở lần position kế tiếp.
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

  double? _getDistanceKm(LatLng? p1, LatLng? p2) {
    if (p1 == null || p2 == null) return null;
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

    // [FIX] Xac dinh "me" / "partner" bang UID thuc te, KHONG dua vao
    // thu tu user1/user2 cua model (thu tu do co the sai khi doc du lieu
    // legacy hoac khi currentUid khong nam trong `members`).
    // Neu model da sap xep sai, bo qua va dung UID la chuan.
    final me = _resolveMe(u1, u2);
    final partner = _resolvePartner(u1, u2, me);

    final loc1 = me.location;
    final loc2 = partner.location;

    // [FIX] Vị trí của CHÍNH MÌNH: ưu tiên GPS trực tiếp vừa lấy.
    // Trước đây dùng luôn `me.location` từ Firestore ⇒ marker "Bạn"
    // hiển thị vị trí CŨ (hoặc vị trí của người khác nếu model
    // sắp xếp sai), và fallback về TP.HCM cứng khi chưa có dữ liệu.
    final LatLng? pos1 = _hasFreshGps
        ? _myLocation
        : (loc1.isValid ? LatLng(loc1.lat, loc1.lng) : null);

    // [LOC-3] Vi tri cua NGUOI AY lay tu `locationSharing/{partnerUid}`.
    // Chi hien khi ho dang 'enabled' (Firestore Rules cung chan doc khi
    // ho tam dung / tat => marker bien mat, khong lo vi tri cu).
    final LatLng? pos2 = _partnerLatLng(loc2);

    // [BUG-6] Khoảng cách 1 nguồn duy nhất.
    final distanceKm = _getDistanceKm(pos1, pos2);

    return Scaffold(
      body: AnimatedBuilder(
        animation: MapPreferencesService.instance,
        builder: (context, _) {
          final prefs = MapPreferencesService.instance;
          return _buildBody(
            context: context,
            u1: me,
            u2: partner,
            pos1: pos1,
            pos2: pos2,
            distanceKm: distanceKm,
            prefs: prefs,
          );
        },
      ),
    );
  }


  /// LatLng cua nguoi yeu, uu tien du lieu tu `locationSharing`.
  ///
  /// [LOC-3] Chi tra ve gia tri khi nguoi yeu dang chia se ('enabled').
  /// Neu khong co du lieu chia se thi fallback ve `UserInfo.location`
  /// (du lieu cu trong `members.{uid}.location` cua model) - chi dung
  /// khi model co vi tri hop le.
  LatLng? _partnerLatLng(GeoLocation legacy) {
    final record = _partnerSharing;
    if (record != null) {
      if (!record.isSharingNow) return null;
      if (record.hasValidLocation) {
        return LatLng(record.lat!, record.lng!);
      }
      return null;
    }
    // Chua co ban ghi chia se nao -> dung du lieu legacy neu hop le.
    return legacy.isValid ? LatLng(legacy.lat, legacy.lng) : null;
  }

  /// UID hien tai (khong rong neu da dang nhap).
  String get _myUid =>
      widget.currentUserId.isNotEmpty ? widget.currentUserId : '';

  /// UID cua nguoi yeu (null neu chua ghep doi / khong xac dinh duoc).
  ///
  /// [LOC-1] Dung de subscribe trang thai chia se cua nguoi yeu.
  String? get _partnerUid {
    final uid = _myUid;
    if (uid.isEmpty) return null;
    final data = widget.coupleData;
    if (data == null) return null;
    final u1 = data.user1;
    final u2 = data.user2;
    final u1Uid = u1.uid ?? '';
    final u2Uid = u2.uid ?? '';
    if (u1Uid.isNotEmpty && u1Uid != uid) return u1Uid;
    if (u2Uid.isNotEmpty && u2Uid != uid) return u2Uid;
    return null;
  }

  /// Tra ve chinh user dang xem, dua tren UID.
  ///
  /// [FIX] Truoc day chi dua vao `coupleData.user1` — nhung `user1` duoc
  /// model sap xep theo `currentUid` roi, nen khi model sap xep sai
  /// (du lieu legacy, uid khong doi) thi marker "Ban" se hien VI TRI
  /// NGUOI KHAC. Uu tien UID la nguon su that.
  UserInfo _resolveMe(UserInfo u1, UserInfo u2) {
    final uid = _myUid;
    if (uid.isEmpty) return u1;
    if (u1.uid == uid) return u1;
    if (u2.uid == uid) return u2;
    // Khong co uid nao khop -> dung u1 theo mac dinh cua model.
    return u1;
  }

  /// Tra ve nguoi yeu (khac voi chinh minh).
  UserInfo _resolvePartner(UserInfo u1, UserInfo u2, UserInfo me) {
    return identical(me, u1) ? u2 : u1;
  }

  Widget _buildBody({
    required BuildContext context,
    required UserInfo u1,
    required UserInfo u2,
    required LatLng? pos1,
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

    // [FIX] Khi khong co vi tri hop le cho "Ban", dung vi tri partner
    // (neu co) lam tam ban do, hoac TP.HCM chi de khoi map trong.
    final LatLng mapCenter = pos1 ?? pos2 ?? _myLocation;

    return Stack(
      children: [
        // 1. BẢN ĐỒ THẬT NỀN TOÀN MÀN HÌNH
        Positioned.fill(
          child: FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: mapCenter,
              initialZoom: 13.5,
              // [BUG-4] Callback khi map đã sẵn sàng để nhận lệnh move().
              onMapReady: () {
                _mapReady = true;
                if (_hasFreshGps) {
                  _mapController.move(_myLocation, 14.5);
                } else {
                  _mapController.move(mapCenter, 14.5);
                }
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
              if (prefs.showConnectionLine && pos1 != null && pos2 != null)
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
                  // Marker User 1 (chỉ hiện khi có vị trí hợp lệ).
                  if (prefs.showBothMarkers && pos1 != null)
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
                        avatarUrl: u1.avatarUrl,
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
                        avatarUrl: u2.avatarUrl,
                      ),
                    ),
                  // Badge khoảng cách — chỉ khi có đủ 2 vị trí.
                  if (prefs.showDistanceBadge &&
                      pos1 != null &&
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
                    coupleId: widget.coupleId,
                    currentUserId: widget.currentUserId,
                    partnerId: _partnerUid,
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
            onPressed: () async {
              if (!_mapReady) return;
              // [FIX] Nút định vị phải về VỊ TRÍ THẬT của tôi.
              // Nếu chưa có GPS sống (vừa mở app / vừa bật lại) thì
              // lấy lại thay vì nhảy về fallback TP.HCM cứng.
              if (!_hasFreshGps) {
                final ok = await refreshLocation();
                if (!mounted) return;
                if (ok && _mapReady) {
                  _mapController.move(_myLocation, 15.0);
                }
                return;
              }
              _mapController.move(_myLocation, 15.0);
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
                  // [FIX] Dùng `u2` (đã resolve theo UID ở build()) thay vì
                  // `coupleData.user2` trực tiếp — nếu model sắp xếp sai
                  // thì card này hiển thị thông tin của chính mình.
                  if (u2.name.isNotEmpty)
                    _PartnerStatusCard(
                      partner: u2,
                      hasLocation: pos2 != null,
                      distanceKm: distanceKm,
                    ),
                  if (u2.name.isNotEmpty)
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
    String? avatarUrl,
  }) {
    final url = (avatarUrl != null && avatarUrl.isNotEmpty) ? avatarUrl : null;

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
          // [FIX] Trước đây marker chỉ hiện chữ cái đầu ⇒ avatar đổi
          // trong "Thông tin cá nhân" không thấy trên bản đồ.
          child: url != null
              ? ClipOval(
                  child: Image(
                    image: NetworkImage(url),
                    fit: BoxFit.cover,
                    width: 48,
                    height: 48,
                    errorBuilder: (context, error, stackTrace) => Text(
                      initial,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                      ),
                    ),
                  ),
                )
              : Text(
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
              MaterialPageRoute(
                builder: (_) => PremiumScreen(coupleId: coupleId),
              ),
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
