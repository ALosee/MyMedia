import 'dart:async';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../data/video_progress_service.dart';
import '../../playback/video_engine.dart';
import '../player/player_controller.dart';
import 'video_play_request.dart';

const _movieAudioSession = AudioSessionConfiguration(
  avAudioSessionCategory: AVAudioSessionCategory.playback,
  avAudioSessionMode: AVAudioSessionMode.moviePlayback,
  androidAudioAttributes: AndroidAudioAttributes(
    contentType: AndroidAudioContentType.movie,
    usage: AndroidAudioUsage.media,
  ),
  androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
);

/// Product video player: resolves a source URL, opens it with libmpv, stores
/// resume progress and exposes the P0 diagnostics when requested.
class VideoPlayerScreen extends ConsumerStatefulWidget {
  const VideoPlayerScreen({super.key, required this.request});

  final VideoPlayRequest request;

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen> {
  VideoEngine? _engine;
  Widget? _surface;
  StreamSubscription<VideoEngineState>? _subscription;
  VideoEngineState _state = const VideoEngineState();
  String? _stage;
  String? _openError;
  int? _resolveMs;
  int? _firstFrameMs;
  String? _streamHost;
  bool _hasHeaders = false;
  bool _showDiagnostics = false;
  bool _controlsVisible = true;
  bool _softwareDecode = false;
  bool _dragging = false;
  Duration _dragPosition = Duration.zero;
  DateTime? _openStart;
  late final VideoProgressService _progressService;
  Timer? _progressTimer;
  Duration? _lastSavedPosition;
  bool _completionSaved = false;
  bool _recovering = false;
  DateTime? _lastRecoveryAt;

  @override
  void initState() {
    super.initState();
    _showDiagnostics = widget.request.diagnostics;
    _progressService = ref.read(videoProgressServiceProvider);
    _progressTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_saveProgress());
    });
    unawaited(_configureAudioSession(video: true));
    unawaited(_open());
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    unawaited(_saveProgress());
    _subscription?.cancel();
    _engine?.dispose();
    unawaited(_configureAudioSession(video: false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    final error = _openError ?? _state.error;
    final width = MediaQuery.sizeOf(context).width;
    final height = MediaQuery.sizeOf(context).height;
    final isMacOS = Theme.of(context).platform == TargetPlatform.macOS;
    final showVolume = width >= 700;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_surface != null)
            _surface!
          else
            const ColoredBox(color: Colors.black),
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _controlsVisible = !_controlsVisible),
            ),
          ),
          if (error != null)
            Center(
              child: _ErrorCard(
                message: error,
                onRetry: _retry,
                onBack: _close,
              ),
            )
          else if (engine == null || _state.isLoading && _state.width == null)
            Center(child: _LoadingCard(stage: _stage ?? '准备中…')),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _ControlsOpacity(
              visible: _controlsVisible,
              child: Container(
                padding: EdgeInsets.fromLTRB(isMacOS ? 84 : 12, 8, 12, 26),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xcc000000), Color(0x00000000)],
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: '返回',
                        onPressed: _close,
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.request.item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              widget.request.diagnostics
                                  ? 'P0 · media_kit / libmpv'
                                  : '视频 · 每 5 秒记录进度',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.55),
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.request.diagnostics)
                        IconButton(
                          tooltip: 'P0 诊断',
                          onPressed: () => setState(
                            () => _showDiagnostics = !_showDiagnostics,
                          ),
                          icon: Icon(
                            _showDiagnostics
                                ? Icons.analytics_rounded
                                : Icons.analytics_outlined,
                            color: Colors.white,
                          ),
                        ),
                      IconButton(
                        tooltip: '从头播放',
                        onPressed: () => _engine?.seek(Duration.zero),
                        icon: const Icon(
                          Icons.replay_rounded,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        tooltip: '重新解析并打开',
                        onPressed: _retry,
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_showDiagnostics)
            Positioned(
              top: isMacOS ? 74 : 70,
              right: 12,
              width: math.min(330, width - 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: height * 0.56),
                child: _DiagnosticsPanel(
                  request: widget.request,
                  state: _state,
                  stage: _stage,
                  streamHost: _streamHost,
                  hasHeaders: _hasHeaders,
                  resolveMs: _resolveMs,
                  firstFrameMs: _firstFrameMs,
                  softwareDecode: _softwareDecode,
                  onSoftwareDecode: _retryWithSoftwareDecode,
                  onClose: () => setState(() => _showDiagnostics = false),
                ),
              ),
            ),
          if (engine != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _ControlsOpacity(
                visible: _controlsVisible,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 46, 14, 12),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xe6000000)],
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _SeekRow(
                          state: _state,
                          dragging: _dragging,
                          dragPosition: _dragPosition,
                          onChanged: (position) {
                            setState(() {
                              _dragging = true;
                              _dragPosition = position;
                            });
                          },
                          onSeek: (position) {
                            engine.seek(position);
                            setState(() => _dragging = false);
                          },
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            IconButton(
                              tooltip: _state.playing ? '暂停' : '播放',
                              onPressed: () => _state.playing
                                  ? engine.pause()
                                  : engine.play(),
                              icon: Icon(
                                _state.playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 30,
                              ),
                            ),
                            IconButton(
                              tooltip: '后退 10 秒',
                              onPressed: () =>
                                  engine.seek(_seekBy(_state.position, -10)),
                              icon: const Icon(
                                Icons.replay_10_rounded,
                                color: Colors.white,
                              ),
                            ),
                            IconButton(
                              tooltip: '前进 10 秒',
                              onPressed: () =>
                                  engine.seek(_seekBy(_state.position, 10)),
                              icon: const Icon(
                                Icons.forward_10_rounded,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${formatDuration(_state.position)} / '
                              '${formatDuration(_state.duration)}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.8),
                                fontSize: 11.5,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const Spacer(),
                            if (showVolume) ...[
                              const Icon(
                                Icons.volume_down_rounded,
                                color: Colors.white70,
                                size: 18,
                              ),
                              SizedBox(
                                width: 110,
                                child: Slider(
                                  value: _state.volume,
                                  onChanged: engine.setVolume,
                                ),
                              ),
                            ],
                            _SpeedMenu(
                              state: _state,
                              onSelected: engine.setSpeed,
                            ),
                            _AudioMenu(
                              state: _state,
                              onSelected: engine.setAudioTrack,
                            ),
                            _SubtitleMenu(
                              state: _state,
                              onSelected: engine.setSubtitleTrack,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _open({bool refreshStream = false, Duration? startAt}) async {
    final started = DateTime.now();
    _openStart = started;
    _completionSaved = false;
    setState(() {
      _stage = '解析播放地址…';
      _openError = null;
      _resolveMs = null;
      _firstFrameMs = null;
      _streamHost = null;
      _hasHeaders = false;
    });

    try {
      final source = await ref
          .read(sourceServiceProvider)
          .sourceFor(widget.request.accountId);

      var resumeAt = startAt ?? widget.request.startAt;
      if (resumeAt == null) {
        final saved = await _progressService.get(widget.request.item.id);
        if (saved != null &&
            !saved.completed &&
            saved.position > const Duration(seconds: 5)) {
          resumeAt = saved.position;
        }
      }

      final stream = refreshStream
          ? await source.refresh(widget.request.item)
          : await source.resolve(widget.request.item);
      if (!mounted) return;

      _resolveMs = DateTime.now().difference(started).inMilliseconds;
      _streamHost = stream.uri.host;
      _hasHeaders = stream.headers.isNotEmpty;
      setState(() => _stage = '打开视频…');

      // Video takes over the audio session; pause music explicitly so both
      // engines never play at the same time.
      await ref.read(playerControllerProvider.notifier).mediaPause();

      final engine = ref.read(videoEngineFactoryProvider)(
        hwdec: _softwareDecode ? 'no' : null,
      );
      _engine = engine;
      _surface = engine.buildSurface();
      _subscription = engine.state.listen(_onEngineState);
      await engine.load(stream, startAt: resumeAt);
      if (!mounted) {
        await engine.dispose();
        return;
      }
      await engine.play();
      if (!mounted) return;
      setState(() => _stage = null);

      if (!widget.request.diagnostics &&
          resumeAt != null &&
          resumeAt > const Duration(seconds: 5)) {
        _showResumeMessage(resumeAt);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _stage = null;
        _openError = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _onEngineState(VideoEngineState state) {
    if (!mounted) return;
    final firstFrame = _firstFrameMs;
    final wasPlaying = _state.playing;
    final wasComplete = _state.isComplete;

    setState(() {
      _state = state;
      if (firstFrame == null &&
          state.width != null &&
          state.height != null &&
          _openStart != null) {
        _firstFrameMs = DateTime.now().difference(_openStart!).inMilliseconds;
      }
      if (state.playing || state.position > Duration.zero) {
        _stage = null;
      }
    });

    if (wasPlaying && !state.playing && !state.isComplete) {
      unawaited(_saveProgress());
    }
    if (!wasComplete && state.isComplete && !_completionSaved) {
      _completionSaved = true;
      unawaited(_saveProgress(completed: true));
    }
    if (state.error != null) {
      _maybeRecover(state);
    }
  }

  Future<void> _retry() async {
    final position = _state.position;
    await _subscription?.cancel();
    _subscription = null;
    final oldEngine = _engine;
    _engine = null;
    _surface = null;
    _state = const VideoEngineState();
    unawaited(oldEngine?.dispose());
    if (!mounted) return;
    await _open(
      refreshStream: true,
      startAt: position > const Duration(seconds: 5) ? position : null,
    );
  }

  Future<void> _retryWithSoftwareDecode() {
    _softwareDecode = true;
    return _retry();
  }

  void _maybeRecover(VideoEngineState state) {
    if (_recovering) return;
    final now = DateTime.now();
    final last = _lastRecoveryAt;
    if (last != null && now.difference(last) < const Duration(seconds: 30)) {
      return;
    }
    _lastRecoveryAt = now;
    _recovering = true;
    unawaited(_recover(state.position));
  }

  Future<void> _recover(Duration position) async {
    try {
      await _subscription?.cancel();
      _subscription = null;
      final oldEngine = _engine;
      _engine = null;
      _surface = null;
      _state = const VideoEngineState();
      unawaited(oldEngine?.dispose());
      if (!mounted) return;
      await _open(
        refreshStream: true,
        startAt: position > const Duration(seconds: 5) ? position : null,
      );
    } finally {
      _recovering = false;
    }
  }

  Future<void> _saveProgress({bool completed = false}) async {
    final position = _state.position;
    if (position <= Duration.zero) return;

    final last = _lastSavedPosition;
    if (!completed &&
        last != null &&
        (position - last).inMilliseconds.abs() < 1000) {
      return;
    }
    _lastSavedPosition = position;

    try {
      await _progressService.save(
        item: widget.request.item,
        position: position,
        duration: _state.duration,
        completed: completed,
      );
    } catch (_) {
      // Progress is best-effort; playback must never depend on it.
    }
  }

  void _showResumeMessage(Duration position) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已从 ${formatDuration(position)} 继续播放'),
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: '从头播放',
            onPressed: () {
              _engine?.seek(Duration.zero);
              unawaited(_saveProgress());
            },
          ),
        ),
      );
  }

  Future<void> _configureAudioSession({required bool video}) async {
    try {
      final session = await AudioSession.instance;
      await session.configure(
        video ? _movieAudioSession : const AudioSessionConfiguration.music(),
      );
    } catch (error) {
      debugPrint('AudioSession configure failed: $error');
    }
  }

  Duration _seekBy(Duration position, int seconds) {
    final target = position + Duration(seconds: seconds);
    final duration = _state.duration;
    if (target < Duration.zero) return Duration.zero;
    if (duration != null && target > duration) return duration;
    return target;
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/videos');
    }
  }
}

class _ControlsOpacity extends StatelessWidget {
  const _ControlsOpacity({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: IgnorePointer(ignoring: !visible, child: child),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard({required this.stage});

  final String stage;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.66),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            stage,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({
    required this.message,
    required this.onRetry,
    required this.onBack,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: math.min(460, MediaQuery.sizeOf(context).width - 40),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.error_outline_rounded, color: Colors.orangeAccent),
              SizedBox(width: 8),
              Text(
                '视频打开失败',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            message,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 12,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: onBack, child: const Text('返回目录')),
              const SizedBox(width: 8),
              FilledButton(onPressed: onRetry, child: const Text('重新解析')),
            ],
          ),
        ],
      ),
    );
  }
}

