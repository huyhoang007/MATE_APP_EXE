import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../constants/mate_theme.dart';
import '../models/pet_visual.dart';

/// ============================================================
/// PetCharacter - Hiển thị nhân vật pet (video loop) theo trạng thái.
///
/// Yêu cầu quan trọng:
///   1. KHÔNG nháy khung / không khởi tạo lại video khi widget rebuild
///      mà trạng thái hiển thị không đổi (VD: StreamBuilder nhận snapshot
///      mới nhưng pet vẫn ở trạng thái `idle`).
///      → Controller được cache theo đường dẫn asset, chỉ swap khi
///        **đường dẫn thực sự khác**.
///
///   2. Hành động tạm thời (chạm pet, cho ăn, chơi, lên level) kéo dài
///      ~3 giây rồi tự quay lại trạng thái tĩnh.
///
///   3. Nếu asset chưa được sinh ra (chạy `tools/prepare_pet_assets.ps1`),
///      tự động fallback về emoji để app không crash.
///
/// Cách dùng:
/// ```dart
/// PetCharacter(
///   baseState: PetVisualState.idle,
///   action: PetAction.wave,
///   actionToken: _waveToken,   // tăng để kích hoạt lại hành động
/// )
/// ```
class PetCharacter extends StatefulWidget {
  /// Trạng thái tĩnh (suy ra từ hunger/happiness).
  final PetVisualState baseState;

  /// Hành động tạm thời đang chạy (null = không có).
  final PetAction? action;

  /// Token để kích hoạt lại cùng một hành động (tăng mỗi lần trigger).
  final int actionToken;

  /// Kích thước hiển thị.
  final double size;

  /// Bán kính bo góc (0 = vuông).
  final double borderRadius;

  /// Có hiệu ứng bounce (scale 1.0 ± 0.1) không.
  final bool bounce;

  /// AnimationController dùng chung cho bounce (nếu muốn điều khiển từ ngoài).
  final Animation<double>? bounceAnimation;

  const PetCharacter({
    super.key,
    required this.baseState,
    this.action,
    this.actionToken = 0,
    this.size = 160,
    this.borderRadius = 24,
    this.bounce = true,
    this.bounceAnimation,
  });

  @override
  State<PetCharacter> createState() => _PetCharacterState();
}

class _PetCharacterState extends State<PetCharacter> {
  // ---- Cache controller theo đường dẫn asset ----
  // Giữ controller cũ cho tới khi controller mới sẵn sàng để tránh nháy.
  VideoPlayerController? _controller;
  String? _activeAssetPath;

  /// Controller mới đang khởi tạo (chờ sẵn sàng để swap).
  VideoPlayerController? _pendingController;

  /// Hành động tạm thời đang chạy.
  PetAction? _activeAction;

  Timer? _actionTimer;

  @override
  void initState() {
    super.initState();
    _activeAction = widget.action;
    _ensureControllerFor(_resolvedState);
    if (widget.action != null && widget.action != PetAction.none) {
      _startActionTimer();
    }
  }

  @override
  void didUpdateWidget(PetCharacter oldWidget) {
    super.didUpdateWidget(oldWidget);

    // 1. Hành động mới được trigger (token tăng) → kích hoạt lại.
    final actionChanged = widget.action != oldWidget.action;
    final tokenChanged = widget.actionToken != oldWidget.actionToken;

    if (tokenChanged && widget.action != null && widget.action != PetAction.none) {
      _activeAction = widget.action;
      _startActionTimer();
      _ensureControllerFor(_resolvedState);
      return;
    }

    if (actionChanged) {
      _activeAction = widget.action;
      if (widget.action == null || widget.action == PetAction.none) {
        _actionTimer?.cancel();
      } else {
        _startActionTimer();
      }
    }

    // 2. Trạng thái tĩnh thay đổi → chỉ swap controller nếu asset khác.
    //    Đây là điểm mấu chốt: nếu trạng thái KHÔNG đổi → không đụng gì →
    //    video không bị khởi tạo lại, không nháy khung.
    if (widget.baseState != oldWidget.baseState ||
        _activeAction != oldWidget.action) {
      _ensureControllerFor(_resolvedState);
    }
  }

  @override
  void dispose() {
    _actionTimer?.cancel();
    _controller?.dispose();
    _pendingController?.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------
  // Logic
  // ------------------------------------------------------------

  /// Trạng thái hiển thị hiện tại: hành động tạm thời (nếu có) thắng trạng thái tĩnh.
  PetVisualState get _resolvedState {
    final action = _activeAction;
    if (action != null && action != PetAction.none) {
      return PetVisuals.fromAction(action);
    }
    return widget.baseState;
  }

  void _startActionTimer() {
    _actionTimer?.cancel();
    _actionTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() {
        _activeAction = null;
      });
      _ensureControllerFor(_resolvedState);
    });
  }

  /// Đảm bảo có controller cho asset của [state].
  ///
  /// Nếu asset hiện tại đã đúng → **không làm gì** (giữ nguyên video,
  /// không nháy khung). Nếu khác → khởi tạo controller mới, chờ sẵn sàng
  /// rồi mới swap, sau đó dispose controller cũ.
  Future<void> _ensureControllerFor(PetVisualState state) async {
    final path = PetVisuals.assetPath(state);

    // Đã đúng asset → không đụng gì.
    if (_activeAssetPath == path && _controller != null) return;

    // Đang khởi tạo đúng asset đó → chờ.
    if (_pendingController != null && _activeAssetPath == path) return;

    final newController = VideoPlayerController.asset(path);
    _pendingController = newController;

    try {
      await newController.initialize();
      await newController.setLooping(true);
      await newController.play();

      if (!mounted) {
        newController.dispose();
        return;
      }

      final oldController = _controller;
      setState(() {
        _controller = newController;
        _activeAssetPath = path;
        _pendingController = null;
      });

      // Dispose controller cũ SAU khi controller mới đã sẵn sàng → không nháy.
      oldController?.dispose();
    } catch (_) {
      // Asset chưa được sinh ra hoặc lỗi → fallback emoji.
      newController.dispose();
      if (!mounted) return;
      setState(() {
        _pendingController = null;
        _activeAssetPath = path;
        _controller = null;
      });
    }
  }

  // ------------------------------------------------------------
  // Build
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final state = _resolvedState;

    Widget character;
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      character = FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: controller.value.size.width,
          height: controller.value.size.height,
          child: VideoPlayer(controller),
        ),
      );
    } else {
      // Fallback: emoji khổng lồ (giữ đúng kích thước & nền như cũ).
      character = Center(
        child: Text(
          PetVisuals.fallbackEmoji(state),
          style: const TextStyle(fontSize: 72),
        ),
      );
    }

    Widget content = ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: MateColors.heroGradient,
          boxShadow: MateShadows.cta,
        ),
        child: character,
      ),
    );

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
      onTap: () => _onTap(),
      behavior: HitTestBehavior.opaque,
      child: content,
    );
  }

  void _onTap() {
    // Chạm vào pet → phát hành động "chào" (wave) trong 3 giây.
    setState(() {
      _activeAction = PetAction.wave;
    });
    _startActionTimer();
    _ensureControllerFor(_resolvedState);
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

  const PetCharacterView({
    super.key,
    required this.baseState,
    this.action,
    this.actionToken = 0,
    this.size = 160,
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
    );
  }
}
