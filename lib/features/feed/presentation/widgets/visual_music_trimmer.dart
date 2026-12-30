import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:video_player/video_player.dart';
import '../../../../core/theme/ngam_surface_tokens.dart';
import '../../../../widgets/ngam_switch.dart';

/// TikTok-style Interactive Visual Audio Waveform Trimmer & Live Preview Player.
/// Automatically detects the real MP3 duration, lets users drag/tap directly on
/// the waveform to pick the exact beat/chorus, immediately plays & loops inside
/// `[startSeconds, startSeconds + durationSeconds]` so users HEAR their selection.
class VisualMusicTrimmer extends StatefulWidget {
  final String audioUrl;
  final String title;
  final String artist;
  final int initialStartSeconds;
  final int initialDurationSeconds;
  final bool showMuteOriginalToggle;
  final bool muteOriginalAudio;
  final ValueChanged<bool>? onMuteOriginalChanged;
  final void Function(int startSeconds, int durationSeconds, int totalSeconds)
      onTrimChanged;

  const VisualMusicTrimmer({
    super.key,
    required this.audioUrl,
    required this.title,
    required this.artist,
    this.initialStartSeconds = 0,
    this.initialDurationSeconds = 30,
    this.showMuteOriginalToggle = false,
    this.muteOriginalAudio = false,
    this.onMuteOriginalChanged,
    required this.onTrimChanged,
  });

  @override
  State<VisualMusicTrimmer> createState() => _VisualMusicTrimmerState();
}