class _SeekRow extends StatelessWidget {
  const _SeekRow({
    required this.state,
    required this.dragging,
    required this.dragPosition,
    required this.onChanged,
    required this.onSeek,
  });

  final VideoEngineState state;
  final bool dragging;
  final Duration dragPosition;
  final ValueChanged<Duration> onChanged;
  final ValueChanged<Duration> onSeek;

  @override
  Widget build(BuildContext context) {
    final duration = state.duration;
    final max = duration?.inMilliseconds.toDouble() ?? 0;
    final current = dragging ? dragPosition : state.position;
    final value = max <= 0
        ? 0.0
        : current.inMilliseconds.clamp(0, max.toInt()).toDouble();

    return Row(
      children: [
        SizedBox(
          width: 54,
          child: Text(
            formatDuration(current),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 10.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        Expanded(
          child: Slider(
            value: value,
            max: max <= 0 ? 1 : max,
            onChanged: max <= 0
                ? null
                : (next) => onChanged(Duration(milliseconds: next.round())),
            onChangeEnd: max <= 0
                ? null
                : (next) => onSeek(Duration(milliseconds: next.round())),
          ),
        ),
        SizedBox(
          width: 54,
          child: Text(
            formatDuration(duration),
            textAlign: TextAlign.right,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 10.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _SpeedMenu extends StatelessWidget {
  const _SpeedMenu({required this.state, required this.onSelected});

  final VideoEngineState state;
  final ValueChanged<double> onSelected;

  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<double>(
      tooltip: '倍速',
      color: Colors.black.withValues(alpha: 0.92),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final speed in _speeds)
          PopupMenuItem(
            value: speed,
            child: Text(
              '${speed}x',
              style: TextStyle(
                color: speed == state.speed
                    ? Colors.orangeAccent
                    : Colors.white,
                fontSize: 13,
              ),
            ),
          ),
      ],
      child: _ControlChip(label: '倍速', value: '${state.speed}x'),
    );
  }
}

class _AudioMenu extends StatelessWidget {
  const _AudioMenu({required this.state, required this.onSelected});

  final VideoEngineState state;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '音轨',
      enabled: state.audioTracks.isNotEmpty,
      color: Colors.black.withValues(alpha: 0.92),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final track in state.audioTracks)
          PopupMenuItem(
            value: track.id,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    track.label,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                if (track.id == state.audioTrack?.id)
                  const Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: Colors.orangeAccent,
                  ),
              ],
            ),
          ),
      ],
      child: _ControlChip(label: '音轨', value: state.audioTrack?.label ?? '--'),
    );
  }
}

