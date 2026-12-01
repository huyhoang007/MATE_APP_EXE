// ChatAudioPlayer
//
// Widget phat tin nhan thoai trong chat.
// Dung just_audio de phat file audio tu Cloudinary.

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../constants/mate_theme.dart';

/// Player tin nhan thoai.
///
/// [url]       : duong dan audio (https)
/// [durationMs]: thoi luong (ms) de ve thanh waveform
/// [isMe]      : tin cua toi (doi mau nen) hay cua nguoi yeu
class ChatAudioPlayer extends StatefulWidget {
  final String url;
  final int durationMs;
  final bool isMe;

  const ChatAudioPlayer({
    super.key,
    required this.url,
    required this.durationMs,
    this.isMe = false,
  });

  @override
  State<ChatAudioPlayer> createState() => _ChatAudioPlayerState();
}

class _ChatAudioPlayerState extends State<ChatAudioPlayer> {
  final AudioPlayer _player = AudioPlayer();
  bool _isPlaying = false;
  bool _isLoading = true;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      await _player.setUrl(widget.url);
      if (!mounted) return;
      setState(() {
        _duration = _player.duration ?? Duration.zero;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }

    _player.positionStream.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);
    });

    _player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _isPlaying = state.playing;
        if (state.processingState == ProcessingState.completed) {
          _player.seek(Duration.zero);
          _player.pause();
        }
      });
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Duration get _total => _duration > Duration.zero
      ? _duration
      : Duration(milliseconds: widget.durationMs);

  double get _progress {
    final total = _total.inMilliseconds;
    if (total <= 0) return 0;
    return (_position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  String _fmt(Duration d) {
    final s = d.inSeconds;
    final mm = (s ~/ 60).toString().padLeft(2, '0');
    final ss = (s % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  Future<void> _toggle() async {
    if (_isLoading) return;
    if (_isPlaying) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.isMe ? Colors.white : MateColors.pink;
    final trackColor = widget.isMe
        ? Colors.white.withAlpha(90)
        : MateColors.rose.withAlpha(60);

    return SizedBox(
      width: 210,
      child: Row(
        children: [
          GestureDetector(
            onTap: _toggle,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: widget.isMe
                    ? Colors.white.withAlpha(46)
                    : MateColors.pink.withAlpha(26),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: _isLoading
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                      ),
                    )
                  : Icon(
                      _isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 20,
                      color: accent,
                    ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Thanh tien do.
                LayoutBuilder(
                  builder: (context, constraints) {
                    final barWidth = constraints.maxWidth;
                    return GestureDetector(
                      onTapDown: (details) {
                        if (_total.inMilliseconds <= 0) return;
                        final ratio =
                            (details.localPosition.dx / barWidth).clamp(0.0, 1.0);
                        _player.seek(
                          Duration(
                            milliseconds:
                                (_total.inMilliseconds * ratio).round(),
                          ),
                        );
                      },
                      child: SizedBox(
                        height: 18,
                        child: Stack(
                          alignment: Alignment.centerLeft,
                          children: [
                            Container(
                              height: 4,
                              decoration: BoxDecoration(
                                color: trackColor,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            FractionallySizedBox(
                              widthFactor: _progress,
                              child: Container(
                                height: 4,
                                decoration: BoxDecoration(
                                  color: accent,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                            // Diem dau phat.
                            Positioned(
                              left: (_progress * (barWidth - 8))
                                  .clamp(0.0, barWidth - 8),
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 2),
                Text(
                  '${_fmt(_position)} / ${_fmt(_total)}',
                  style: TextStyle(
                    color: widget.isMe
                        ? Colors.white.withAlpha(210)
                        : MateColors.rose,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
