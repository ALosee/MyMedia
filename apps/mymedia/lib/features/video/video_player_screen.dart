import 'dart:async';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:window_manager/window_manager.dart' show WindowManager;

import '../../app/providers.dart';
import '../../core/app_error.dart';
import '../../core/formatters.dart';
import '../../data/video_progress_service.dart';
import '../../domain/media.dart';
import '../../domain/video.dart';
import '../../playback/video_engine.dart';
import '../../ui/error_view.dart';
import '../player/player_controller.dart';
import 'video_play_request.dart';
import 'video_player_controls.dart';
import 'video_playlist_sheet.dart';
import 'video_track_sheet.dart';

const _movieAudioSession = AudioSessionConfiguration(
  avAudioSessionCategory: AVAudioSessionCategory.playback,
  avAudioSessionMode: AVAudioSessionMode.moviePlayback,
  androidAudioAttributes: AndroidAudioAttributes(
    contentType: AndroidAudioContentType.movie,
    usage: AndroidAudioUsage.media,
  ),
  androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
);

enum _PanMode { seek, brightness, volume }

/// Product video player: resolves a source URL, opens it with libmpv, stores
/// resume progress and exposes the P0 diagnostics when requested.
class VideoPlayerScreen extends ConsumerStatefulWidget {
  const VideoPlayerScreen({super.key, required this.request});

