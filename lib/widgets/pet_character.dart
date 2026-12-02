import 'dart:async';

import 'package:flutter/material.dart';

import '../constants/mate_theme.dart';
import '../models/pet_visual.dart';

/// ============================================================
/// PetCharacter - Hiển thị nhân vật pet theo trạng thái.
///
/// Yêu cầu quan trọng:
///   1. KHÔNG nháy khung khi widget rebuild (VD: StreamBuilder nhận
///      snapshot mới nhưng pet vẫn ở trạng thái `idle`).
///      → Animated WebP được decode/cache bởi Flutter (Skia), nên
///        đổi `image` cũng không nháy; thêm `gaplessPlayback`.
///
///   2. [FIX] Animation CHỈ chạy khi người dùng chủ động kích hoạt.
///      Trước đây `baseState` được suy ra từ hunger/happiness nên khi
///      chỉ số cao (>= 0.4) nhân vật **luôn chạy** `pet_happy.webp`
///      một cách liên tục, không theo thao tác của người dùng.
///      Nay `baseState` luôn là `idle`; hành động động chỉ đến từ
///      [action] do parent điều khiển (có timer 3s ở `pet_tab.dart`).
///
///   3. Nền trong suốt: asset `.webp` (Animated WebP) có kênh alpha.
///      Ảnh được mask theo hình tròn để **không còn khung chữ nhật
///      màu kem** đè lên nền gradient hồng của màn hình.
///
///   4. Nếu asset chưa được sinh ra (chạy `tools/prepare_pet_alpha.ps1`),
///      tự động fallback về emoji để app không crash.
///
/// Cách dùng:
/// ```dart
/// PetCharacter(
///   baseState: PetVisualState.idle,
///   action: PetAction.wave,
///   actionToken: _waveToken,   // tăng để phát lại cùng hành động
///   onTapAction: () => _triggerWave(),
/// )
/// ```
class PetCharacter extends StatefulWidget {
  /// Trạng thái tĩnh.
  ///
  /// [LƯU Ý] Nên để luôn là [PetVisualState.idle] — animation chỉ nên
  /// chạy khi người dùng kích hoạt, không suy ra từ chỉ số.
  final PetVisualState baseState;

  /// Hành động tạm thời đang chạy (null / [PetAction.none] = không có).
  ///
  /// Parent chịu trách nhiệm bật/tắt hành động (kèm timer ~3 giây).
  final PetAction? action;

  /// Token để phát lại cùng một hành động (tăng mỗi lần trigger).
  final int actionToken;

  /// Kích thước hiển thị.
  final double size;

  /// Có hiệu ứng bounce (scale 1.0 ± 0.1) không.
  final bool bounce;

  /// AnimationController dùng chung cho bounce (nếu muốn điều khiển từ ngoài).
  final Animation<double>? bounceAnimation;

  /// Callback khi người dùng **chạm vào nhân vật**.
  ///
  /// Parent nhận callback này để kích hoạt hành động (vd: chào).
  /// Nếu null → mặc định nhân vật tự chào trong 3 giây.
  final VoidCallback? onTapAction;

  const PetCharacter({
    super.key,
    required this.baseState,
    this.action,
    this.actionToken = 0,
    this.size = 160,
    this.bounce = true,
    this.bounceAnimation,
    this.onTapAction,
  });

  @override
  State<PetCharacter> createState() => _PetCharacterState();
}

class _PetCharacterState extends State<PetCharacter> {
  /// Hành động tự phát khi chạm vào nhân vật (chỉ dùng khi parent
  /// không cung cấp [PetCharacter.onTapAction]).
  ///
  /// Parent truyền `onTapAction` → không dùng nhánh này.
  PetAction _localAction = PetAction.none;

  /// Timer cho hành động tự phát (3 giây).
  ///
  /// Được hủy an toàn trong [dispose].
  Timer? _localTimer;

  /// Có lỗi load asset không → fallback emoji.
  bool _assetFailed = false;

  @override
  void initState() {
    super.initState();
    _localAction = widget.action ?? PetAction.none;
  }

  @override
  void didUpdateWidget(PetCharacter oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Token tăng → parent yêu cầu phát lại hành động.
    //
    // [LƯU Ý] Animated WebP được sinh với `-loop 0` (lặp vô hạn) nên
    // animation đang chạy sẽ tiếp tục — KHÔNG cần tạo codec mới.
    // Việc tạo lại Image bằng `ValueKey` mới sẽ gây nháy 1 frame.
    if (widget.actionToken != oldWidget.actionToken) {
      if (widget.action != null && widget.action != PetAction.none) {
        _localAction = widget.action!;
      }
      return;
    }

    // Hành động do parent điều khiển → đồng bộ, không tự quản lý timer.
    // (Parent đã có timer 3s riêng trong `pet_tab.dart`.)
    if (widget.action != oldWidget.action) {
      _localAction = widget.action ?? PetAction.none;
    }
  }

