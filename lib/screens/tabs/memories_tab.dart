import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import '../../constants/mate_theme.dart';
import '../../models/couple_model.dart';
import '../../services/diary_service.dart';
import '../../services/cloudinary_service.dart';
import '../../utils/media_file.dart';
import '../../utils/media_preview.dart';
import '../../widgets/premium_gate_dialog.dart';

/// ============================================================
/// MemoriesTab - Tab 3: Khoảnh khắc & Album
///
/// Bố cục:
///   - Segmented Switcher: "Chụp ảnh" / "Kỷ niệm"
///   - "Chụp ảnh": Ảnh + Video + Caption + Gửi (upload Cloudinary)
///   - "Kỷ niệm":
///       · Card "Nhật ký trong ngày" (Firestore DiaryService)
///       · Album kỷ niệm: Timeline phân nhóm theo ngày
///
/// Firestore: couples/{coupleId}/moments/{momentId}
/// Storage  : Cloudinary — mate/{coupleId}/images | videos
/// ============================================================

class MemoriesTab extends StatefulWidget {
  final String coupleId;
  final String currentUserId;
  final CoupleData? coupleData;

  const MemoriesTab({
    super.key,
    required this.coupleId,
    required this.currentUserId,
    this.coupleData,
  });

  @override
  State<MemoriesTab> createState() => _MemoriesTabState();
}

class _MemoriesTabState extends State<MemoriesTab> {
  int _subIndex = 0; // 0 = Chụp ảnh, 1 = Kỷ niệm