  final VideoPlayRequest request;

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen>
    with WidgetsBindingObserver {
  VideoEngine? _engine;
  Widget? _surface;
  StreamSubscription<VideoEngineState>? _subscription;
  VideoEngineState _state = const VideoEngineState();
  String? _stage;
  Object? _openError;
  int? _resolveMs;
  int? _firstFrameMs;
  String? _streamHost;
  Uri? _streamUri;
  int _streamHeaderCount = 0;
  bool _supportsRange = true;
  bool _hasHeaders = false;
  bool _showDiagnostics = false;
  bool _showVideoInfo = false;
  bool _controlsVisible = true;
  bool _locked = false;
  bool _fullscreen = false;
  bool _softwareDecode = false;
  bool _dragging = false;
  Duration _dragPosition = Duration.zero;
  DateTime? _openStart;
  late final VideoProgressService _progressService;
  Timer? _progressTimer;
  Timer? _hudTimer;
  Timer? _upNextTimer;
  Timer? _noticeTimer;
  Duration? _noticePosition;
  Duration? _lastSavedPosition;
  bool _completionSaved = false;
  bool _recovering = false;
  DateTime? _lastRecoveryAt;
  int _openGeneration = 0;

  /// True once the current video actually started playing. A network failure
  /// after that is a dropped playback (「网络断了」), not an open failure —
  /// even when the automatic retry that follows fails again.
  bool _startedPlayback = false;

  late List<MediaItem> _queue;
  late int _queueIndex;
  late MediaItem _item;

  double _preferredSpeed = 1;
  double _preferredVolume = 1;
  double _lastAudibleVolume = 1;
  double _brightness = 0.5;
  bool _brightnessChanged = false;

  _PanMode? _panMode;
  Offset _panStart = Offset.zero;
  Duration _panStartPosition = Duration.zero;
  double _panStartVolume = 1;
  double _panStartBrightness = 0.5;
  bool _hudVisible = false;
  IconData _hudIcon = Icons.volume_up_rounded;
  String _hudTitle = '';
  String _hudDetail = '';
  double _hudProgress = 0;

  bool _showUpNextCard = false;
  int _upNextSeconds = 5;
  bool _unlockHintVisible = false;
  Timer? _unlockHintTimer;

  bool get _isMobilePlatform =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  bool get _isDesktopPlatform =>
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initQueue();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    _showDiagnostics = widget.request.diagnostics;
    _progressService = ref.read(videoProgressServiceProvider);
    _progressTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_saveProgress());
    });
    unawaited(_configureAudioSession(video: true));
    if (_isMobilePlatform) {
      unawaited(_readBrightness());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncMobileImmersiveFromView();
      });
    }
    unawaited(_open(startAt: widget.request.startAt));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _openGeneration++;
    _hudTimer?.cancel();
    _upNextTimer?.cancel();
    _noticeTimer?.cancel();
    _unlockHintTimer?.cancel();
    _progressTimer?.cancel();
    unawaited(_saveProgress());
    final subscription = _subscription;
    final engine = _engine;
    _subscription = null;
    _engine = null;
    if (subscription != null || engine != null) {
      unawaited(() async {
        await subscription?.cancel();
        if (engine != null) {
          try {
            await engine.dispose();
          } catch (error) {
            debugPrint('VideoEngine dispose failed: $error');
          }
        }
      }());
    }
    unawaited(_configureAudioSession(video: false));
    unawaited(_restorePlayerChrome());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_saveProgress());
    } else if (state == AppLifecycleState.resumed) {
      _syncMobileImmersiveFromView();
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    _syncMobileImmersiveFromView();
  }

  /// Landscape playback on a phone is true fullscreen: the status and
  /// navigation bars are hidden, whichever way the device got there (our
  /// rotate button or the device itself).
  void _syncMobileImmersiveFromView() {
    if (!_isMobilePlatform || !mounted) return;
    final size = View.of(context).physicalSize;
    final landscape = size.width > size.height;
    // Re-assert on every metrics change: some Android skins restore the
    // status bar during a rotation, so a single call at the start is not
    // enough for a true fullscreen.
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        landscape ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
  }

  void _initQueue() {
    final request = widget.request;
    final playlist = request.playlist;
    if (playlist.length <= 1) {
      _queue = [request.item];
      _queueIndex = 0;
    } else {
      _queue = List<MediaItem>.of(playlist);
      var index = request.playlistIndex;
      if (index < 0 ||
          index >= _queue.length ||
          _queue[index].id != request.item.id) {
        final found = _queue.indexWhere((item) => item.id == request.item.id);
        if (found >= 0) {
          index = found;
        } else {
          _queue.insert(0, request.item);
          index = 0;
        }
      }
      _queueIndex = index;
    }
    _item = _queue[_queueIndex];
  }

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    final error = _openError ?? _state.error;
    final width = MediaQuery.sizeOf(context).width;
    final height = MediaQuery.sizeOf(context).height;
    final isMacOS = Theme.of(context).platform == TargetPlatform.macOS;
    final compact = width < 1000;
    final opening = _stage != null && _state.width == null;
    final initialLoading = engine == null || opening;
    final videoMeta = ref.watch(
      videosProvider.select((async) {
        final videos = async.value;
        if (videos == null) return null;
        for (final video in videos) {
          if (video.id == _item.id) return video;
        }
        return null;
      }),
    );
    final sourceConfig = ref.watch(
      sourcesProvider.select((async) {
        final sources = async.value;
        if (sources == null) return null;
        for (final source in sources) {
          if (source.id == _item.accountId) return source;
        }
        return null;
      }),
    );
    final infoWidth = math.min(400.0, math.max(220.0, width - 20));

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: PopScope(
        canPop: !_locked,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && _locked) {
            _unlock();
          }
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (_surface != null)
                _surface!
              else
                const ColoredBox(color: Colors.black),
              Positioned.fill(child: _buildGestureLayer()),
              if (error != null)
                Center(
                  child: _ErrorCard(
                    error: error,
                    midPlayback: _startedPlayback,
                    sourceId: _item.accountId,
                    onRetry: _retry,
                    onBack: _close,
                    onSkip: _skipAfterError,
                  ),
                )
              else if (initialLoading)
                Center(child: _LoadingCard(stage: _stage ?? '准备中…')),
              if (!initialLoading && _state.isLoading)
                const IgnorePointer(
                  child: Center(
                    child: SizedBox(
                      width: 26,
                      height: 26,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _ControlsOpacity(
                  visible: _controlsVisible && !_locked,
                  child: _buildTopBar(compact: compact, isMacOS: isMacOS),
                ),
              ),
              if (_showDiagnostics)
                Positioned(
                  top: compact ? 82 : 76,
                  right: 10,
                  width: math.min(330, width - 20),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: height * 0.56),
                    child: _DiagnosticsPanel(
                      itemName: _item.name,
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
              if (_hudVisible)
                IgnorePointer(
                  child: Center(
                    child: _GestureHud(
                      icon: _hudIcon,
                      title: _hudTitle,
                      detail: _hudDetail,
                      progress: _hudProgress,
                    ),
                  ),
                ),
              if (_noticePosition != null && !_locked)
                Positioned(
                  top: compact ? 82 : 80,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Center(child: _buildResumeNotice()),
                  ),
                ),
              if (engine != null && compact)
                Positioned.fill(
                  child: _ControlsOpacity(
                    visible: _controlsVisible && !_locked,
                    child: _buildCompactSideControls(),
                  ),
                ),
              if (_showUpNextCard && !_locked)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: compact ? 176 : 140,
                  child: SafeArea(
                    top: false,
                    child: Center(child: _buildUpNextCard()),
                  ),
                ),
              if (engine != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _ControlsOpacity(
                    visible: _controlsVisible && !_locked,
                    child: _buildBottomBar(compact: compact),
                  ),
                ),
              if (_showVideoInfo && !_locked)
                Positioned(
                  top: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    left: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
                      child: SizedBox(
                        width: infoWidth,
                        height: double.infinity,
                        child: PlayerPanel(
                          key: const ValueKey('video-info-panel'),
                          width: infoWidth,
                          child: _VideoInfoPanel(
                            item: _item,
                            video: videoMeta,
                            sourceLabel: sourceConfig?.label,
                            sourceKind: sourceConfig == null
                                ? null
                                : _sourceKindLabel(sourceConfig.kind),
                            state: _state,
                            stage: _stage,
                            streamUri: _streamUri,
                            streamHost: _streamHost,
                            streamHeaderCount: _streamHeaderCount,
                            supportsRange: _supportsRange,
                            resolveMs: _resolveMs,
                            firstFrameMs: _firstFrameMs,
                            softwareDecode: _softwareDecode,
                            queueIndex: _queueIndex,
                            queueLength: _queue.length,
                            onClose: () =>
                                setState(() => _showVideoInfo = false),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_locked) _buildLockBadge(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGestureLayer() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _handleTap,
      onPanStart: _isMobilePlatform && !_locked ? _handlePanStart : null,
      onPanUpdate: _isMobilePlatform && !_locked ? _handlePanUpdate : null,
      onPanEnd: _isMobilePlatform && !_locked ? _handlePanEnd : null,
      onPanCancel: _isMobilePlatform && !_locked ? _handlePanCancel : null,
      child: const SizedBox.expand(),
    );
  }

  void _handleTap() {
    if (_locked) {
      // Tapping the locked video only reveals (or keeps) the unlock hint; it
      // never unlocks by accident.
      _showUnlockHint();
      return;
    }
    setState(() => _controlsVisible = !_controlsVisible);
  }

  /// Desktop playback shortcuts. Registered on [HardwareKeyboard] so they keep
  /// working after a button takes focus.
  bool _handleHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent || _locked) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final key = event.logicalKey;
    final engine = _engine;
    if (key == LogicalKeyboardKey.space) {
      unawaited(_togglePlay());
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft && engine != null) {
      unawaited(engine.seek(_seekBy(_state.position, -10)));
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight && engine != null) {
      unawaited(engine.seek(_seekBy(_state.position, 10)));
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _setVolume(_preferredVolume + 0.05);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _setVolume(_preferredVolume - 0.05);
      return true;
    }
    if (key == LogicalKeyboardKey.keyF) {
      unawaited(_toggleFullscreen());
      return true;
    }
    if (key == LogicalKeyboardKey.keyM) {
      _toggleMute();
      return true;
    }
    if (key == LogicalKeyboardKey.escape && _fullscreen) {
      unawaited(_toggleFullscreen());
      return true;
    }
    return false;
  }

  Widget _buildTopBar({required bool compact, required bool isMacOS}) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final topSize = isMacOS ? 32.0 : 40.0;
    final topIconSize = isMacOS ? 18.0 : 21.0;
    final actionTop = isMacOS ? 10.0 : 6.0;
    final actions = <Widget>[
      if (widget.request.diagnostics)
        PlayerIconButton(
          icon: _showDiagnostics
              ? Icons.analytics_rounded
              : Icons.analytics_outlined,
          tooltip: 'P0 诊断',
          size: topSize,
          iconSize: topIconSize,
          active: _showDiagnostics,
          onPressed: () => setState(() => _showDiagnostics = !_showDiagnostics),
        ),
      if (_isMobilePlatform)
        PlayerIconButton(
          icon: landscape
              ? Icons.stay_current_portrait_rounded
              : Icons.screen_rotation_rounded,
          tooltip: landscape ? '竖屏' : '横屏',
          size: topSize,
          iconSize: topIconSize,
          onPressed: _toggleOrientation,
        ),
      PlayerIconButton(
        icon: _showVideoInfo ? Icons.info_rounded : Icons.info_outline_rounded,
        tooltip: '视频信息',
        size: topSize,
        iconSize: topIconSize,
        active: _showVideoInfo,
        onPressed: () => setState(() => _showVideoInfo = !_showVideoInfo),
      ),
      PlayerIconButton(
        icon: Icons.playlist_play_rounded,
        tooltip: '播放列表',
        size: topSize,
        iconSize: topIconSize,
        onPressed: () => unawaited(_openPlaylist()),
      ),
    ];
    return Container(
      // The macOS title shares its band with the traffic lights; the action
      // cluster keeps a top and right margin instead of hugging the edge.
      padding: EdgeInsets.fromLTRB(
        isMacOS ? 76 : (compact ? 0 : 6),
        isMacOS ? 0 : 4,
        isMacOS ? 16 : (compact ? 10 : 16),
        28,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB3000000), Color(0x00000000)],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PlayerIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: '返回',
              size: topSize,
              iconSize: topIconSize,
              onPressed: _close,
            ),
            const SizedBox(width: 2),
            Expanded(
              child: SizedBox(
                height: topSize,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 14 : 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(top: actionTop),
              child: Row(mainAxisSize: MainAxisSize.min, children: actions),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar({required bool compact}) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        compact ? 10 : 16,
        44,
        compact ? 10 : 16,
        compact ? 6 : 10,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xE6000000)],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PlayerSeekRow(
              state: _state,
              dragging: _dragging,
              dragPosition: _dragPosition,
              compact: compact,
              onChanged: (position) {
                setState(() {
                  _dragging = true;
                  _dragPosition = position;
                });
              },
              onSeek: (position) {
                _engine?.seek(position);
                setState(() => _dragging = false);
              },
            ),
            if (compact) ...[
              const SizedBox(height: 2),
              _buildCompactControls(),
            ] else
              _buildDesktopControls(),
          ],
        ),
      ),
    );
  }

  Widget _timeText({bool compact = false}) {
    final current = _dragging ? _dragPosition : _state.position;
    return Text(
      '${formatDuration(current)} / ${formatDuration(_state.duration)}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.78),
        fontSize: compact ? 10.5 : 11.5,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  Widget _buildDesktopControls() {
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              _timeText(),
              if (_queue.length > 1) ...[
                const SizedBox(width: 8),
                PlayerIconButton(
                  icon: Icons.skip_previous_rounded,
                  tooltip: '上一个',
                  onPressed: _queueIndex > 0
                      ? () => unawaited(_switchTo(_queueIndex - 1))
                      : null,
                ),
                PlayerIconButton(
                  icon: Icons.skip_next_rounded,
                  tooltip: '下一个',
                  onPressed: _queueIndex < _queue.length - 1
                      ? () => unawaited(_switchTo(_queueIndex + 1))
                      : null,
                ),
              ],
              const SizedBox(width: 8),
              PlayerVolumeButton(
                volume: _state.volume,
                onChanged: _setVolume,
                onToggleMute: _toggleMute,
              ),
              const SizedBox(width: 4),
              PlayerIconButton(
                icon: Icons.lock_outline_rounded,
                tooltip: '锁定屏幕',
                size: 36,
                iconSize: 18,
                onPressed: _lock,
              ),
            ],
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PlayerIconButton(
              icon: Icons.replay_10_rounded,
              tooltip: '后退 10 秒',
              onPressed: () => _engine?.seek(_seekBy(_state.position, -10)),
            ),
            PlayerIconButton(
              icon: _state.playing
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              tooltip: _state.playing ? '暂停' : '播放',
              size: 46,
              iconSize: 30,
              onPressed: () => unawaited(_togglePlay()),
            ),
            PlayerIconButton(
              icon: Icons.forward_10_rounded,
              tooltip: '前进 10 秒',
              onPressed: () => _engine?.seek(_seekBy(_state.position, 10)),
            ),
          ],
        ),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              PlayerSpeedMenu(state: _state, onSelected: _setSpeed),
              const SizedBox(width: 6),
              PlayerAudioMenu(
                state: _state,
                onSelected: (id) => _engine?.setAudioTrack(id),
              ),
              const SizedBox(width: 6),
              PlayerSubtitleMenu(
                state: _state,
                onSelected: (id) => _engine?.setSubtitleTrack(id),
              ),
              const SizedBox(width: 2),
              PlayerIconButton(
                icon: _fullscreen
                    ? Icons.fullscreen_exit_rounded
                    : Icons.fullscreen_rounded,
                tooltip: _fullscreen ? '退出全屏' : '全屏',
                onPressed: () => unawaited(_toggleFullscreen()),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompactControls() {
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: _timeText(compact: true),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PlayerIconButton(
              icon: Icons.replay_10_rounded,
              tooltip: '后退 10 秒',
              size: 38,
              iconSize: 20,
              onPressed: () => _engine?.seek(_seekBy(_state.position, -10)),
            ),
            PlayerIconButton(
              icon: _state.playing
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              tooltip: _state.playing ? '暂停' : '播放',
              size: 44,
              iconSize: 28,
              onPressed: () => unawaited(_togglePlay()),
            ),
            PlayerIconButton(
              icon: Icons.forward_10_rounded,
              tooltip: '前进 10 秒',
              size: 38,
              iconSize: 20,
              onPressed: () => _engine?.seek(_seekBy(_state.position, 10)),
            ),
          ],
        ),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: PlayerSpeedCycleButton(
              speed: _state.speed,
              onTap: _cycleSpeed,
            ),
          ),
        ),
      ],
    );
  }

  /// Portrait phones keep the settings off the bottom bar: a bare lock on the
  /// left, and bare audio / subtitle / playlist icons on the right.
  Widget _buildCompactSideControls() {
    final current = _state.subtitleTrack;
    final subtitlesOff = current == null || current.id == 'no';
    return SafeArea(
      child: Stack(
        children: [
          Positioned(
            left: 6,
            top: 0,
            bottom: 0,
            child: Center(
              child: PlayerSideButton(
                icon: Icons.lock_outline_rounded,
                tooltip: '锁定',
                onTap: _lock,
              ),
            ),
          ),
          Positioned(
            right: 6,
            top: 0,
            bottom: 0,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PlayerSideButton(
                    icon: Icons.graphic_eq_rounded,
                    tooltip: '音轨',
                    onTap: () => unawaited(_openAudioSheet()),
                  ),
                  const SizedBox(height: 18),
                  PlayerSideButton(
                    icon: subtitlesOff
                        ? Icons.subtitles_off_rounded
                        : Icons.subtitles_rounded,
                    tooltip: '字幕',
                    onTap: () => unawaited(_openSubtitleSheet()),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const _mobileSpeeds = [1.0, 1.25, 1.5, 2.0, 0.75];

  void _cycleSpeed() {
    final speed = _state.speed;
    var index = _mobileSpeeds.indexWhere(
      (value) => (value - speed).abs() < 0.001,
    );
    if (index < 0) index = _mobileSpeeds.length - 1;
    _setSpeed(_mobileSpeeds[(index + 1) % _mobileSpeeds.length]);
  }

  Future<void> _openAudioSheet() async {
    final choice = await showVideoTrackSheet(
      context: context,
      title: '音轨',
      tracks: _state.audioTracks,
      currentId: _state.audioTrack?.id,
    );
    if (!mounted || choice == null || !choice.picked) return;
    final id = choice.id;
    if (id != null) unawaited(_engine?.setAudioTrack(id));
  }

  Future<void> _openSubtitleSheet() async {
    final current = _state.subtitleTrack;
    final off = current == null || current.id == 'no';
    final choice = await showVideoTrackSheet(
      context: context,
      title: '字幕',
      tracks: _state.subtitleTracks,
      currentId: off ? null : current.id,
      includeOff: true,
    );
    if (!mounted || choice == null || !choice.picked) return;
    unawaited(_engine?.setSubtitleTrack(choice.id));
  }

  Widget _buildResumeNotice() {
    final position = _noticePosition;
    if (position == null) return const SizedBox.shrink();
    final maxWidth = math.min(430.0, MediaQuery.sizeOf(context).width - 24);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 4, 4, 4),
        decoration: BoxDecoration(
          color: const Color(0xF016171A),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.32),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.history_rounded,
              size: 16,
              color: Colors.white.withValues(alpha: 0.7),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                '已从 ${formatDuration(position)} 继续播放',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 4),
            TextButton(
              onPressed: () {
                _dismissNotice();
                _replay();
              },
              style: TextButton.styleFrom(
                foregroundColor: kPlayerAccent,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('从头播放'),
            ),
            PlayerIconButton(
              icon: Icons.close_rounded,
              tooltip: '关闭提示',
              size: 28,
              iconSize: 15,
              color: Colors.white60,
              onPressed: _dismissNotice,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLockBadge() {
    return Positioned(
      left: 0,
      top: 0,
      bottom: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Center(
            child: IgnorePointer(
              ignoring: !_unlockHintVisible,
              child: AnimatedOpacity(
                opacity: _unlockHintVisible ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                child: ExcludeSemantics(
                  excluding: !_unlockHintVisible,
                  child: PlayerSideButton(
                    icon: Icons.lock_open_rounded,
                    tooltip: '点击解锁',
                    onTap: _unlock,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUpNextCard() {
    final hasNext = _queueIndex < _queue.length - 1;
    final next = hasNext ? _queue[_queueIndex + 1] : null;
    return Container(
      constraints: BoxConstraints(
        maxWidth: math.min(430, MediaQuery.sizeOf(context).width - 28),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: const Color(0xF216171A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.40),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: kPlayerAccent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              hasNext ? Icons.skip_next_rounded : Icons.replay_rounded,
              size: 20,
              color: kPlayerAccent,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasNext ? '即将播放 · $_upNextSeconds 秒' : '播放完毕',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 10,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  next?.name ?? _item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (hasNext)
            TextButton(
              onPressed: _dismissUpNext,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white70,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 34),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 11.5),
              ),
              child: const Text('取消'),
            ),
          const SizedBox(width: 4),
          FilledButton(
            onPressed: hasNext
                ? () {
                    _dismissUpNext();
                    unawaited(_switchTo(_queueIndex + 1));
                  }
                : () {
                    _dismissUpNext();
                    _replay();
                  },
            style: FilledButton.styleFrom(
              backgroundColor: kPlayerAccent,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              minimumSize: const Size(0, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
              textStyle: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(hasNext ? '下一个' : '重新播放'),
          ),
        ],
      ),
    );
  }

  Future<void> _open({bool refreshStream = false, Duration? startAt}) async {
    final generation = ++_openGeneration;
    final started = DateTime.now();
    _openStart = started;
    _completionSaved = false;
    _noticeTimer?.cancel();
    _noticeTimer = null;
    setState(() {
      _noticePosition = null;
      _stage = '解析播放地址…';
      _openError = null;
      _resolveMs = null;
      _firstFrameMs = null;
      _streamHost = null;
      _streamUri = null;
      _streamHeaderCount = 0;
      _supportsRange = true;
      _hasHeaders = false;
    });

    try {
      final source = await ref
          .read(sourceServiceProvider)
          .sourceFor(_item.accountId);
      if (!mounted || generation != _openGeneration) return;

      var resumeAt = startAt;
      if (resumeAt == null) {
        final saved = await _progressService.get(_item.id);
        if (saved != null &&
            !saved.completed &&
            saved.position > const Duration(seconds: 1)) {
          resumeAt = saved.position;
        }
      }
      if (!mounted || generation != _openGeneration) return;

      final stream = refreshStream
          ? await source.refresh(_item)
          : await source.resolve(_item);
      if (!mounted || generation != _openGeneration) return;

      _resolveMs = DateTime.now().difference(started).inMilliseconds;
      _streamHost = stream.uri.host;
      _streamUri = stream.uri;
      _streamHeaderCount = stream.headers.length;
      _supportsRange = stream.supportsRange;
      _hasHeaders = stream.headers.isNotEmpty;
      setState(() => _stage = '打开视频…');

      // Video takes over the audio session; pause music explicitly so both
      // engines never play at the same time.
      await ref.read(playerControllerProvider.notifier).mediaPause();
      if (!mounted || generation != _openGeneration) return;

      final engine = ref.read(videoEngineFactoryProvider)(
        hwdec: _softwareDecode ? 'no' : null,
      );
      final subscription = engine.state.listen(_onEngineState);
      _engine = engine;
      _subscription = subscription;
      _surface = engine.buildSurface();
      await engine.load(stream, startAt: resumeAt);
      if (!mounted || generation != _openGeneration) {
        await subscription.cancel();
        if (identical(_engine, engine)) {
          _engine = null;
          _subscription = null;
          _surface = null;
        }
        await engine.dispose();
        return;
      }
      if ((_preferredSpeed - 1).abs() > 0.001) {
        await engine.setSpeed(_preferredSpeed);
      }
      if ((_preferredVolume - 1).abs() > 0.001) {
        await engine.setVolume(_preferredVolume);
      }
      await engine.play();
      if (!mounted || generation != _openGeneration) {
        await subscription.cancel();
        if (identical(_engine, engine)) {
          _engine = null;
          _subscription = null;
          _surface = null;
        }
        await engine.dispose();
        return;
      }
      setState(() => _stage = null);

      if (!widget.request.diagnostics &&
          resumeAt != null &&
          resumeAt > const Duration(seconds: 5)) {
        _showResumeNotice(resumeAt);
      }
    } catch (error) {
      if (!mounted || generation != _openGeneration) return;
      debugPrint('[MyMedia][video-open-error] $error');
      setState(() {
        _stage = null;
        _openError = error;
      });
    }
  }

  void _skipAfterError() {
    if (_queueIndex + 1 < _queue.length) {
      unawaited(_switchTo(_queueIndex + 1));
    } else {
      _close();
    }
  }

  void _onEngineState(VideoEngineState state) {
    if (!mounted) return;
    final firstFrame = _firstFrameMs;
    final wasPlaying = _state.playing;
    final wasComplete = _state.isComplete;
    if (state.playing || state.position > Duration.zero) {
      _startedPlayback = true;
    }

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
      _handleCompletion();
    }
    if (state.error != null) {
      _maybeRecover(state);
    }
  }

  Future<void> _togglePlay() async {
    final engine = _engine;
    if (engine == null) return;
    if (_state.isComplete) {
      _replay();
      return;
    }
    if (_state.playing) {
      await engine.pause();
    } else {
      await engine.play();
    }
  }

  void _replay() {
    _dismissUpNext();
    _completionSaved = false;
    final engine = _engine;
    if (engine == null) return;
    unawaited(engine.seek(Duration.zero));
    unawaited(engine.play());
  }

  Future<void> _retry() async {
    final position = _state.position;
    await _detachEngine();
    if (!mounted) return;
    await _open(
      refreshStream: true,
      startAt: position > const Duration(seconds: 1) ? position : null,
    );
  }

  Future<void> _retryWithSoftwareDecode() {
    _softwareDecode = true;
    return _retry();
  }

  Future<void> _detachEngine() async {
    _openGeneration++;
    await _subscription?.cancel();
    _subscription = null;
    final engine = _engine;
    _engine = null;
    _surface = null;
    _state = const VideoEngineState();
    if (engine != null) {
      // libmpv does not like a new Player opening while the previous one is
      // still tearing down, so wait for the full dispose before switching.
      try {
        await engine.dispose();
      } catch (error) {
        debugPrint('VideoEngine dispose failed: $error');
      }
    }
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
      await _detachEngine();
      if (!mounted) return;
      await _open(
        refreshStream: true,
        startAt: position > const Duration(seconds: 1) ? position : null,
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
        item: _item,
        position: position,
        duration: _state.duration,
        completed: completed,
      );
    } catch (_) {
      // Progress is best-effort; playback must never depend on it.
    }
  }

  void _showResumeNotice(Duration position) {
    _noticeTimer?.cancel();
    setState(() => _noticePosition = position);
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _noticePosition = null);
    });
  }

  void _dismissNotice() {
    _noticeTimer?.cancel();
    _noticeTimer = null;
    if (mounted && _noticePosition != null) {
      setState(() => _noticePosition = null);
    }
  }

  Future<void> _switchTo(int index) async {
    if (index < 0 || index >= _queue.length) return;
    if (index == _queueIndex && _engine != null && _openError == null) {
      return;
    }

    // Remember where the current video stopped before replacing its engine.
    await _saveProgress();
    await _detachEngine();
    _lastSavedPosition = null;
    _completionSaved = false;
    _dragging = false;
    _upNextTimer?.cancel();
    _upNextTimer = null;
    _hudTimer?.cancel();
    _hudVisible = false;

    if (!mounted) return;
    setState(() {
      _queueIndex = index;
      _item = _queue[index];
      _openError = null;
      _startedPlayback = false;
      _showUpNextCard = false;
      _stage = '准备中…';
      _controlsVisible = true;
    });
    await _open();
  }

  Future<void> _openPlaylist() async {
    unawaited(_saveProgress());
    final entries = await _progressService.all();
    final progressById = <String, VideoProgressEntry>{
      for (final entry in entries) entry.id: entry,
    };
    if (_state.position > Duration.zero) {
      progressById[_item.id] = VideoProgressEntry(
        id: _item.id,
        accountId: _item.accountId,
        path: _item.path,
        title: _item.name,
        position: _state.position,
        duration: _state.duration ?? progressById[_item.id]?.duration,
        completed: _state.isComplete,
        updatedAt: DateTime.now(),
      );
    }
    if (!mounted) return;
    final selected = await showVideoPlaylist(
      context: context,
      items: _queue,
      currentIndex: _queueIndex,
      progressById: progressById,
    );
    if (selected != null && selected != _queueIndex && mounted) {
      unawaited(_switchTo(selected));
    }
  }

  void _handleCompletion() {
    final hasNext = _queueIndex < _queue.length - 1;
    // Nothing to continue with: leave the last frame alone instead of showing
    // a "播放完毕 / 重新播放" card.
    if (!hasNext) return;
    if (_locked) {
      _upNextTimer?.cancel();
      _upNextTimer = Timer(const Duration(milliseconds: 800), () {
        if (mounted) unawaited(_switchTo(_queueIndex + 1));
      });
      return;
    }
    setState(() {
      _showUpNextCard = true;
      _upNextSeconds = 5;
    });
    _upNextTimer?.cancel();
    _upNextTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_upNextSeconds <= 1) {
        timer.cancel();
        _upNextTimer = null;
        setState(() => _showUpNextCard = false);
        unawaited(_switchTo(_queueIndex + 1));
        return;
      }
      setState(() => _upNextSeconds -= 1);
    });
  }

  void _dismissUpNext() {
    _upNextTimer?.cancel();
    _upNextTimer = null;
    if (mounted && _showUpNextCard) {
      setState(() => _showUpNextCard = false);
    }
  }

  void _lock() {
    HapticFeedback.mediumImpact();
    setState(() {
      _locked = true;
      _controlsVisible = false;
      _showUpNextCard = false;
      _showVideoInfo = false;
      _unlockHintVisible = true;
    });
    _unlockHintTimer?.cancel();
    _unlockHintTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || !_locked) return;
      setState(() => _unlockHintVisible = false);
    });
  }

  void _showUnlockHint() {
    if (!_locked) return;
    _unlockHintTimer?.cancel();
    if (!_unlockHintVisible) {
      setState(() => _unlockHintVisible = true);
    }
    _unlockHintTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || !_locked) return;
      setState(() => _unlockHintVisible = false);
    });
  }

  void _unlock() {
    _dismissUpNext();
    _unlockHintTimer?.cancel();
    _unlockHintTimer = null;
    HapticFeedback.selectionClick();
    setState(() {
      _locked = false;
      _unlockHintVisible = false;
      _controlsVisible = true;
    });
  }

  void _setVolume(double value) {
    final clamped = value.clamp(0.0, 1.0);
    _preferredVolume = clamped;
    if (clamped > 0.001) _lastAudibleVolume = clamped;
    unawaited(_engine?.setVolume(clamped));
  }

  void _toggleMute() {
    if (_preferredVolume > 0.001) {
      _lastAudibleVolume = _preferredVolume;
      _setVolume(0);
    } else {
      _setVolume(_lastAudibleVolume <= 0.001 ? 1 : _lastAudibleVolume);
    }
  }

  void _setSpeed(double value) {
    _preferredSpeed = value.clamp(0.25, 3.0);
    unawaited(_engine?.setSpeed(_preferredSpeed));
  }

  Future<void> _toggleFullscreen() async {
    final next = !_fullscreen;
    setState(() => _fullscreen = next);
    if (_isMobilePlatform) {
      try {
        if (next) {
          await SystemChrome.setEnabledSystemUIMode(
            SystemUiMode.immersiveSticky,
          );
          await SystemChrome.setPreferredOrientations([
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]);
        } else {
          await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
          await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
        }
      } catch (error) {
        debugPrint('Fullscreen failed: $error');
      }
    } else if (_isDesktopPlatform) {
      try {
        WindowManager.instance.getCurrent()?.isFullScreen = next;
      } catch (error) {
        debugPrint('Fullscreen failed: $error');
      }
    }
  }

  Future<void> _toggleOrientation() async {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final nextLandscape = !landscape;
    try {
      if (nextLandscape) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
        ]);
      }
    } catch (error) {
      debugPrint('Orientation failed: $error');
    }
  }

  Future<void> _readBrightness() async {
    try {
      final value = await ScreenBrightness.instance.application;
      if (value >= 0 && mounted) {
        setState(() => _brightness = value.clamp(0.05, 1.0));
      }
    } catch (_) {
      // Some platforms cannot report app brightness; keep the fallback.
    }
  }

  Future<void> _applyBrightness(double value) async {
    try {
      await ScreenBrightness.instance.setApplicationScreenBrightness(value);
    } catch (_) {
      // Brightness is best-effort.
    }
  }

  Future<void> _restorePlayerChrome() async {
    if (_isMobilePlatform) {
      try {
        await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      } catch (_) {}
      try {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      } catch (_) {}
      if (_brightnessChanged) {
        try {
          await ScreenBrightness.instance.resetApplicationScreenBrightness();
        } catch (_) {}
      }
    }
    if (_isDesktopPlatform && _fullscreen) {
      try {
        WindowManager.instance.getCurrent()?.isFullScreen = false;
      } catch (_) {}
    }
  }

  void _handlePanStart(DragStartDetails details) {
    if (_locked) return;
    _panMode = null;
    _panStart = details.localPosition;
    _panStartPosition = _state.position;
    _panStartVolume = _preferredVolume;
    _panStartBrightness = _brightness;
    _hudTimer?.cancel();
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    if (_locked) return;
    final size = MediaQuery.sizeOf(context);
    final delta = details.localPosition - _panStart;
    var mode = _panMode;
    if (mode == null) {
      if (delta.distance < 16) return;
      if (delta.dx.abs() > delta.dy.abs()) {
        mode = _PanMode.seek;
      } else {
        mode = _panStart.dx < size.width / 2
            ? _PanMode.brightness
            : _PanMode.volume;
      }
      _panMode = mode;
      if (mode == _PanMode.seek) {
        setState(() => _dragging = true);
      }
    }
    final vertical =
        (_panStart.dy - details.localPosition.dy) / (size.height * 0.6);

    switch (mode) {
      case _PanMode.seek:
        final duration = _state.duration;
        final maxMs = duration?.inMilliseconds ?? 0;
        var targetMs =
            _panStartPosition.inMilliseconds +
            (delta.dx / size.width * 120000).round();
        if (maxMs > 0) {
          targetMs = targetMs.clamp(0, maxMs);
        }
        if (targetMs < 0) targetMs = 0;
        final target = Duration(milliseconds: targetMs);
        setState(() => _dragPosition = target);
        final diff = target - _panStartPosition;
        _showHud(
          icon: diff.isNegative
              ? Icons.fast_rewind_rounded
              : Icons.fast_forward_rounded,
          title: formatDuration(target),
          detail: '${diff.isNegative ? '-' : '+'}${formatDuration(diff.abs())}',
          progress: maxMs <= 0 ? 0 : targetMs / maxMs,
          keep: true,
        );
      case _PanMode.brightness:
        final value = (_panStartBrightness + vertical).clamp(0.05, 1.0);
        _brightness = value;
        _brightnessChanged = true;
        unawaited(_applyBrightness(value));
        _showHud(
          icon: Icons.brightness_6_rounded,
          title: '亮度',
          detail: '${(value * 100).round()}%',
          progress: value,
        );
      case _PanMode.volume:
        final value = (_panStartVolume + vertical).clamp(0.0, 1.0);
        _setVolume(value);
        _showHud(
          icon: value <= 0.001
              ? Icons.volume_off_rounded
              : Icons.volume_up_rounded,
          title: '音量',
          detail: '${(value * 100).round()}%',
          progress: value,
        );
    }
  }

  void _handlePanEnd(DragEndDetails details) {
    final mode = _panMode;
    _panMode = null;
    if (mode == _PanMode.seek) {
      final engine = _engine;
      if (engine != null) {
        unawaited(engine.seek(_dragPosition));
      }
      setState(() => _dragging = false);
    }
    _hideHudSoon();
  }

  void _handlePanCancel() {
    _panMode = null;
    if (_dragging) {
      setState(() => _dragging = false);
    }
    _hideHudSoon();
  }

  void _showHud({
    required IconData icon,
    required String title,
    required String detail,
    required double progress,
    bool keep = false,
  }) {
    _hudTimer?.cancel();
    setState(() {
      _hudVisible = true;
      _hudIcon = icon;
      _hudTitle = title;
      _hudDetail = detail;
      _hudProgress = progress.clamp(0.0, 1.0);
    });
    if (!keep) {
      _hudTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _hudVisible = false);
      });
    }
  }

  void _hideHudSoon() {
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _hudVisible = false);
    });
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