  @override
  void dispose() {
    _localTimer?.cancel();
    _localTimer = null;
    super.dispose();
  }

  // ------------------------------------------------------------
  // Logic
  // ------------------------------------------------------------

  /// Trạng thái hiển thị hiện tại.
  ///
  /// Thứ tự ưu tiên: hành động từ parent → hành động tự phát (chạm) →
  /// trạng thái tĩnh (mặc định `idle`).
  PetVisualState get _resolvedState {
    final parentAction = widget.action;
    if (parentAction != null && parentAction != PetAction.none) {
      return PetVisuals.fromAction(parentAction);
    }
    if (_localAction != PetAction.none) {
      return PetVisuals.fromAction(_localAction);
    }
    return widget.baseState;
  }

  void _handleTap() {
    final callback = widget.onTapAction;
    if (callback != null) {
      callback();
      return;
    }

    // Không có callback → tự phát hành động "chào" trong 3 giây.
    _localTimer?.cancel();
    setState(() {
      _localAction = PetAction.wave;
    });
    _localTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() {
        _localAction = PetAction.none;
      });
    });
  }

  // ------------------------------------------------------------
  // Build
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final state = _resolvedState;

    Widget content = _buildStage(state);

    // Bounce: scale 1.0 ± 0.1
    if (widget.bounce) {
      final animation = widget.bounceAnimation;
      if (animation != null) {
        content = AnimatedBuilder(
          animation: animation,
          builder: (_, child) {
            final scale = 1.0 + 0.1 * (1 - (animation.value * 2 - 1).abs());
            return Transform.scale(scale: scale, child: child);
          },
          child: content,
        );
      }
    }

    return GestureDetector(
      onTap: _handleTap,
      behavior: HitTestBehavior.opaque,
      child: content,
    );
  }

  /// Sân khấu hiển thị nhân vật.
  ///
  /// - Nền: vòng tròn gradient hồng.
  /// - Nhân vật: ảnh alpha, mask hình tròn → cắt sạch mọi khung chữ nhật.
  ///
  /// Nhân vật được vẽ **SAU** nền → phần alpha trong suốt lộ ra gradient hồng.
  Widget _buildStage(PetVisualState state) {
    final assetPath = PetVisuals.assetPath(state);

    final Widget character;

    if (_assetFailed) {
      // Fallback: emoji — nền trong suốt, không có khung kem.
      character = SizedBox(
        width: widget.size,
        height: widget.size,
        child: Center(
          child: Text(
            PetVisuals.fallbackEmoji(state),
            style: const TextStyle(fontSize: 72),
          ),
        ),
      );
    } else {
      character = ClipOval(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Image.asset(
            assetPath,
            fit: BoxFit.contain,
            // Không nháy khi đổi ảnh.
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, error, stack) {
              // Lỗi load → chuyển sang emoji (không crash app).
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && !_assetFailed) {
                  setState(() => _assetFailed = true);
                }
              });
              return SizedBox(
                width: widget.size,
                height: widget.size,
                child: Center(
                  child: Text(
                    PetVisuals.fallbackEmoji(state),
                    style: const TextStyle(fontSize: 72),
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Lớp 1: vòng tròn nền gradient hồng.
          Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: MateColors.heroGradient,
              boxShadow: MateShadows.cta,
            ),
          ),
          // Lớp 2: nhân vật (alpha) nằm đè lên nền.
          character,
        ],
      ),
    );
  }
}

/// =============================================================
/// PetCharacterView - Bọc PetCharacter với animation bounce nội bộ.
///
/// Dùng khi không cần điều khiển bounce từ bên ngoài.
/// =============================================================
class PetCharacterView extends StatefulWidget {
  final PetVisualState baseState;
  final PetAction? action;
  final int actionToken;
  final double size;

  /// Callback khi chạm vào nhân vật (xem [PetCharacter.onTapAction]).
  final VoidCallback? onTapAction;

  const PetCharacterView({
    super.key,
    required this.baseState,
    this.action,
    this.actionToken = 0,
    this.size = 160,
    this.onTapAction,
  });

  @override
  State<PetCharacterView> createState() => PetCharacterViewState();
}

class PetCharacterViewState extends State<PetCharacterView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounceCtrl;

  @override
  void initState() {
    super.initState();
    _bounceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
  }

  @override
  void dispose() {
    _bounceCtrl.dispose();
    super.dispose();
  }

  /// Kích hoạt hiệu ứng bounce (gọi sau khi feed/play).
  void bounce() {
    if (!mounted) return;
    _bounceCtrl.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return PetCharacter(
      baseState: widget.baseState,
      action: widget.action,
      actionToken: widget.actionToken,
      size: widget.size,
      bounceAnimation: _bounceCtrl,
      onTapAction: widget.onTapAction,
    );
  }
}