  bool get _isPremium => widget.coupleData?.isPremium ?? false;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: MateColors.bgGradient),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // ── Top Header: Segmented Switcher ──
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: _SegmentedSwitcher(
                selected: _subIndex,
                onChanged: (v) => setState(() => _subIndex = v),
              ),
            ),

            // ── Content ──
            Expanded(
              child: _subIndex == 0
                  ? _CaptureView(
                      key: const ValueKey('capture'),
                      coupleId: widget.coupleId,
                      currentUserId: widget.currentUserId,
                      isPremium: _isPremium,
                    )
                  : _TimelineView(
                      key: const ValueKey('timeline'),
                      coupleId: widget.coupleId,
                      currentUserId: widget.currentUserId,
                      isPremium: _isPremium,
                      user1Name: widget.coupleData?.user1.name ?? 'Bạn 1',
                      user2Name: widget.coupleData?.user2.name ?? 'Bạn 2',
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================
// Segmented Switcher
// =============================================================

class _SegmentedSwitcher extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onChanged;

  const _SegmentedSwitcher({required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: MateColors.fieldBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: MateColors.border, width: 1.5),
      ),
      child: Row(children: [
        _Pill(label: 'Chụp ảnh', selected: selected == 0, onTap: () => onChanged(0)),
        const SizedBox(width: 4),
        _Pill(label: 'Kỷ niệm', selected: selected == 1, onTap: () => onChanged(1)),
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _Pill({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            gradient: selected ? MateColors.primaryGradient : null,
            borderRadius: BorderRadius.circular(18),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : MateColors.rose,
              fontSize: 14,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================
// View 1: Chụp ảnh / Video
// =============================================================

class _CaptureView extends StatefulWidget {
  final String coupleId;
  final String currentUserId;
  final bool isPremium;

  const _CaptureView({
    super.key,
    required this.coupleId,
    required this.currentUserId,
    required this.isPremium,
  });

  @override
  State<_CaptureView> createState() => _CaptureViewState();
}

class _CaptureViewState extends State<_CaptureView> {
  final _captionController = TextEditingController();
  final _picker = ImagePicker();

  XFile? _image;
  XFile? _video;
  bool _uploading = false;
  double _uploadProgress = 0.0;

  static const int _maxCaption = 200;
  static const int _freeVideoSeconds = 15;
  static const int _premiumVideoSeconds = 60;

  // [BUG-3] Giới hạn kích thước file
  static const int _maxImageBytes = 10 * 1024 * 1024;   // 10 MB
  static const int _maxVideoFreeBytes = 50 * 1024 * 1024;  // 50 MB
  static const int _maxVideoPremiumBytes = 200 * 1024 * 1024; // 200 MB

  @override
  void initState() {
    super.initState();
    _captionController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  // ---- Source picker ----
  //
  // [PREMIUM GATE] Tính năng "Quay / chọn video ngắn" là quyền lợi
  // Premium. User chưa mua Premium bị CHẶN ngay tại đây — không mở
  // picker, không cho ghi tọa độ. (Lớp bảo vệ thật sự vẫn nằm ở
  // Firestore Rules: không tạo được moment `type = 'video'` khi
  // cặp chưa bật Premium.)
  Future<void> _showSourcePicker({required bool isVideo}) async {
    if (isVideo && !widget.isPremium) {
      await _showPremiumGate();
      return;
    }

    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 40, height: 4,
            decoration: BoxDecoration(
                color: MateColors.border, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(height: 20),
          Text(
            isVideo ? 'Chọn video kỷ niệm' : 'Chọn ảnh khoảnh khắc',
            style: const TextStyle(
              color: MateColors.plum, fontSize: 18, fontWeight: FontWeight.w700,
            ),
          ),
          if (isVideo)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Tối đa $_premiumVideoSeconds giây, chất lượng cao',
                style: TextStyle(
                  color: widget.isPremium ? MateColors.online : MateColors.rose,
                  fontSize: 11.5,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(
              child: _SourceButton(
                icon: isVideo ? Icons.videocam_rounded : Icons.camera_alt_rounded,
                label: isVideo ? 'Quay video' : 'Chụp ảnh',
                onTap: () {
                  Navigator.pop(ctx);
                  _pickMedia(isVideo: isVideo, source: ImageSource.camera);
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _SourceButton(
                icon: isVideo ? Icons.video_library_rounded : Icons.photo_library_rounded,
                label: 'Thư viện',
                onTap: () {
                  Navigator.pop(ctx);
                  _pickMedia(isVideo: isVideo, source: ImageSource.gallery);
                },
              ),
            ),
          ]),
          SizedBox(height: MediaQuery.of(ctx).padding.bottom + 8),
        ]),
      ),
    );
  }

  /// Hienh hop thoai "nang cap Premium" cho tinh nang bi khoa.
  ///
  /// Tra ve true neu user da thanh cong don (premium da bat) => co the
  /// thu lai thao tac.
  Future<bool> _showPremiumGate() async {
    if (!mounted) return false;
    final paid = await PremiumGateDialog.show(
      context,
      title: 'Tính năng Premium 👑',
      message:
          'Quay và lưu video kỷ niệm là quyền lợi dành cho tài khoản '
          'MATE Premium.',
      coupleId: widget.coupleId,
    );
    if (!mounted) return false;
    if (paid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🎉 Premium đã kích hoạt! Bạn có thể quay video rồi 💕'),
          backgroundColor: MateColors.success,
        ),
      );
    }
    return paid;
  }

  Future<void> _pickMedia({
    required bool isVideo,
    required ImageSource source,
  }) async {
    // [PREMIUM GATE] Chặn ở tầng service (defense in depth) — kể cả khi
    // _pickMedia được gọi từ quick-action row.
    if (isVideo && !widget.isPremium) {
      await _showPremiumGate();
      return;
    }

    try {
      final maxSeconds = widget.isPremium ? _premiumVideoSeconds : _freeVideoSeconds;
      XFile? picked;
      if (isVideo) {
        picked = await _picker.pickVideo(
          source: source,
          maxDuration: Duration(seconds: maxSeconds),
        );
      } else {
        picked = await _picker.pickImage(source: source, imageQuality: 80);
      }

      if (picked == null || !mounted) return;

      // [FIX] Đọc kích thước file qua XFile.length() thay vì File.length().
      // `File` của dart:io không hoạt động trên web → "Unsupported operation".
      final fileSize = await picked.length();
      final maxBytes = isVideo
          ? (widget.isPremium ? _maxVideoPremiumBytes : _maxVideoFreeBytes)
          : _maxImageBytes;

      if (fileSize > maxBytes) {
        final maxMb = maxBytes ~/ (1024 * 1024);
        final fileMb = (fileSize / (1024 * 1024)).toStringAsFixed(1);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
              '${isVideo ? 'Video' : 'Ảnh'} quá lớn ($fileMb MB). Giới hạn ${maxMb} MB.',
            ),
            backgroundColor: MateColors.danger,
          ));
        }
        return;
      }

      setState(() {
        if (isVideo) {
          _video = picked;
          _image = null;
        } else {
          _image = picked;
          _video = null;
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể chọn ${isVideo ? 'video' : 'ảnh'}: $e')),
        );
      }
    }
  }

  void _clearImage() => setState(() => _image = null);
  void _clearVideo() => setState(() => _video = null);

  Future<void> _sendMoment() async {
    if (_image == null && _video == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hãy chọn ảnh hoặc video trước nhé!')),
      );
      return;
    }

    // [PREMIUM GATE] Chặn lúc GỬI — trường hợp user đã chọn video lúc
    // còn Premium, sau đó Premium hết hạn, hoặc bị chèn video từ state
    // cũ. Không cho upload video nếu không có Premium.
    if (_video != null && !widget.isPremium) {
      setState(() {
        _video = null;
        _image = null;
      });
      await _showPremiumGate();
      return;
    }

    setState(() {
      _uploading = true;
      _uploadProgress = 0.0;
    });

    // [BUG-10 fix] finally đảm bảo _uploading luôn được reset
    // dù widget bị unmount (IndexedStack giữ state)
    Object? _error;
    try {
      final isVideo = _video != null;
      // [FIX] Bọc XFile trong MediaFile (đa nền tảng) thay vì dart:io File.
      // File của dart:io throw "Unsupported operation" khi chạy trên web.
      final file = MediaFile(isVideo ? _video! : _image!);

      // Tạo momentId từ Firestore (auto-id)
      final momentRef = FirebaseFirestore.instance
          .collection('couples')
          .doc(widget.coupleId)
          .collection('moments')
          .doc();
      final momentId = momentRef.id;

      // [Cloudinary] Upload file — thay thế Firebase Storage
      final mediaUrl = await CloudinaryService.instance.uploadMedia(
        file: file,
        coupleId: widget.coupleId,
        momentId: momentId,
        isVideo: isVideo,
        onProgress: (p) {
          if (mounted) setState(() => _uploadProgress = p);
        },
      );

      // Ghi metadata vào Firestore
      await momentRef.set({
        'imageUrl': isVideo ? '' : mediaUrl,
        'videoUrl': isVideo ? mediaUrl : '',
        'type': isVideo ? 'video' : 'image',
        'caption': _captionController.text.trim(),
        'senderId': widget.currentUserId,
        'timestamp': FieldValue.serverTimestamp(),
        'hearts': <String>[],
        'premium': widget.isPremium && isVideo,
        // Lưu publicId để xóa Cloudinary asset khi cần
        'cloudinaryPublicId':
            'mate/${widget.coupleId}/${isVideo ? 'videos' : 'images'}/$momentId',
      });

      if (mounted) {
        setState(() {
          _image = null;
          _video = null;
          _captionController.clear();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('💕 Khoảnh khắc đã được lưu!'),
            backgroundColor: MateColors.pink,
          ),
        );
      }
    } catch (e) {
      _error = e;
    } finally {
      // Luôn reset _uploading — kể cả khi !mounted (IndexedStack giữ widget alive)
      if (mounted) {
        setState(() {
          _uploading = false;
          _uploadProgress = 0.0;
        });
        if (_error != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Lỗi gửi khoảnh khắc: $_error')),
          );
        }
      } else {
        _uploading = false;
        _uploadProgress = 0.0;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final captionLen = _captionController.text.characters.length;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Preview ──
          // [FIX] Truyền path (native: đường dẫn file, web: blob URL)
          // thay vì File của dart:io — widget preview tự chọn
          // implementation đúng theo nền tảng.
          if (_image != null)
            _ImagePreview(path: _image!.path, onClear: _clearImage)
          else if (_video != null)
            _VideoPreviewWidget(path: _video!.path, onClear: _clearVideo)
          else
            _EmptyPicker(
              onTapImage: () => _showSourcePicker(isVideo: false),
              onTapVideo: () => _showSourcePicker(isVideo: true),
              isPremium: widget.isPremium,
            ),

          const SizedBox(height: 14),

          // ── Upload progress bar ──
          if (_uploading)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Đang tải lên Cloudinary...',
                      style: TextStyle(
                        color: MateColors.plum,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${(_uploadProgress * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(
                        color: MateColors.pink,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: _uploadProgress,
                    backgroundColor: MateColors.border,
                    color: MateColors.pink,
                    minHeight: 6,
                  ),
                ),
                const SizedBox(height: 14),
              ],
            ),

          // ── Quick action row (khi đã chọn media) ──
          if (!_uploading && (_image != null || _video != null))
            Row(
              children: [
                Expanded(
                  child: _quickAction(
                    icon: Icons.swap_horiz_rounded,
                    label: 'Đổi ${_video != null ? 'video' : 'ảnh'}',
                    onTap: () => _showSourcePicker(isVideo: _video != null),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _quickAction(
                    icon: _video != null ? Icons.photo_outlined : Icons.videocam_outlined,
                    label: _video != null ? 'Chọn ảnh' : 'Chọn video',
                    onTap: () => _showSourcePicker(isVideo: _video == null),
                  ),
                ),
              ],
            ),

          const SizedBox(height: 16),

          // ── Caption ──
          _CaptionField(
            controller: _captionController,
            maxLength: _maxCaption,
            currentLength: captionLen,
          ),

          const SizedBox(height: 16),

          // ── Nút Gửi ──
          _SendButton(
            isUploading: _uploading,
            enabled: _image != null || _video != null,
            onPressed: _sendMoment,
          ),

          const SizedBox(height: 10),
          _PremiumHint(isPremium: widget.isPremium),
        ],
      ),
    );
  }

  Widget _quickAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: MateColors.fieldBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: MateColors.border, width: 1),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: MateColors.pink, size: 18),
            const SizedBox(width: 6),
            Text(label,
                style: const TextStyle(
                    color: MateColors.plum,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

// ----- Sub widgets cho Capture view -----

class _EmptyPicker extends StatelessWidget {
  final VoidCallback onTapImage;
  final VoidCallback onTapVideo;
  final bool isPremium;

  const _EmptyPicker({
    required this.onTapImage,
    required this.onTapVideo,
    required this.isPremium,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: MateColors.fieldBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: MateColors.border, width: 1.5),
      ),
      child: Column(
        children: [
          // Ảnh - khu vực chính
          GestureDetector(
            onTap: onTapImage,
            behavior: HitTestBehavior.opaque,
            child: Container(
              width: double.infinity,
              height: 240,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: const BoxDecoration(
                      gradient: MateColors.primaryGradient,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.add_photo_alternate_rounded,
                        color: Colors.white, size: 32),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Chọn ảnh khoảnh khắc',
                    style: TextStyle(
                        color: MateColors.plum,
                        fontSize: 15,
                        fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text('Từ camera hoặc thư viện của bạn',
                      style: TextStyle(
                          color: MateColors.rose.withAlpha(204), // ~80%
                          fontSize: 12)),
                ],
              ),
            ),
          ),
          Divider(color: MateColors.border, height: 1, indent: 16, endIndent: 16),
          // Video - hàng phụ
          InkWell(
            onTap: onTapVideo,
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(24),
              bottomRight: Radius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isPremium
                          ? MateColors.pink.withAlpha(38) // ~15%
                          : MateColors.fieldBg,
                      shape: BoxShape.circle,
                      border: Border.all(color: MateColors.border),
                    ),
                    child: Icon(
                      isPremium
                          ? Icons.videocam_rounded
                          : Icons.lock_outline_rounded,
                      color: isPremium ? MateColors.pink : MateColors.rose,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Quay / chọn video ngắn',
                              style: TextStyle(
                                color: MateColors.plum,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (!isPremium)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: MateColors.pinkDeep,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.lock_rounded,
                                        color: Colors.white, size: 9),
                                    SizedBox(width: 2),
                                    Text(
                                      'PRO',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isPremium
                              ? 'Tối đa 60 giây, chất lượng cao'
                              : 'Chỉ dành cho tài khoản Premium',
                          style: TextStyle(
                              color: MateColors.rose.withAlpha(204), // ~80%
                              fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: MateColors.rose),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImagePreview extends StatelessWidget {
  /// Native: đường dẫn file thật. Web: blob URL.
  final String path;
  final VoidCallback onClear;
  const _ImagePreview({required this.path, required this.onClear});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Container(
            width: double.infinity,
            height: 280,
            decoration: BoxDecoration(
              color: MateColors.fieldBg,
              border: Border.all(color: MateColors.border, width: 1.5),
              borderRadius: BorderRadius.circular(24),
            ),
            // [FIX] Dùng provider đa nền tảng:
            // native → FileImage, web → NetworkImage(blob URL).
            child: Image(
              image: buildLocalImageProvider(path),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Container(
                color: MateColors.fieldBg,
                alignment: Alignment.center,
                child: const Icon(Icons.broken_image,
                    size: 48, color: MateColors.rose),
              ),
            ),
          ),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: _PreviewActionButton(icon: Icons.close_rounded, onTap: onClear),
        ),
        Positioned(
          top: 8,
          left: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(230), // ~90%
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.image, size: 12, color: MateColors.pink),
                SizedBox(width: 4),
                Text('Ảnh',
                    style: TextStyle(
                        color: MateColors.plum,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// [BUG-1 fix] VideoPreview thực sự dùng video_player để hiển thị frame thực
class _VideoPreviewWidget extends StatefulWidget {
  /// Native: đường dẫn file thật. Web: blob URL.
  final String path;
  final VoidCallback onClear;
  const _VideoPreviewWidget({required this.path, required this.onClear});

  @override
  State<_VideoPreviewWidget> createState() => _VideoPreviewWidgetState();
}

class _VideoPreviewWidgetState extends State<_VideoPreviewWidget> {
  late VideoPlayerController _controller;
  bool _initialized = false;
  bool _playing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // [FIX] Controller đa nền tảng:
    // native → VideoPlayerController.file, web → networkUrl(blob URL).
    // VideoPlayerController.file trên web ném lỗi
    // "web implementation of video_player cannot play local files".
    _controller = buildLocalVideoController(widget.path);
    _initialize();
    _controller.addListener(_onPlayerUpdate);
  }

  Future<void> _initialize() async {
    try {
      await _controller.initialize();
      if (!mounted) return;
      setState(() => _initialized = true);
      // Dừng ở frame đầu — không tự phát
      await _controller.seekTo(Duration.zero);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Không thể phát video này.');
    }
  }

  void _onPlayerUpdate() {
    if (mounted) {
      final isPlaying = _controller.value.isPlaying;
      if (isPlaying != _playing) setState(() => _playing = isPlaying);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onPlayerUpdate);
    _controller.dispose();
    super.dispose();
  }

  void _togglePlay() {
    if (_playing) {
      _controller.pause();
    } else {
      _controller.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Container(
            width: double.infinity,
            height: 280,
            color: Colors.black,
            child: _initialized
                ? AspectRatio(
                    aspectRatio: _controller.value.aspectRatio,
                    child: VideoPlayer(_controller),
                  )
                : Container(
                    color: Colors.black,
                    alignment: Alignment.center,
                    child: _error != null
                        // Lỗi phát video → hiện thông báo + nút thử lại.
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.videocam_off,
                                    color: Colors.white70, size: 36),
                                const SizedBox(height: 8),
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : const SizedBox(
                            width: 32,
                            height: 32,
                            child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2,
                            ),
                          ),
                  ),
          ),
        ),
        // Play/Pause overlay
        if (_initialized)
          Positioned.fill(
            child: GestureDetector(
              onTap: _togglePlay,
              behavior: HitTestBehavior.opaque,
              child: AnimatedOpacity(
                opacity: _playing ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 200),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(242), // ~95%
                      shape: BoxShape.circle,
                      boxShadow: MateShadows.soft,
                    ),
                    child: const Icon(Icons.play_arrow_rounded,
                        color: MateColors.pinkDeep, size: 36),
                  ),
                ),
              ),
            ),
          ),
        // Video progress
        if (_initialized)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: VideoProgressIndicator(
              _controller,
              allowScrubbing: true,
              colors: const VideoProgressColors(
                playedColor: MateColors.pink,
                bufferedColor: Colors.white30,
                backgroundColor: Colors.black26,
              ),
            ),
          ),
        // Clear button
        Positioned(
          top: 8,
          right: 8,
          child: _PreviewActionButton(icon: Icons.close_rounded, onTap: widget.onClear),
        ),
        // Label
        Positioned(
          top: 8,
          left: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(230), // ~90%
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.videocam, size: 12, color: MateColors.pink),
                SizedBox(width: 4),
                Text('Video',
                    style: TextStyle(
                        color: MateColors.plum,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PreviewActionButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _PreviewActionButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: const BoxDecoration(
          color: Colors.black54,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: 18),
      ),
    );
  }
}