class _GestureHud extends StatelessWidget {
  const _GestureHud({
    required this.icon,
    required this.title,
    required this.detail,
    required this.progress,
  });

  final IconData icon;
  final String title;
  final String detail;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 218,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.70),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 21, color: Colors.white),
              const SizedBox(width: 9),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (detail.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  detail,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.62),
                    fontSize: 11.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 3,
              backgroundColor: Colors.white.withValues(alpha: 0.20),
              color: kPlayerAccent,
            ),
          ),
        ],
      ),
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

/// Page-level error inside the player: the fixed sentence triple from the
/// design spec (title / what to do / verb-first action), with the raw
/// technical text tucked behind 「详情」.
class _ErrorCard extends StatefulWidget {
  const _ErrorCard({
    required this.error,
    required this.sourceId,
    this.midPlayback = false,
    required this.onRetry,
    required this.onBack,
    required this.onSkip,
  });

  final Object? error;
  final String sourceId;
  final bool midPlayback;
  final VoidCallback onRetry;
  final VoidCallback onBack;
  final VoidCallback onSkip;

  @override
  State<_ErrorCard> createState() => _ErrorCardState();
}

class _ErrorCardState extends State<_ErrorCard> {
  bool _showDetail = false;

  @override
  Widget build(BuildContext context) {
    final info = describePlaybackError(
      widget.error,
      video: true,
      midPlayback: widget.midPlayback,
      sourceId: widget.sourceId,
    );
    final copy = info.copy;
    final onAction = switch (copy.action) {
      AppErrorAction.retry ||
      AppErrorAction.continueScan ||
      AppErrorAction.rescrape => widget.onRetry,
      AppErrorAction.skip => widget.onSkip,
      AppErrorAction.editSource || AppErrorAction.reselectSource =>
        () => openSourceEditor(context, widget.sourceId),
      AppErrorAction.openSettings => () => context.go('/settings'),
    };
    final detail = info.detail;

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
          Row(
            children: [
              Icon(appErrorIcon(copy.kind), color: Colors.orangeAccent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  copy.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            copy.message,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 12,
              height: 1.55,
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 4),
            InkWell(
              onTap: () => setState(() => _showDetail = !_showDetail),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  _showDetail ? '收起详情' : '详情',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 11,
                  ),
                ),
              ),
            ),
            if (_showDetail)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 120),
                child: SingleChildScrollView(
                  child: SelectableText(
                    detail,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 11,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: widget.onBack, child: const Text('返回目录')),
              const SizedBox(width: 8),
              FilledButton(onPressed: onAction, child: Text(copy.actionLabel)),
            ],
          ),
        ],
      ),
    );
  }
}