class _VisualMusicTrimmerState extends State<VisualMusicTrimmer>
    with WidgetsBindingObserver {
  static const int _barCount = 46;
  static const Color _accent = Color(0xFFED0058);

  VideoPlayerController? _ctrl;
  int _audioToken = 0;
  bool _loading = true;
  bool _hasError = false;
  bool _isPlaying = false;

  int _totalSec = 60;
  int _startSec = 0;
  int _clipDurSec = 30;
  double _playheadSec = 0.0;
  late List<double> _waveHeights;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startSec = widget.initialStartSeconds < 0 ? 0 : widget.initialStartSeconds;
    _clipDurSec =
        widget.initialDurationSeconds > 0 ? widget.initialDurationSeconds : 30;
    _playheadSec = _startSec.toDouble();
    _waveHeights = _generateWaveform(widget.audioUrl + widget.title);
    _initAudio();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _ctrl?.pause();
      if (mounted && _isPlaying) setState(() => _isPlaying = false);
    }
  }

  @override
  void didUpdateWidget(covariant VisualMusicTrimmer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.audioUrl != widget.audioUrl) {
      _startSec = widget.initialStartSeconds < 0 ? 0 : widget.initialStartSeconds;
      _clipDurSec =
          widget.initialDurationSeconds > 0 ? widget.initialDurationSeconds : 30;
      _waveHeights = _generateWaveform(widget.audioUrl + widget.title);
      _initAudio();
    }
  }

  @override
  void deactivate() {
    _ctrl?.pause();
    super.deactivate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeController();
    super.dispose();
  }

  List<double> _generateWaveform(String seedStr) {
    final rng = math.Random(seedStr.hashCode);
    return List<double>.generate(_barCount, (i) {
      final wave = 0.5 + 0.32 * math.sin(i * 0.45) + 0.18 * math.cos(i * 0.9);
      final jitter = (rng.nextDouble() - 0.5) * 0.34;
      return (wave + jitter).clamp(0.18, 1.0);
    });
  }

  Future<void> _disposeController() async {
    _audioToken++;
    final c = _ctrl;
    _ctrl = null;
    if (c != null) {
      c.removeListener(_onAudioTick);
      try {
        await c.pause();
        await c.dispose();
      } catch (_) {}
    }
  }

  Future<void> _initAudio() async {
    await _disposeController();
    if (!mounted) return;
    if (widget.audioUrl.trim().isEmpty) {
      setState(() {
        _loading = false;
        _hasError = true;
      });
      return;
    }

    final token = ++_audioToken;
    setState(() {
      _loading = true;
      _hasError = false;
      _isPlaying = false;
    });

    VideoPlayerController? ctrl;
    try {
      ctrl = VideoPlayerController.networkUrl(Uri.parse(widget.audioUrl.trim()));
      _ctrl = ctrl;
      await ctrl.initialize();
      if (!mounted || token != _audioToken || _ctrl != ctrl) {
        try {
          await ctrl.pause();
          await ctrl.dispose();
        } catch (_) {}
        return;
      }
      await ctrl.setLooping(true);
      await ctrl.setVolume(1.0);

      final realDur = ctrl.value.duration.inSeconds;
      final detectedTotal = realDur > 1 ? realDur : 60;

      int safeDur = _clipDurSec;
      if (safeDur > detectedTotal) safeDur = detectedTotal;
      if (safeDur < 5) safeDur = math.min(15, detectedTotal);

      int safeStart = _startSec;
      if (safeStart + safeDur > detectedTotal) {
        safeStart = math.max(0, detectedTotal - safeDur);
      }

      if (safeStart > 0) {
        await ctrl.seekTo(Duration(seconds: safeStart));
      }

      ctrl.addListener(_onAudioTick);

      if (!mounted || token != _audioToken || _ctrl != ctrl) {
        await _disposeController();
        return;
      }

      setState(() {
        _totalSec = detectedTotal;
        _startSec = safeStart;
        _clipDurSec = safeDur;
        _playheadSec = safeStart.toDouble();
        _loading = false;
      });

      widget.onTrimChanged(_startSec, _clipDurSec, _totalSec);
    } catch (_) {
      if (ctrl != null && _ctrl != ctrl) {
        try {
          await ctrl.pause();
          await ctrl.dispose();
        } catch (_) {}
      }
      await _disposeController();
      if (mounted) {
        setState(() {
          _loading = false;
          _hasError = true;
        });
      }
    }
  }

  void _onAudioTick() {
    final c = _ctrl;
    if (c == null || !c.value.isInitialized || !mounted) return;
    final posSec = c.value.position.inMilliseconds / 1000.0;
    final endSec = math.min(_totalSec, _startSec + _clipDurSec);
    if (c.value.isPlaying && posSec >= endSec) {
      c.seekTo(Duration(seconds: _startSec));
      return;
    }
    if ((posSec - _playheadSec).abs() >= 0.12 ||
        _isPlaying != c.value.isPlaying) {
      setState(() {
        _playheadSec = posSec.clamp(0.0, _totalSec.toDouble());
        _isPlaying = c.value.isPlaying;
      });
    }
  }

  Future<void> _togglePlay() async {
    final c = _ctrl;
    if (c == null || !c.value.isInitialized) return;
    if (c.value.isPlaying) {
      await c.pause();
      if (mounted) setState(() => _isPlaying = false);
    } else {
      final endSec = math.min(_totalSec, _startSec + _clipDurSec);
      final cur = c.value.position.inSeconds;
      if (cur < _startSec || cur >= endSec) {
        await c.seekTo(Duration(seconds: _startSec));
      }
      await c.play();
      if (mounted) setState(() => _isPlaying = true);
    }
  }

  Future<void> _setStartAndPreview(int newStart, {bool playNow = true}) async {
    final maxStart = math.max(0, _totalSec - _clipDurSec);
    final clamped = newStart.clamp(0, maxStart);
    setState(() {
      _startSec = clamped;
      _playheadSec = clamped.toDouble();
    });
    widget.onTrimChanged(_startSec, _clipDurSec, _totalSec);

    final c = _ctrl;
    if (c != null && c.value.isInitialized) {
      await c.seekTo(Duration(seconds: clamped));
      if (playNow && !c.value.isPlaying) {
        await c.play();
        if (mounted) setState(() => _isPlaying = true);
      }
    }
  }

  Future<void> _setClipDuration(int newDur) async {
    final clampedDur = newDur.clamp(5, _totalSec);
    final maxStart = math.max(0, _totalSec - clampedDur);
    final nextStart = _startSec.clamp(0, maxStart);
    setState(() {
      _clipDurSec = clampedDur;
      _startSec = nextStart;
      _playheadSec = nextStart.toDouble();
    });
    widget.onTrimChanged(_startSec, _clipDurSec, _totalSec);

    final c = _ctrl;
    if (c != null && c.value.isInitialized) {
      await c.seekTo(Duration(seconds: nextStart));
      if (!c.value.isPlaying) {
        await c.play();
        if (mounted) setState(() => _isPlaying = true);
      }
    }
  }

  String _fmt(int sec) {
    final s = sec < 0 ? 0 : sec;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final endSec = math.min(_totalSec, _startSec + _clipDurSec);
    final presets = <int>[
      if (_totalSec >= 15) 15,
      if (_totalSec >= 30) 30,
      if (_totalSec >= 45) 45,
      if (_totalSec >= 60) 60,
      _totalSec,
    ].toSet().toList()
      ..sort();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NgamSurfaceTokens.subtleFill(isDark, darkAlpha: 0.045, lightAlpha: 0.04),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _accent.withValues(alpha: isDark ? 0.35 : 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: Play button + Clip range readout + Total duration
          Row(
            children: [
              GestureDetector(
                onTap: _loading || _hasError ? null : _togglePlay,
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFED0058), Color(0xFF9333EA)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _accent.withValues(alpha: 0.35),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: _loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : HugeIcon(
                          icon: _isPlaying
                              ? HugeIcons.strokeRoundedPause
                              : HugeIcons.strokeRoundedPlay,
                          color: Colors.white,
                          size: 22,
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_fmt(_startSec)} – ${_fmt(endSec)}  (${_clipDurSec}s)',
                      style: TextStyle(
                        color: NgamSurfaceTokens.textPrimary(isDark),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _hasError
                          ? 'feed_studio.music_preview_unavailable'.tr()
                          : 'feed_studio.music_drag_hint'.tr(
                              args: [_fmt(_totalSec)],
                            ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: NgamSurfaceTokens.textMuted(isDark),
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Interactive Visual Waveform Scrubber
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final startFrac = _totalSec > 0 ? (_startSec / _totalSec) : 0.0;
              final durFrac =
                  _totalSec > 0 ? (_clipDurSec / _totalSec).clamp(0.05, 1.0) : 1.0;
              final playFrac =
                  _totalSec > 0 ? (_playheadSec / _totalSec).clamp(0.0, 1.0) : 0.0;

              void handleScrub(double localDx, {required bool playOnUpdate}) {
                final frac = (localDx / width).clamp(0.0, 1.0);
                final targetSec = (frac * _totalSec).round();
                _setStartAndPreview(targetSec, playNow: playOnUpdate);
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) =>
                    handleScrub(d.localPosition.dx, playOnUpdate: true),
                onHorizontalDragUpdate: (d) =>
                    handleScrub(d.localPosition.dx, playOnUpdate: false),
                onHorizontalDragEnd: (_) =>
                    _setStartAndPreview(_startSec, playNow: true),
                child: SizedBox(
                  height: 54,
                  width: width,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      // Highlighted selection window behind waveform bars
                      Positioned(
                        left: width * startFrac,
                        width: (width * durFrac).clamp(16.0, width),
                        top: 2,
                        bottom: 2,
                        child: Container(
                          decoration: BoxDecoration(
                            color: _accent.withValues(alpha: isDark ? 0.18 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _accent.withValues(alpha: 0.85),
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),

                      // Waveform bars
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: List.generate(_barCount, (i) {
                          final barFrac = i / (_barCount - 1);
                          final inWindow = barFrac >= startFrac &&
                              barFrac <= (startFrac + durFrac);
                          return Container(
                            width: math.max(2.0, (width / _barCount) - 2.4),
                            height: 10 + (_waveHeights[i] * 32),
                            decoration: BoxDecoration(
                              color: inWindow
                                  ? (barFrac <= playFrac
                                      ? (isDark ? Colors.white : _accent)
                                      : NgamSurfaceTokens.readableAccent(
                                          const Color(0xFFF472B6),
                                          isDark,
                                        ))
                                  : (isDark
                                      ? Colors.white.withValues(alpha: 0.22)
                                      : Colors.black.withValues(alpha: 0.18)),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          );
                        }),
                      ),

                      // Moving playhead indicator
                      if (!_loading && !_hasError)
                        Positioned(
                          left: (width * playFrac).clamp(0.0, width - 2.5),
                          top: 0,
                          bottom: 0,
                          child: Container(
                            width: 2.5,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white
                                  : NgamSurfaceTokens.textPrimary(isDark),
                              borderRadius: BorderRadius.circular(2),
                              boxShadow: [
                                BoxShadow(
                                  color: (isDark ? Colors.white : _accent)
                                      .withValues(alpha: 0.55),
                                  blurRadius: 6,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 12),

          // Clip duration preset chips
          Row(
            children: [
              Text(
                'feed_studio.music_trim_dur'.tr(),
                style: TextStyle(
                  color: NgamSurfaceTokens.textSecondary(isDark),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: presets.map((sec) {
                    final isFull = sec == _totalSec;
                    final active = _clipDurSec == sec;
                    return GestureDetector(
                      onTap: () => _setClipDuration(sec),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: active
                              ? _accent
                              : NgamSurfaceTokens.subtleFill(
                                  isDark,
                                  darkAlpha: 0.08,
                                  lightAlpha: 0.07,
                                ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isFull
                              ? 'feed_studio.music_full'.tr()
                              : '${sec}s',
                          style: TextStyle(
                            color: active
                                ? Colors.white
                                : NgamSurfaceTokens.textSecondary(isDark),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),

          if (widget.showMuteOriginalToggle) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: NgamSurfaceTokens.divider(isDark)),
            const SizedBox(height: 8),
            Row(
              children: [
                HugeIcon(
                  icon: HugeIcons.strokeRoundedVolumeOff,
                  color: NgamSurfaceTokens.iconMuted(isDark),
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'feed_studio.mute_original_video'.tr(),
                    style: TextStyle(
                      color: NgamSurfaceTokens.textPrimary(isDark),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                NgamSwitch(
                  value: widget.muteOriginalAudio,
                  activeColor: _accent,
                  onChanged: widget.onMuteOriginalChanged,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