class _CaptionField extends StatelessWidget {
  final TextEditingController controller;
  final int maxLength;
  final int currentLength;
  const _CaptionField({
    required this.controller,
    required this.maxLength,
    required this.currentLength,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        TextField(
          controller: controller,
          maxLines: 3,
          // [QA-3] Dùng maxLength để vẫn có enforce nhưng ẩn counter mặc định
          // Characters.length đếm đúng emoji; TextField.maxLength đếm code units
          // → có thể lệch nhẹ với emoji nhiều code-unit, nhưng acceptable.
          maxLength: maxLength,
          decoration: InputDecoration(
            hintText: 'Viết gì đó về khoảnh khắc này...',
            hintStyle: TextStyle(color: MateColors.rose.withAlpha(153)), // ~60%
            filled: true,
            fillColor: MateColors.fieldBg,
            counterText: '', // ẩn counter mặc định — dùng counter riêng bên dưới
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(MateRadius.field),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(MateRadius.field),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(MateRadius.field),
              borderSide: const BorderSide(color: MateColors.pink, width: 1.5),
            ),
            contentPadding: const EdgeInsets.all(16),
          ),
          style: const TextStyle(color: MateColors.plum, fontSize: 15),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6, right: 4),
          child: Text(
            '$currentLength/$maxLength ký tự',
            style: TextStyle(
              color: currentLength > maxLength * 0.9
                  ? MateColors.pinkDeep
                  : MateColors.rose,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _SendButton extends StatelessWidget {
  final bool isUploading;
  final bool enabled;
  final VoidCallback onPressed;
  const _SendButton({
    required this.isUploading,
    required this.enabled,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: enabled ? MateColors.primaryGradient : null,
          color: enabled ? null : MateColors.fieldBg,
          borderRadius: BorderRadius.circular(27),
          boxShadow: enabled ? MateShadows.cta : null,
        ),
        child: ElevatedButton(
          onPressed: isUploading || !enabled ? null : onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.transparent,
            shadowColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(27)),
          ),
          child: isUploading
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.favorite_rounded,
                        color: enabled ? Colors.white : MateColors.rose, size: 22),
                    const SizedBox(width: 8),
                    Text(
                      'Gửi khoảnh khắc',
                      style: TextStyle(
                          color: enabled ? Colors.white : MateColors.rose,
                          fontSize: 16,
                          fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _PremiumHint extends StatelessWidget {
  final bool isPremium;
  const _PremiumHint({required this.isPremium});

  @override
  Widget build(BuildContext context) {
    if (isPremium) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.verified_rounded, size: 14, color: MateColors.online),
          const SizedBox(width: 6),
          Text(
            'Bạn đang dùng gói Premium — video chất lượng cao đã mở khóa',
            style: TextStyle(
                color: MateColors.online.withAlpha(242), // ~95%
                fontSize: 11,
                fontWeight: FontWeight.w600),
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.lock_outline, size: 12, color: MateColors.rose),
        const SizedBox(width: 4),
        Text(
          'Nâng cấp Premium để quay video dài hơn & chất lượng cao',
          style: TextStyle(
              color: MateColors.rose.withAlpha(217), // ~85%
              fontSize: 11.5,
              fontWeight: FontWeight.w500),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _SourceButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SourceButton({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 20),
        decoration: BoxDecoration(
          color: MateColors.cream,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: MateColors.border),
        ),
        child: Column(children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              gradient: MateColors.primaryGradient,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 28),
          ),
          const SizedBox(height: 8),
          Text(label,
              style: const TextStyle(
                  color: MateColors.plum,
                  fontSize: 13,
                  fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

// =============================================================
// View 2: Kỷ niệm - Album + Daily Diary
// =============================================================

// [BUG-5 fix] Chuyển thành StatefulWidget để stream được tạo 1 lần trong initState
class _TimelineView extends StatefulWidget {
  final String coupleId;
  final String currentUserId;
  final bool isPremium;
  final String user1Name;
  final String user2Name;

  const _TimelineView({
    super.key,
    required this.coupleId,
    required this.currentUserId,
    required this.isPremium,
    required this.user1Name,
    required this.user2Name,
  });

  @override
  State<_TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<_TimelineView> {
  // [BUG-5 fix] Stream được tạo 1 lần — không tạo lại mỗi build()
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _momentsStream;

  @override
  void initState() {
    super.initState();
    _momentsStream = FirebaseFirestore.instance
        .collection('couples')
        .doc(widget.coupleId)
        .collection('moments')
        .orderBy('timestamp', descending: true)
        .snapshots();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _momentsStream,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(
              child: CircularProgressIndicator(color: MateColors.pink));
        }
        if (snap.hasError) {
          return Center(
            child: Text('Lỗi: ${snap.error}',
                style: const TextStyle(color: MateColors.rose)),
          );
        }
        final moments = snap.data?.docs ?? [];

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            // ── 1. Nhật ký trong ngày ──
            _DailyDiarySection(isPremium: widget.isPremium, coupleId: widget.coupleId),

            const SizedBox(height: 18),

            // ── 2. Album header ──
            Row(
              children: [
                Container(
                  width: 32, height: 32,
                  decoration: const BoxDecoration(
                    gradient: MateColors.primaryGradient,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Text('💕', style: TextStyle(fontSize: 16)),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Album kỷ niệm của chúng mình',
                    style: TextStyle(
                      color: MateColors.plum,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '${moments.length} ảnh',
                  style: TextStyle(
                    color: MateColors.rose.withAlpha(204), // ~80%
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // ── 3. Timeline phân nhóm theo ngày ──
            if (moments.isEmpty)
              const _EmptyAlbum()
            else
              _buildGroupedTimeline(moments),
          ],
        );
      },
    );
  }

  // [BUG-7 fix] Bỏ sort thủ công — Firestore đã sort theo timestamp descending.
  // Chỉ group theo ngày từ data đã có thứ tự đúng.
  // [QA-5 fix] Bỏ BuildContext parameter không cần thiết.
  Widget _buildGroupedTimeline(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> moments,
  ) {
    // Group theo ngày (data đã được Firestore sort: mới → cũ)
    final groups = <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};
    final order = <String>[];

    for (final m in moments) {
      final t = (m.data()['timestamp'] as Timestamp?)?.toDate();
      final key = t == null
          ? 'Chưa rõ'
          : '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
      if (!groups.containsKey(key)) {
        groups[key] = [];
        order.add(key);
      }
      groups[key]!.add(m);
    }

    final widgets = <Widget>[];
    for (final key in order) {
      final list = groups[key]!;
      final firstTs = (list.first.data()['timestamp'] as Timestamp?)?.toDate();
      widgets.add(_DayHeader(date: firstTs, count: list.length));
      widgets.add(const SizedBox(height: 10));

      if (list.length == 1) {
        widgets.add(_MomentCard(
          data: list.first.data(),
          momentId: list.first.id,
          coupleId: widget.coupleId,
          currentUserId: widget.currentUserId,
          user1Name: widget.user1Name,
          user2Name: widget.user2Name,
        ));
      } else {
        widgets.add(_MomentGrid(
          moments: list,
          coupleId: widget.coupleId,
          currentUserId: widget.currentUserId,
          user1Name: widget.user1Name,
          user2Name: widget.user2Name,
        ));
      }
      widgets.add(const SizedBox(height: 18));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: widgets);
  }
}

// ----- Day header -----
class _DayHeader extends StatelessWidget {
  final DateTime? date;
  final int count;
  const _DayHeader({required this.date, required this.count});

  @override
  Widget build(BuildContext context) {
    if (date == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text('Chưa rõ ngày',
            style: TextStyle(
                color: MateColors.rose.withAlpha(204), // ~80%
                fontSize: 12,
                fontWeight: FontWeight.w600)),
      );
    }
    final today = DateTime.now();
    final isToday = date!.year == today.year &&
        date!.month == today.month &&
        date!.day == today.day;
    final yesterday = today.subtract(const Duration(days: 1));
    final isYesterday = date!.year == yesterday.year &&
        date!.month == yesterday.month &&
        date!.day == yesterday.day;

    final String label;
    if (isToday) {
      label = 'Hôm nay';
    } else if (isYesterday) {
      label = 'Hôm qua';
    } else {
      label =
          '${date!.day.toString().padLeft(2, '0')}/${date!.month.toString().padLeft(2, '0')}/${date!.year}';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 8, height: 8,
            decoration: const BoxDecoration(
              gradient: MateColors.primaryGradient,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(label,
              style: const TextStyle(
                color: MateColors.plum,
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
              )),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 1, color: MateColors.border)),
          const SizedBox(width: 8),
          Text('$count khoảnh khắc',
              style: TextStyle(
                  color: MateColors.rose.withAlpha(217), // ~85%
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

// ----- Single moment card -----
class _MomentCard extends StatelessWidget {
  final Map<String, dynamic> data;
  final String momentId;
  final String coupleId;
  final String currentUserId;
  final String user1Name;
  final String user2Name;

  const _MomentCard({
    required this.data,
    required this.momentId,
    required this.coupleId,
    required this.currentUserId,
    required this.user1Name,
    required this.user2Name,
  });

  @override
  Widget build(BuildContext context) {
    final imageUrl = data['imageUrl'] as String? ?? '';
    final videoUrl = data['videoUrl'] as String? ?? '';
    final caption = data['caption'] as String? ?? '';
    final senderId = data['senderId'] as String? ?? '';
    final timestamp = (data['timestamp'] as Timestamp?)?.toDate();
    final hearts = (data['hearts'] as List<dynamic>?)?.cast<String>() ?? [];
    final hasHearted = hearts.contains(currentUserId);
    final isVideo = (data['type'] as String?) == 'video' || videoUrl.isNotEmpty;

    final isUser1 = senderId == currentUserId;
    final senderName = isUser1 ? user1Name : user2Name;

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: MateColors.cardBg,
        borderRadius: BorderRadius.circular(MateRadius.cardLg),
        boxShadow: MateShadows.soft,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (imageUrl.isNotEmpty || videoUrl.isNotEmpty)
            GestureDetector(
              onTap: () => _openViewer(context,
                  imageUrl: imageUrl, videoUrl: videoUrl, isVideo: isVideo),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (imageUrl.isNotEmpty)
                      // [BUG-4 fix] Dùng tên param khác nhau: context, error, stackTrace
                      Image.network(imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => Container(
                                color: MateColors.fieldBg,
                                child: const Icon(Icons.broken_image,
                                    size: 48, color: MateColors.rose),
                              ))
                    else
                      Container(
                        color: Colors.black,
                        alignment: Alignment.center,
                        child: const Icon(Icons.videocam_rounded,
                            color: Colors.white, size: 48),
                      ),
                    if (isVideo)
                      Container(
                        color: Colors.black26,
                        alignment: Alignment.center,
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(235), // ~92%
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.play_arrow_rounded,
                              color: MateColors.pinkDeep, size: 30),
                        ),
                      ),
                  ],
                ),
              ),
            ),

          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      gradient: MateColors.heroGradient,
                      shape: BoxShape.circle,
                      boxShadow: MateShadows.avatar,
                    ),
                    child: Center(
                      child: Text(
                        senderName.isNotEmpty ? senderName[0].toUpperCase() : '?',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 16),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(senderName,
                              style: const TextStyle(
                                  color: MateColors.plum,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14)),
                          if (timestamp != null)
                            Text(_timeAgo(timestamp),
                                style: TextStyle(
                                    color: MateColors.rose.withAlpha(179), // ~70%
                                    fontSize: 11)),
                        ]),
                  ),
                ]),
                if (caption.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(caption,
                      style: const TextStyle(
                          color: MateColors.plum, fontSize: 14, height: 1.4)),
                ],
                const SizedBox(height: 12),
                _HeartButton(
                  hasHearted: hasHearted,
                  count: hearts.length,
                  onTap: () => _toggleHeart(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // [BUG-2 fix] Dùng arrayUnion/arrayRemove — atomic, không race condition
  Future<void> _toggleHeart(BuildContext context) async {
    final ref = FirebaseFirestore.instance
        .collection('couples')
        .doc(coupleId)
        .collection('moments')
        .doc(momentId);
    final coupleRef =
        FirebaseFirestore.instance.collection('couples').doc(coupleId);

    final hearts = (data['hearts'] as List<dynamic>?)?.cast<String>() ?? [];
    final alreadyHearted = hearts.contains(currentUserId);

    try {
      // WriteBatch: atomic update cả moment + couple intimacy
      final batch = FirebaseFirestore.instance.batch();
      if (alreadyHearted) {
        batch.update(ref, {
          'hearts': FieldValue.arrayRemove([currentUserId]),
        });
        batch.update(coupleRef, {
          'intimacyScore': FieldValue.increment(-2),
        });
      } else {
        batch.update(ref, {
          'hearts': FieldValue.arrayUnion([currentUserId]),
        });
        batch.update(coupleRef, {
          'intimacyScore': FieldValue.increment(2),
        });
      }
      await batch.commit();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi: $e')),
        );
      }
    }
  }

  void _openViewer(BuildContext context,
      {required String imageUrl,
      required String videoUrl,
      required bool isVideo}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _MediaViewer(
          imageUrl: imageUrl,
          videoUrl: videoUrl,
          isVideo: isVideo,
        ),
      ),
    );
  }
}

// ----- Grid cho nhiều ảnh trong cùng ngày -----
class _MomentGrid extends StatelessWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> moments;
  final String coupleId;
  final String currentUserId;
  final String user1Name;
  final String user2Name;

  const _MomentGrid({
    required this.moments,
    required this.coupleId,
    required this.currentUserId,
    required this.user1Name,
    required this.user2Name,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: moments.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 0.85,
      ),
      itemBuilder: (context, i) {
        final m = moments[i];
        final imageUrl = m.data()['imageUrl'] as String? ?? '';
        final videoUrl = m.data()['videoUrl'] as String? ?? '';
        final caption = m.data()['caption'] as String? ?? '';
        final isVideo =
            (m.data()['type'] as String?) == 'video' || videoUrl.isNotEmpty;
        return GestureDetector(
          onTap: () {
            Navigator.of(context).push(MaterialPageRoute(
              fullscreenDialog: true,
              builder: (_) => _MediaViewer(
                imageUrl: imageUrl,
                videoUrl: videoUrl,
                isVideo: isVideo,
              ),
            ));
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (imageUrl.isNotEmpty)
                  // [BUG-4 fix] param names khác nhau
                  Image.network(imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                            color: MateColors.fieldBg,
                            child: const Icon(Icons.broken_image,
                                color: MateColors.rose, size: 28),
                          ))
                else
                  Container(
                    color: Colors.black,
                    alignment: Alignment.center,
                    child: const Icon(Icons.videocam, color: Colors.white, size: 28),
                  ),
                if (isVideo)
                  const Center(
                    child: Icon(Icons.play_circle_filled,
                        color: Colors.white, size: 32),
                  ),
                if (caption.isNotEmpty)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 4),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            Colors.black.withAlpha(140), // ~55%
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                      child: Text(
                        caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ----- Heart button -----
class _HeartButton extends StatelessWidget {
  final bool hasHearted;
  final int count;
  final VoidCallback onTap;
  const _HeartButton({
    required this.hasHearted,
    required this.count,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: hasHearted
              ? MateColors.pink.withAlpha(31) // ~12% [QA-4 fix]
              : MateColors.subtlePink,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: hasHearted ? MateColors.pink : MateColors.border,
            width: 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Icon(
                hasHearted ? Icons.favorite : Icons.favorite_border,
                key: ValueKey(hasHearted),
                color: hasHearted ? MateColors.pinkDeep : MateColors.rose,
                size: 20,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              hasHearted ? 'Đã thả tim' : 'Thả tim',
              style: TextStyle(
                color: hasHearted ? MateColors.pinkDeep : MateColors.rose,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (count > 0) ...[
              const SizedBox(width: 4),
              Text('$count',
                  style: const TextStyle(color: MateColors.rose, fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }
}

// ----- Empty state -----
class _EmptyAlbum extends StatelessWidget {
  const _EmptyAlbum();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 20),
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      decoration: BoxDecoration(
        color: MateColors.cardBg,
        borderRadius: BorderRadius.circular(MateRadius.cardLg),
        border: Border.all(color: MateColors.border),
        boxShadow: MateShadows.soft,
      ),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: const BoxDecoration(
              gradient: MateColors.primaryGradient,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: const Icon(Icons.photo_library_outlined,
                color: Colors.white, size: 40),
          ),
          const SizedBox(height: 14),
          const Text(
            'Chưa có kỷ niệm nào',
            style: TextStyle(
              color: MateColors.plum,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Hãy gửi khoảnh khắc đầu tiên của hai bạn!',
            style: TextStyle(
                color: MateColors.rose.withAlpha(217), // ~85%
                fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

// ----- Full-screen media viewer -----
// [BUG-1 fix] Video viewer thực sự phát video qua video_player
class _MediaViewer extends StatefulWidget {
  final String imageUrl;
  final String videoUrl;
  final bool isVideo;
  const _MediaViewer({
    required this.imageUrl,
    required this.videoUrl,
    required this.isVideo,
  });

  @override
  State<_MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<_MediaViewer> {
  VideoPlayerController? _videoController;
  bool _videoInitialized = false;
  bool _videoPlaying = false;

  @override
  void initState() {
    super.initState();
    if (widget.isVideo && widget.videoUrl.isNotEmpty) {
      _videoController = VideoPlayerController.networkUrl(
        Uri.parse(widget.videoUrl),
      );
      _videoController!.initialize().then((_) {
        if (mounted) {
          setState(() => _videoInitialized = true);
          _videoController!.play();
          _videoPlaying = true;
        }
      });
      _videoController!.addListener(_onVideoUpdate);
    }
  }

  void _onVideoUpdate() {
    if (mounted) {
      final playing = _videoController?.value.isPlaying ?? false;
      if (playing != _videoPlaying) setState(() => _videoPlaying = playing);
    }
  }

  @override
  void dispose() {
    _videoController?.removeListener(_onVideoUpdate);
    _videoController?.dispose();
    super.dispose();
  }

  void _toggleVideo() {
    if (_videoController == null) return;
    if (_videoPlaying) {
      _videoController!.pause();
    } else {
      _videoController!.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
      ),
      body: Center(
        child: widget.isVideo
            ? _buildVideoPlayer()
            : _buildImageViewer(),
      ),
    );
  }

  Widget _buildVideoPlayer() {
    if (widget.videoUrl.isEmpty) {
      return const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.videocam_off_rounded, color: Colors.white54, size: 64),
          SizedBox(height: 8),
          Text('Video chưa sẵn sàng',
              style: TextStyle(color: Colors.white54, fontSize: 14)),
        ],
      );
    }

    if (!_videoInitialized) {
      return const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(color: MateColors.pink),
          SizedBox(height: 12),
          Text('Đang tải video...', style: TextStyle(color: Colors.white54)),
        ],
      );
    }

    return GestureDetector(
      onTap: _toggleVideo,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AspectRatio(
            aspectRatio: _videoController!.value.aspectRatio,
            child: VideoPlayer(_videoController!),
          ),
          // Play/pause overlay
          AnimatedOpacity(
            opacity: _videoPlaying ? 0.0 : 1.0,
            duration: const Duration(milliseconds: 200),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.black.withAlpha(140),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.play_arrow_rounded,
                  color: Colors.white, size: 48),
            ),
          ),
          // Progress bar ở đáy
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: VideoProgressIndicator(
              _videoController!,
              allowScrubbing: true,
              colors: const VideoProgressColors(
                playedColor: MateColors.pink,
                bufferedColor: Colors.white30,
                backgroundColor: Colors.white10,
              ),
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImageViewer() {
    if (widget.imageUrl.isEmpty) {
      return const Icon(Icons.broken_image, color: Colors.white54, size: 64);
    }
    return InteractiveViewer(
      child: Image.network(
        widget.imageUrl,
        fit: BoxFit.contain,
        // [BUG-4 fix] param names khác nhau
        errorBuilder: (context, error, stackTrace) => const Icon(
          Icons.broken_image,
          color: Colors.white54,
          size: 64,
        ),
      ),
    );
  }
}

// ----- Time ago util -----
String _timeAgo(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inDays > 0) return '${diff.inDays} ngày trước';
  if (diff.inHours > 0) return '${diff.inHours} giờ trước';
  if (diff.inMinutes > 0) return '${diff.inMinutes} phút trước';
  return 'Vừa xong';
}

// =============================================================
// Daily Diary (Nhật ký trong ngày) - Kết nối Firestore DiaryService
// =============================================================

class _DailyDiarySection extends StatelessWidget {
  final bool isPremium;
  final String coupleId;
  const _DailyDiarySection({required this.isPremium, required this.coupleId});

  // [QA-8 fix] Dùng DiaryService.todayKey() thay vì duplicate
  static String _formatDisplayDate(String dateKey) {
    final parts = dateKey.split('-');
    if (parts.length == 3) {
      return '${parts[2]}/${parts[1]}/${parts[0]}';
    }
    return dateKey;
  }

  static String _getMoodEmoji(String? mood) {
    switch (mood) {
      case 'love':    return '🥰';
      case 'happy':   return '😊';
      case 'sad':     return '😢';
      case 'angry':   return '😤';
      case 'neutral': return '😐';
      default:        return '💕';
    }
  }

  @override
  Widget build(BuildContext context) {
    // [QA-8 fix] Dùng DiaryService.todayKey()
    final todayKey = DiaryService.todayKey();

    return StreamBuilder<List<DiaryEntry>>(
      stream: DiaryService.instance.watchDiaries(coupleId),
      builder: (context, snapshot) {
        final diaries = snapshot.data ?? [];

        // [BUG-8 fix] Dùng firstWhere thay vì linear for-loop thủ công
        DiaryEntry? todayEntry;
        try {
          todayEntry = diaries.firstWhere((d) => d.dateKey == todayKey);
        } catch (_) {
          todayEntry = null;
        }
        final pastEntries = diaries.where((d) => d.dateKey != todayKey).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TodayDiaryCard(
              coupleId: coupleId,
              todayKey: todayKey,
              entry: todayEntry,
              isPremium: isPremium,
            ),

            if (pastEntries.isNotEmpty) ...[
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(
                  children: [
                    const Text('📖', style: TextStyle(fontSize: 14)),
                    const SizedBox(width: 6),
                    Text(
                      'Nhật ký đã qua (${pastEntries.length})',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: MateColors.plum,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              ...pastEntries.take(5).map(
                (e) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _PastDiaryTile(coupleId: coupleId, entry: e),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _TodayDiaryCard extends StatelessWidget {
  final String coupleId;
  final String todayKey;
  final DiaryEntry? entry;
  final bool isPremium;

  const _TodayDiaryCard({
    required this.coupleId,
    required this.todayKey,
    required this.entry,
    required this.isPremium,
  });

  @override
  Widget build(BuildContext context) {
    final hasEntry = entry != null && entry!.text.trim().isNotEmpty;
    final emoji = hasEntry
        ? _DailyDiarySection._getMoodEmoji(entry!.mood)
        : '✍️';

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFB1CB), Color(0xFFFFD8E4)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(MateRadius.cardLg),
        boxShadow: MateShadows.soft,
      ),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(230), // ~90%
              borderRadius: BorderRadius.circular(18),
              boxShadow: MateShadows.soft,
            ),
            alignment: Alignment.center,
            child: Text(emoji, style: const TextStyle(fontSize: 34)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Text('🎬', style: TextStyle(fontSize: 13)),
                    const SizedBox(width: 4),
                    const Flexible(
                      child: Text(
                        'Nhật ký hôm nay',
                        style: TextStyle(
                          color: MateColors.plum,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: MateColors.pinkDeep,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: const Text(
                        'CLOUD',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  hasEntry
                      ? entry!.text
                      : 'Cùng ghi lại cảm xúc và khoảnh khắc ngày hôm nay...',
                  style: TextStyle(
                    color: MateColors.plum.withAlpha(204), // ~80%
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () => _openDiaryDialog(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: MateShadows.soft,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          hasEntry ? Icons.edit_note_rounded : Icons.add_rounded,
                          size: 16,
                          color: MateColors.pinkDeep,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          hasEntry ? 'Xem / Sửa nhật ký' : 'Viết nhật ký ngay',
                          style: const TextStyle(
                            color: MateColors.pinkDeep,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openDiaryDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => _DiaryEditDialog(
        coupleId: coupleId,
        dateKey: todayKey,
        initialText: entry?.text ?? '',
        initialMood: entry?.mood ?? 'love',
      ),
    );
  }
}

class _PastDiaryTile extends StatelessWidget {
  final String coupleId;
  final DiaryEntry entry;

  const _PastDiaryTile({
    required this.coupleId,
    required this.entry,
  });

  @override
  Widget build(BuildContext context) {
    final emoji = _DailyDiarySection._getMoodEmoji(entry.mood);
    final dateStr = _DailyDiarySection._formatDisplayDate(entry.dateKey);

    return InkWell(
      onTap: () {
        showDialog(
          context: context,
          builder: (_) => _DiaryEditDialog(
            coupleId: coupleId,
            dateKey: entry.dateKey,
            initialText: entry.text,
            initialMood: entry.mood ?? 'love',
          ),
        );
      },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: MateColors.border),
          boxShadow: MateShadows.soft,
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: const Color(0xFFFCE7F3),
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Text(emoji, style: const TextStyle(fontSize: 22)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dateStr,
                    style: const TextStyle(
                      color: MateColors.plum,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    entry.text.isNotEmpty ? entry.text : '(Trống)',
                    style: TextStyle(
                      color: MateColors.plum.withAlpha(166), // ~65%
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios_rounded,
                size: 14, color: MateColors.rose),
          ],
        ),
      ),
    );
  }
}

class _DiaryEditDialog extends StatefulWidget {
  final String coupleId;
  final String dateKey;
  final String initialText;
  final String initialMood;

  const _DiaryEditDialog({
    required this.coupleId,
    required this.dateKey,
    required this.initialText,
    required this.initialMood,
  });

  @override
  State<_DiaryEditDialog> createState() => _DiaryEditDialogState();
}

class _DiaryEditDialogState extends State<_DiaryEditDialog> {
  late final TextEditingController _textCtrl;
  late String _selectedMood;
  bool _saving = false;

  static const _moods = [
    {'id': 'love',    'emoji': '🥰', 'label': 'Yêu thương'},
    {'id': 'happy',   'emoji': '😊', 'label': 'Vui vẻ'},
    {'id': 'neutral', 'emoji': '😐', 'label': 'Bình thường'},
    {'id': 'sad',     'emoji': '😢', 'label': 'Buồn'},
    {'id': 'angry',   'emoji': '😤', 'label': 'Bực mình'},
  ];

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.initialText);
    _selectedMood = widget.initialMood;
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng nhập nội dung nhật ký.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await DiaryService.instance.saveDiary(
        widget.coupleId,
        dateKey: widget.dateKey,
        text: text,
        mood: _selectedMood,
      );
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã lưu nhật ký vào đám mây 💕'),
            backgroundColor: MateColors.success, // [QA-9 fix]
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Lỗi lưu nhật ký: $e'),
            backgroundColor: MateColors.danger, // [QA-9 fix]
          ),
        );
      }
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa nhật ký?'),
        content: const Text('Bạn có chắc muốn xóa nhật ký của ngày này không?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: MateColors.danger), // [QA-9 fix]
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Xóa', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _saving = true);
    try {
      await DiaryService.instance.deleteDiary(widget.coupleId, widget.dateKey);
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã xóa nhật ký.')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Lỗi xóa nhật ký: $e'),
            backgroundColor: MateColors.danger, // [QA-9 fix]
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateDisplay = _DailyDiarySection._formatDisplayDate(widget.dateKey);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Nhật ký $dateDisplay',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: MateColors.plum,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'Tâm trạng hôm nay:',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: MateColors.plum,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: _moods.map((m) {
                  final isSelected = _selectedMood == m['id'];
                  return GestureDetector(
                    onTap: () => setState(() => _selectedMood = m['id'] as String),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFFFCE7F3)
                            : Colors.transparent,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected ? MateColors.pinkDeep : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: Text(m['emoji'] as String,
                          style: const TextStyle(fontSize: 26)),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              const Text(
                'Cùng ghi lại cảm xúc:',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: MateColors.plum,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _textCtrl,
                maxLines: 5,
                decoration: InputDecoration(
                  hintText: 'Hôm nay của hai bạn thế nào?...',
                  hintStyle: TextStyle(
                      color: MateColors.plum.withAlpha(102)), // ~40%
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: MateColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide:
                        const BorderSide(color: MateColors.pink, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  if (widget.initialText.isNotEmpty) ...[
                    IconButton(
                      onPressed: _saving ? null : _delete,
                      icon: const Icon(Icons.delete_outline_rounded,
                          color: MateColors.danger), // [QA-9 fix]
                      tooltip: 'Xóa nhật ký',
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: MateColors.pink,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(MateRadius.pill),
                        ),
                      ),
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Lưu nhật ký',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