class _SubtitleMenu extends StatelessWidget {
  const _SubtitleMenu({required this.state, required this.onSelected});

  final VideoEngineState state;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '字幕',
      color: Colors.black.withValues(alpha: 0.92),
      onSelected: (id) => onSelected(id == 'no' ? null : id),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'no',
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '关闭',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
              if (state.subtitleTrack?.id == 'no')
                const Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: Colors.orangeAccent,
                ),
            ],
          ),
        ),
        for (final track in state.subtitleTracks)
          PopupMenuItem(
            value: track.id,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    track.label,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                if (track.id == state.subtitleTrack?.id)
                  const Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: Colors.orangeAccent,
                  ),
              ],
            ),
          ),
      ],
      child: _ControlChip(
        label: '字幕',
        value: state.subtitleTrack?.label ?? '关闭',
      ),
    );
  }
}

class _ControlChip extends StatelessWidget {
  const _ControlChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.5),
              fontSize: 9.5,
            ),
          ),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 84),
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiagnosticsPanel extends StatelessWidget {
  const _DiagnosticsPanel({
    required this.request,
    required this.state,
    required this.stage,
    required this.streamHost,
    required this.hasHeaders,
    required this.resolveMs,
    required this.firstFrameMs,
    required this.softwareDecode,
    required this.onSoftwareDecode,
    required this.onClose,
  });

  final VideoPlayRequest request;
  final VideoEngineState state;
  final String? stage;
  final String? streamHost;
  final bool hasHeaders;
  final int? resolveMs;
  final int? firstFrameMs;
  final bool softwareDecode;
  final VoidCallback onSoftwareDecode;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final duration = state.duration;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.74),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.analytics_rounded,
                size: 15,
                color: Colors.orangeAccent,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'P0 诊断',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭诊断',
                onPressed: onClose,
                icon: const Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: Colors.white54,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _diag('文件', request.item.name),
                  _diag('阶段', stage ?? state.processingState.name),
                  _diag('源 host', streamHost ?? '--'),
                  _diag('鉴权头', hasHeaders ? '已注入' : '无'),
                  _diag('解码', softwareDecode ? '软件 (hwdec=no)' : '平台默认'),
                  _diag('解析', resolveMs == null ? '--' : '$resolveMs ms'),
                  _diag(
                    '首帧',
                    firstFrameMs == null ? '等待…' : '$firstFrameMs ms',
                  ),
                  _diag(
                    '画面',
                    '${state.width ?? '?'} × ${state.height ?? '?'}'
                        '${state.pixelFormat == null ? '' : ' · ${state.pixelFormat}'}',
                  ),
                  _diag(
                    '进度',
                    '${formatDuration(state.position)} / '
                        '${formatDuration(duration)}',
                  ),
                  _diag('缓冲', formatDuration(state.buffered)),
                  _diag(
                    '音轨',
                    '${state.audioTracks.length} 条 · '
                        '${state.audioTrack?.label ?? '自动'}',
                  ),
                  _diag(
                    '字幕',
                    '${state.subtitleTracks.length} 条 · '
                        '${state.subtitleTrack?.label ?? '关闭'}',
                  ),
                  if (state.error != null) _diag('错误', state.error!),
                  const SizedBox(height: 6),
                  Text(
                    '提示：字幕默认由 Flutter 渲染；ASS 特效需要开启 libass '
                    '并配置字体。P0 先验证轨道与画面，样式后置。',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.42),
                      fontSize: 9.5,
                      height: 1.5,
                    ),
                  ),
                  if (!softwareDecode) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: onSoftwareDecode,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.orangeAccent,
                          side: const BorderSide(color: Colors.white24),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        icon: const Icon(Icons.memory_rounded, size: 15),
                        label: const Text(
                          '画面黑屏时：用软件解码重开',
                          style: TextStyle(fontSize: 10.5),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _diag(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        '$label  $value',
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 10,
          height: 1.4,
          fontFamily: 'monospace',
        ),
      ),
    );
  }
}
