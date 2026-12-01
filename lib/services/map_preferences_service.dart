// ============================================================
// MapPreferencesService - Quản lý tùy chọn hiển thị bản đồ.
//
// Cài đặt giao diện (lưu vào SharedPreferences để giữ qua session):
//   - showBothMarkers: bool                (mặc định: true)
//   - showConnectionLine: bool             (mặc định: true)
//   - showDistanceBadge: bool              (mặc định: true)
//
// Cài đặt quyền riêng tư (KHÔNG có backend, hiển thị trung thực):
//   - isSharingLocation: bool              (mặc định: true, do service
//     GPS của MapTab tự push; chưa có cơ chế tắt thật sự)
//   - sharingPausedUntil: DateTime?        (chưa có scheduler tự resume)
//
// Tuân thủ yêu cầu:
//   - Cài đặt giao diện: thay đổi ngay, persist, rebuild UI.
//   - Cài đặt quyền riêng tư: chỉ thay đổi khi backend xác nhận.
//     Vì project CHƯA có backend cho pause/stop sharing, các toggle
//     liên quan hiển thị trạng thái "chưa khả dụng" trong UI.
// ============================================================

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MapPreferencesService extends ChangeNotifier {
  MapPreferencesService._();
  static final MapPreferencesService instance = MapPreferencesService._();

  // ---------- keys ----------
  static const _kShowMarkers = 'map_pref.showMarkers';
  static const _kShowLine = 'map_pref.showLine';
  static const _kShowDistance = 'map_pref.showDistance';

  /// Key cũ của chế độ sáng/tối — đã bị xóa tính năng, chỉ dùng để
  /// dọn dữ liệu cũ trong SharedPreferences.
  static const _legacyMapStyleKey = 'map_pref.style';

  // ---------- state ----------
  bool _showBothMarkers = true;
  bool _showConnectionLine = true;
  bool _showDistanceBadge = true;

  // Cờ đánh dấu đã load từ disk xong (tránh emit khi chưa sẵn sàng).
  bool _ready = false;
  bool get isReady => _ready;

  // ---------- getters ----------
  bool get showBothMarkers => _showBothMarkers;
  bool get showConnectionLine => _showConnectionLine;
  bool get showDistanceBadge => _showDistanceBadge;

  /// Tile URL — luôn dùng style SÁNG.
  ///
  /// [QA-3] Stadia Maps yêu cầu API key từ 2023.
  /// - Nếu có STADIA_API_KEY trong env/config: thêm vào query string.
  /// - Fallback sử dụng OpenStreetMap (free, không cần key) khi chưa cấu hình key.
  ///
  /// Để dùng Stadia trên production:
  ///   1. Đăng ký tại https://stadiamaps.com
  ///   2. Thay _stadiaApiKey bằng key thực của bạn.
  ///   3. Hoặc dùng domain whitelist (không cần key khi hostname khớp).
  static const String _stadiaApiKey = ''; // TODO: điền API key Stadia Maps

  String get tileUrl {
    if (_stadiaApiKey.isNotEmpty) {
      // Stadia với API key — chất lượng cao, rate limit cao.
      return 'https://tiles.stadiamaps.com/tiles/alidade_smooth/{z}/{x}/{y}{r}.png?api_key=$_stadiaApiKey';
    }
    // Fallback: OpenStreetMap (không cần key, rate limit thấp hơn).
    return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  }

  // ---------- lifecycle ----------
  /// Load preferences từ SharedPreferences. Idempotent — gọi nhiều lần
  /// vẫn chỉ load 1 lần.
  Future<void> ensureLoaded() async {
    if (_ready) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      // Dọn key cũ (chế độ sáng/tối) nếu còn tồn tại từ bản cũ.
      await prefs.remove(_legacyMapStyleKey);
      _showBothMarkers = prefs.getBool(_kShowMarkers) ?? true;
      _showConnectionLine = prefs.getBool(_kShowLine) ?? true;
      _showDistanceBadge = prefs.getBool(_kShowDistance) ?? true;
    } catch (e) {
      // SharedPreferences có thể chưa sẵn sàng trên web lần đầu —
      // fallback về defaults. Không throw để UI vẫn chạy.
      debugPrint('MapPreferencesService load error: $e');
    }
    _ready = true;
    notifyListeners();
  }

  /// Reset tất cả preferences — chỉ dùng cho test.
  @visibleForTesting
  Future<void> resetForTest() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyMapStyleKey);
      await prefs.remove(_kShowMarkers);
      await prefs.remove(_kShowLine);
      await prefs.remove(_kShowDistance);
    } catch (_) {}
    _showBothMarkers = true;
    _showConnectionLine = true;
    _showDistanceBadge = true;
    _ready = true;
    notifyListeners();
  }

  // ---------- setters ----------
  Future<void> setShowBothMarkers(bool v) async {
    if (_showBothMarkers == v) return;
    _showBothMarkers = v;
    notifyListeners();
    await _persistBool(_kShowMarkers, v);
  }

  Future<void> setShowConnectionLine(bool v) async {
    if (_showConnectionLine == v) return;
    _showConnectionLine = v;
    notifyListeners();
    await _persistBool(_kShowLine, v);
  }

  Future<void> setShowDistanceBadge(bool v) async {
    if (_showDistanceBadge == v) return;
    _showDistanceBadge = v;
    notifyListeners();
    await _persistBool(_kShowDistance, v);
  }

  Future<void> _persistBool(String key, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (e) {
      debugPrint('MapPreferencesService persist $key error: $e');
    }
  }
}