String _sourceKindLabel(SourceKind kind) => switch (kind) {
  SourceKind.demo => '内置演示',
  SourceKind.webdav => 'WebDAV',
  SourceKind.smb => 'SMB',
  SourceKind.local => '本地目录',
};

class _VideoInfoPanel extends StatelessWidget {
  const _VideoInfoPanel({
    required this.item,
    required this.video,
    required this.sourceLabel,
    required this.sourceKind,
    required this.state,
    required this.stage,
    required this.streamUri,
    required this.streamHost,
    required this.streamHeaderCount,
    required this.supportsRange,
    required this.resolveMs,
    required this.firstFrameMs,
    required this.softwareDecode,
    required this.queueIndex,
    required this.queueLength,
    required this.onClose,
  });

  final MediaItem item;
  final VideoItem? video;
  final String? sourceLabel;
  final String? sourceKind;
  final VideoEngineState state;
  final String? stage;
  final Uri? streamUri;
  final String? streamHost;
  final int streamHeaderCount;
  final bool supportsRange;
  final int? resolveMs;
  final int? firstFrameMs;
  final bool softwareDecode;
  final int queueIndex;
  final int queueLength;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final meta = video;
    final duration = state.duration ?? meta?.duration;
    final position = state.position;
    final remaining = duration == null
        ? null
        : Duration(
            milliseconds: math.max(
              0,
              duration.inMilliseconds - position.inMilliseconds,
            ),
          );
    final bufferAheadMs =
        state.buffered.inMilliseconds - position.inMilliseconds;
    final frameWidth = state.width ?? state.videoTrack?.width;
    final frameHeight = state.height ?? state.videoTrack?.height;
    final sourceSummary = sourceLabel == null
        ? (sourceKind ?? '--')
        : sourceKind == null
        ? sourceLabel!
        : '$sourceLabel · $sourceKind';
    final host = streamUri == null
        ? (streamHost ?? '--')
        : streamUri!.host.isNotEmpty
        ? streamUri!.host
        : '本地文件';
    final audioTrack = state.audioTrack;
    final subtitleTrack = state.subtitleTrack;
    final subtitlesOff = subtitleTrack == null || subtitleTrack.id == 'no';

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
          child: Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: kPlayerAccent,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '视频信息',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              PlayerFlatIconButton(
                icon: Icons.close_rounded,
                tooltip: '关闭',
                size: 32,
                iconSize: 18,
                showTooltip: false,
                onPressed: onClose,
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Colors.white12),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _section('基本信息', [
                  _row('标题', item.name),
                  _row(
                    '类型',
                    meta == null
                        ? '视频'
                        : meta.isEpisode
                        ? '剧集'
                        : '电影',
                  ),
                  if (meta != null && meta.isEpisode) ...[
                    _row(
                      '剧名',
                      _pick(meta.showDisplayTitle) ??
                          _pick(meta.showTitle) ??
                          '--',
                    ),
                    _row('季 / 集', _episodeText(meta)),
                  ],
                  if (meta?.year != null) _row('年份', '${meta!.year}'),
                  if (meta?.tmdbId != null) _row('TMDB ID', '${meta!.tmdbId}'),
                  if (_pick(meta?.overview) != null)
                    _row('简介', meta!.overview!.trim(), multiline: true),
                ]),
                _section('文件与来源', [
                  _row('媒体源', sourceSummary),
                  _row('源 ID', item.accountId),
                  _row(
                    '文件格式',
                    _pick(meta?.format) ?? _pick(item.mimeType) ?? '--',
                  ),
                  _row('文件大小', formatBytes(meta?.size ?? item.size)),
                  _row('修改时间', _formatDateTime(meta?.mtime ?? item.mtime)),
                  _row('时长', formatDuration(duration)),
                  _row('海报缓存', meta?.posterPath == null ? '无' : '已缓存'),
                  _row('条目 ID', item.id, mono: true, selectable: true),
                  _row(
                    '文件路径',
                    item.path,
                    mono: true,
                    selectable: true,
                    multiline: true,
                  ),
                ]),
                _section('流与性能', [
                  _row('播放器', 'media_kit · libmpv'),
                  _row(
                    '流地址',
                    _formatStreamUri(streamUri),
                    mono: true,
                    selectable: true,
                    multiline: true,
                  ),
                  _row('协议', _pick(streamUri?.scheme) ?? '--'),
                  _row('主机', host),
                  _row(
                    '鉴权头',
                    streamHeaderCount > 0 ? '已注入 $streamHeaderCount 项' : '无',
                  ),
                  _row('Range', supportsRange ? '支持' : '不支持'),
                  _row('解析耗时', resolveMs == null ? '--' : '$resolveMs ms'),
                  _row(
                    '首帧耗时',
                    firstFrameMs == null ? '等待…' : '$firstFrameMs ms',
                  ),
                  _row('当前阶段', _pick(stage) ?? state.processingState.name),
                  _row(
                    '解码方式',
                    softwareDecode ? '软件解码 (hwdec=no)' : '平台默认 (自动)',
                  ),
                ]),
                _section('视频参数', [
                  _row('当前视频轨', _trackLabel(state.videoTrack)),
                  _row('视频编码', _pick(state.videoTrack?.codec) ?? '--'),
                  _row(
                    '画面尺寸',
                    frameWidth == null || frameHeight == null
                        ? '--'
                        : '$frameWidth × $frameHeight',
                  ),
                  _row(
                    '宽高比',
                    _formatAspect(state.videoAspect, frameWidth, frameHeight),
                  ),
                  _row('帧率', _formatFps(state.videoTrack?.fps)),
                  _row('视频码率', _formatBitrate(state.videoTrack?.bitrate)),
                  _row('像素格式', _pick(state.pixelFormat) ?? '--'),
                  _row('硬件像素格式', _pick(state.hwPixelFormat) ?? '--'),
                  _row('视频解码器', _pick(state.videoTrack?.decoder) ?? '--'),
                  _row(
                    '旋转',
                    state.videoRotation == null
                        ? '--'
                        : '${state.videoRotation}°',
                  ),
                  _row('视频轨道数', '${_actualTrackCount(state.videoTracks)}'),
                ]),
                _section('音频参数', [
                  _row('当前音轨', _trackLabel(audioTrack)),
                  _row('音轨编码', _pick(audioTrack?.codec) ?? '--'),
                  _row(
                    '音轨声道',
                    audioTrack?.channels == null
                        ? '--'
                        : '${audioTrack!.channels}',
                  ),
                  _row('音轨采样率', _formatSampleRate(audioTrack?.sampleRate)),
                  _row('音轨码率', _formatBitrate(audioTrack?.bitrate)),
                  _row('音轨语言', _pick(audioTrack?.language) ?? '--'),
                  _row('音轨数量', '${_actualTrackCount(state.audioTracks)}'),
                  _row('输出格式', _pick(state.audioFormat) ?? '--'),
                  _row('输出采样率', _formatSampleRate(state.audioSampleRate)),
                  _row(
                    '输出声道',
                    _formatChannels(
                      state.audioChannels,
                      state.audioChannelLayout,
                    ),
                  ),
                  _row('输出码率', _formatBitrate(state.audioBitrate)),
                  _row('输出设备', _pick(state.audioDevice) ?? '--'),
                ]),
                _section('字幕', [
                  _row(
                    '当前字幕',
                    subtitlesOff ? '关闭' : _trackLabel(subtitleTrack),
                  ),
                  _row(
                    '字幕编码',
                    subtitlesOff ? '--' : (_pick(subtitleTrack.codec) ?? '--'),
                  ),
                  _row(
                    '字幕语言',
                    subtitlesOff
                        ? '--'
                        : (_pick(subtitleTrack.language) ?? '--'),
                  ),
                  _row(
                    '字幕来源',
                    subtitlesOff
                        ? '--'
                        : (subtitleTrack.isExternal ? '外挂' : '内嵌'),
                  ),
                  _row('字幕轨道数', '${_actualTrackCount(state.subtitleTracks)}'),
                ]),
                _section('实时播放', [
                  _row('状态', _playbackStatus(state)),
                  _row(
                    '进度',
                    '${formatDuration(position)} / ${formatDuration(duration)}',
                  ),
                  _row(
                    '剩余时间',
                    remaining == null ? '--' : formatDuration(remaining),
                  ),
                  _row(
                    '进度百分比',
                    duration == null
                        ? '--'
                        : '${(state.progress * 100).toStringAsFixed(1)}%',
                  ),
                  _row(
                    '已缓冲',
                    '${formatDuration(state.buffered)}'
                        '${bufferAheadMs > 0 ? ' · 领先 ${formatDuration(Duration(milliseconds: bufferAheadMs))}' : ''}',
                  ),
                  _row(
                    '音量',
                    '${(state.volume * 100).round()}%'
                        '${state.volume <= 0.001 ? ' · 静音' : ''}',
                  ),
                  _row('倍速', formatSpeed(state.speed)),
                  _row('缓冲中', state.isLoading ? '是' : '否'),
                  _row(
                    '播放队列',
                    queueLength > 1
                        ? '第 ${queueIndex + 1} / $queueLength 个'
                        : '单个视频',
                  ),
                  if (_pick(state.error) != null)
                    _row('错误', state.error!.trim(), error: true),
                ]),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _section(String title, List<Widget> rows) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 11,
                decoration: BoxDecoration(
                  color: kPlayerAccent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...rows,
        ],
      ),
    );
  }

  Widget _row(
    String label,
    String value, {
    bool mono = false,
    bool selectable = false,
    bool multiline = false,
    bool error = false,
  }) {
    final valueStyle = TextStyle(
      color: error
          ? const Color(0xFFFF8A80)
          : Colors.white.withValues(alpha: 0.86),
      fontSize: 11.5,
      height: 1.45,
      fontFamily: mono ? 'monospace' : null,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.46),
                fontSize: 11.5,
                height: 1.45,
              ),
            ),
          ),
          Expanded(
            child: selectable && value.isNotEmpty
                ? SelectableText(value, style: valueStyle)
                : Text(
                    value,
                    maxLines: multiline ? null : 3,
                    overflow: multiline ? null : TextOverflow.ellipsis,
                    style: valueStyle,
                  ),
          ),
        ],
      ),
    );
  }

  static String? _pick(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String _trackLabel(VideoTrackInfo? track) {
    if (track == null) return '自动';
    return track.label;
  }

  static int _actualTrackCount(List<VideoTrackInfo> tracks) {
    return tracks
        .where((track) => track.id != 'auto' && track.id != 'no')
        .length;
  }

  static String _episodeText(VideoItem video) {
    final parts = <String>[];
    if (video.episodeLabel.isNotEmpty) parts.add(video.episodeLabel);
    if (video.season != null) parts.add('第 ${video.season} 季');
    if (video.episode != null) parts.add('第 ${video.episode} 集');
    return parts.isEmpty ? '--' : parts.join(' · ');
  }

  static String _playbackStatus(VideoEngineState state) {
    return switch (state.processingState) {
      VideoProcessingState.idle => '空闲',
      VideoProcessingState.loading => '加载中',
      VideoProcessingState.buffering => '缓冲中',
      VideoProcessingState.ready => state.playing ? '播放中' : '已暂停',
      VideoProcessingState.completed => '播放完毕',
      VideoProcessingState.error => '错误',
    };
  }

  static String _formatDateTime(DateTime? value) {
    if (value == null) return '--';
    final local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  static String _formatStreamUri(Uri? uri) {
    if (uri == null) return '--';
    if (uri.scheme == 'file') {
      try {
        return uri.toFilePath();
      } catch (_) {
        return uri.toString();
      }
    }
    final port = uri.hasPort ? ':${uri.port}' : '';
    final query = uri.hasQuery ? '?…' : '';
    return '${uri.scheme}://${uri.host}$port${uri.path}$query';
  }

  static String _formatAspect(double? aspect, int? width, int? height) {
    var value = aspect;
    if (value == null && width != null && height != null && height > 0) {
      value = width / height;
    }
    if (value == null || value <= 0 || !value.isFinite) return '--';
    return '${value.toStringAsFixed(value >= 10 ? 1 : 2)} : 1';
  }

  static String _formatFps(double? fps) {
    if (fps == null || fps <= 0 || !fps.isFinite) return '--';
    final rounded = (fps * 1000).round() / 1000;
    final text = rounded == rounded.roundToDouble()
        ? rounded.toInt().toString()
        : rounded
              .toStringAsFixed(3)
              .replaceFirst(RegExp(r'0+$'), '')
              .replaceFirst(RegExp(r'\.$'), '');
    return '$text fps';
  }

  static String _formatBitrate(num? value) {
    if (value == null || value <= 0 || !value.isFinite) return '--';
    final bits = value.toDouble();
    if (bits >= 1000000) {
      return '${(bits / 1000000).toStringAsFixed(2)} Mbps';
    }
    if (bits >= 1000) return '${(bits / 1000).toStringAsFixed(0)} kbps';
    return '${bits.toStringAsFixed(0)} bps';
  }

  static String _formatSampleRate(int? sampleRate) {
    if (sampleRate == null || sampleRate <= 0) return '--';
    return '$sampleRate Hz';
  }

  static String _formatChannels(int? channels, String? layout) {
    final parts = <String>[];
    if (channels != null && channels > 0) parts.add('$channels 声道');
    final cleanLayout = _pick(layout);
    if (cleanLayout != null) parts.add(cleanLayout);
    return parts.isEmpty ? '--' : parts.join(' · ');
  }
}

class _DiagnosticsPanel extends StatelessWidget {
  const _DiagnosticsPanel({
    required this.itemName,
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

  final String itemName;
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
                  _diag('文件', itemName),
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
                    '提示：字幕由 libmpv/libass 渲染，保留 ASS 样式与字体；'
                    '若某条字幕轨不显示，可能是片源自带字幕轨损坏，可切换其他字幕轨。',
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
