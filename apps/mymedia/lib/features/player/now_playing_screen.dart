import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../domain/playback.dart';
import '../../domain/track.dart';
import '../../ui/glass.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'lyrics_sheet.dart';
import 'player_controller.dart';
import 'queue_sheet.dart';

class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final track = state.currentTrack;
    final colors = context.appColors;

    if (track == null) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              PageTopBar(title: '正在播放', onBack: () => context.pop()),
              const Expanded(
                child: EmptyState(
                  icon: Icons.music_off_rounded,
                  title: '还没有正在播放的歌曲',
                  message: '从首页或曲库选一首歌开始。',
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isWide = MediaQuery.sizeOf(context).width >= 900;
    final controller = ref.read(playerControllerProvider.notifier);
    final favorites = ref.watch(favoriteIdsProvider).value ?? const {};
    final isFavorite = favorites.contains(track.id);
    final gradient = coverGradientFor(track, colors).last;
    void toggleFavorite() {
      ref.read(libraryServiceProvider).toggleFavorite(track.id);
    }

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [gradient.withValues(alpha: 0.08), colors.background],
                begin: Alignment.topCenter,
                end: Alignment.center,
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                PageTopBar(
                  title: '正在播放',
                  onBack: () => context.pop(),
                  actions: [
                    IconButton(
                      onPressed: () => _showInfo(context, track),
                      tooltip: '歌曲信息',
                      icon: Icon(
                        Icons.info_outline_rounded,
                        size: 20,
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: isWide
                      ? _WideBody(
                          state: state,
                          track: track,
                          controller: controller,
                          isFavorite: isFavorite,
                          onQueue: () => _openQueue(context),
                          onLyrics: () => _openLyrics(context, track),
                          onFavorite: toggleFavorite,
                        )
                      : _NarrowBody(
                          state: state,
                          track: track,
                          controller: controller,
                          isFavorite: isFavorite,
                          onQueue: () => _openQueue(context),
                          onLyrics: () => _openLyrics(context, track),
                          onFavorite: toggleFavorite,
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openQueue(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const QueueSheet(),
    );
  }

  void _openLyrics(BuildContext context, Track track) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => LyricsSheet(track: track),
    );
  }

  void _showInfo(BuildContext context, Track track) {
    final colors = context.appColors;
    showDialog<void>(
      context: context,
      builder: (context) {
        return GlassDialog(
          title: track.displayTitle,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
          child: SelectableText(
            [
              '艺术家：${track.displayArtist}',
              '专辑：${track.displayAlbum}',
              '路径：${track.path}',
              '格式：${track.format ?? '未知'}',
              '码率：${track.bitrate == null ? '未知' : '${track.bitrate} kbps'}',
              '采样率：${track.sampleRate == null ? '未知' : '${track.sampleRate} Hz'}',
              '大小：${formatBytes(track.size)}',
              '元数据：${track.metadataState.name}',
            ].join('\n'),
            style: TextStyle(fontSize: 13, height: 1.7, color: colors.text),
          ),
        );
      },
    );
  }
}

class _NarrowBody extends StatelessWidget {
  const _NarrowBody({
    required this.state,
    required this.track,
    required this.controller,
    required this.isFavorite,
    required this.onQueue,
    required this.onLyrics,
    required this.onFavorite,
  });

  final PlayerViewState state;
  final Track track;
  final PlayerController controller;
  final bool isFavorite;
  final VoidCallback onQueue;
  final VoidCallback onLyrics;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final coverSize = math.min(width - 64, 320.0);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: _PlayerCard(
        state: state,
        track: track,
        controller: controller,
        isFavorite: isFavorite,
        isWide: false,
        coverSize: coverSize,
        onQueue: onQueue,
        onLyrics: onLyrics,
        onFavorite: onFavorite,
      ),
    );
  }
}

class _WideBody extends StatelessWidget {
  const _WideBody({
    required this.state,
    required this.track,
    required this.controller,
    required this.isFavorite,
    required this.onQueue,
    required this.onLyrics,
    required this.onFavorite,
  });

  final PlayerViewState state;
  final Track track;
  final PlayerController controller;
  final bool isFavorite;
  final VoidCallback onQueue;
  final VoidCallback onLyrics;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final coverSize = math.min(width * 0.30, 360.0);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: _PlayerCard(
            state: state,
            track: track,
            controller: controller,
            isFavorite: isFavorite,
            isWide: true,
            coverSize: coverSize,
            onQueue: onQueue,
            onLyrics: onLyrics,
            onFavorite: onFavorite,
          ),
        ),
      ),
    );
  }
}

class _PlayerCard extends StatelessWidget {
  const _PlayerCard({
    required this.state,
    required this.track,
    required this.controller,
    required this.isFavorite,
    required this.isWide,
    required this.coverSize,
    required this.onQueue,
    required this.onLyrics,
    required this.onFavorite,
  });

  final PlayerViewState state;
  final Track track;
  final PlayerController controller;
  final bool isFavorite;
  final bool isWide;
  final double coverSize;
  final VoidCallback onQueue;
  final VoidCallback onLyrics;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final gradient = coverGradientFor(track, colors);

    final cover = Hero(
      tag: 'cover-${track.id}',
      child: CoverArt(
        track: track,
        size: coverSize,
        radius: 18,
        showShadow: true,
      ),
    );

    if (isWide) {
      return SurfaceCard(
        padding: const EdgeInsets.all(24),
        child: Stack(
          children: [
            Positioned(
              right: -70,
              top: -90,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      gradient.last.withValues(alpha: 0.16),
                      gradient.last.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: Center(child: cover)),
                const SizedBox(width: 32),
                Expanded(
                  flex: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _NowLabel(state: state),
                      const SizedBox(height: 12),
                      _TrackHeader(track: track, centered: false),
                      const SizedBox(height: 10),
                      _MetaChips(track: track, alignment: WrapAlignment.start),
                      const SizedBox(height: 20),
                      _SeekBar(
                        position: state.position,
                        duration: state.duration,
                        onSeek: controller.seek,
                      ),
                      if (state.error != null)
                        _ErrorLine(message: state.error!),
                      _Controls(state: state, controller: controller),
                      const SizedBox(height: 8),
                      _BottomActions(
                        isWide: true,
                        isFavorite: isFavorite,
                        volume: state.volume,
                        onQueue: onQueue,
                        onLyrics: onLyrics,
                        onFavorite: onFavorite,
                        onVolume: controller.setVolume,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        SurfaceCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              _NowLabel(state: state),
              const SizedBox(height: 14),
              cover,
              const SizedBox(height: 18),
              _TrackHeader(track: track, centered: true),
              const SizedBox(height: 10),
              _MetaChips(track: track),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SurfaceCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            children: [
              _SeekBar(
                position: state.position,
                duration: state.duration,
                onSeek: controller.seek,
              ),
              if (state.error != null) _ErrorLine(message: state.error!),
              _Controls(state: state, controller: controller),
              const SizedBox(height: 4),
              _BottomActions(
                isWide: false,
                isFavorite: isFavorite,
                volume: state.volume,
                onQueue: onQueue,
                onLyrics: onLyrics,
                onFavorite: onFavorite,
                onVolume: controller.setVolume,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NowLabel extends StatelessWidget {
  const _NowLabel({required this.state});

  final PlayerViewState state;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Row(
      children: [
        Container(
          width: 5,
          height: 5,
          decoration: BoxDecoration(
            color: colors.accent,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '正在播放',
          style: TextStyle(
            fontSize: 10.5,
            letterSpacing: 1.1,
            fontWeight: FontWeight.w600,
            color: colors.accent,
          ),
        ),
        const Spacer(),
        StatusChip(
          label: state.isPlaying ? '播放中' : '已暂停',
          color: state.isPlaying ? colors.success : colors.muted,
        ),
      ],
    );
  }
}

class _TrackHeader extends StatelessWidget {
  const _TrackHeader({required this.track, required this.centered});

  final Track track;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          track.displayTitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.left,
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontSize: centered ? 23 : 28),
        ),
        const SizedBox(height: 6),
        Text(
          '${track.displayArtist} · ${track.displayAlbum}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.left,
          style: TextStyle(fontSize: 12.5, color: colors.muted),
        ),
      ],
    );
  }
}

class _MetaChips extends StatelessWidget {
  const _MetaChips({
    required this.track,
    this.alignment = WrapAlignment.center,
  });

  final Track track;
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) {
    final format = track.format?.toUpperCase();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: alignment,
      children: [
        if (format != null && format.isNotEmpty) MetricChip(label: format),
        if (track.bitrate != null) MetricChip(label: '${track.bitrate} kbps'),
        if (track.sampleRate != null)
          MetricChip(
            label: '${(track.sampleRate! / 1000).toStringAsFixed(1)} kHz',
          ),
        MetricChip(label: track.metadataState.name),
      ],
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({
    required this.position,
    required this.duration,
    required this.onSeek,
  });

  final Duration position;
  final Duration? duration;
  final ValueChanged<Duration> onSeek;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final total = widget.duration?.inMilliseconds ?? 0;
    final maxValue = total <= 0 ? 1.0 : total.toDouble();
    final value = (_dragValue ?? widget.position.inMilliseconds.toDouble())
        .clamp(0.0, maxValue);

    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(trackHeight: 3),
          child: Slider(
            value: value,
            max: maxValue,
            onChanged: total <= 0
                ? null
                : (next) => setState(() => _dragValue = next),
            onChangeEnd: total <= 0
                ? null
                : (next) {
                    setState(() => _dragValue = null);
                    widget.onSeek(Duration(milliseconds: next.round()));
                  },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                formatDuration(Duration(milliseconds: value.round())),
                style: TextStyle(fontSize: 10.5, color: colors.muted),
              ),
              Text(
                formatDuration(widget.duration),
                style: TextStyle(fontSize: 10.5, color: colors.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.state, required this.controller});

  final PlayerViewState state;
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          onPressed: controller.toggleShuffle,
          tooltip: '随机播放',
          icon: Icon(
            Icons.shuffle_rounded,
            size: 19,
            color: state.shuffle ? colors.accent : colors.muted,
          ),
        ),
        IconButton(
          onPressed: controller.previous,
          tooltip: '上一首',
          iconSize: 28,
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        const SizedBox(width: 10),
        Material(
          color: colors.accent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: controller.togglePlayPause,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            child: SizedBox(
              width: 60,
              height: 60,
              child: state.isLoading
                  ? Padding(
                      padding: const EdgeInsets.all(18),
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: colors.onAccent,
                      ),
                    )
                  : Icon(
                      state.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: colors.onAccent,
                      size: 32,
                    ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        IconButton(
          onPressed: controller.next,
          tooltip: '下一首',
          iconSize: 28,
          icon: const Icon(Icons.skip_next_rounded),
        ),
        IconButton(
          onPressed: controller.cycleRepeat,
          tooltip: '循环模式',
          icon: Icon(
            state.repeatMode == RepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            size: 19,
            color: state.repeatMode == RepeatMode.off
                ? colors.muted
                : colors.accent,
          ),
        ),
      ],
    );
  }
}

class _BottomActions extends StatelessWidget {
  const _BottomActions({
    required this.isWide,
    required this.isFavorite,
    required this.volume,
    required this.onQueue,
    required this.onLyrics,
    required this.onFavorite,
    required this.onVolume,
  });

  final bool isWide;
  final bool isFavorite;
  final double volume;
  final VoidCallback onQueue;
  final VoidCallback onLyrics;
  final VoidCallback onFavorite;
  final ValueChanged<double> onVolume;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isDesktop =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux;

    return Row(
      mainAxisAlignment: isWide
          ? MainAxisAlignment.start
          : MainAxisAlignment.spaceEvenly,
      children: [
        IconButton(
          onPressed: onQueue,
          tooltip: '播放队列',
          icon: Icon(Icons.queue_music_rounded, color: colors.muted),
        ),
        IconButton(
          onPressed: onLyrics,
          tooltip: '歌词',
          icon: Icon(Icons.lyrics_outlined, color: colors.muted),
        ),
        IconButton(
          onPressed: onFavorite,
          tooltip: isFavorite ? '取消收藏' : '收藏',
          icon: Icon(
            isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: isFavorite ? colors.accent : colors.muted,
          ),
        ),
        if (isDesktop) ...[
          const SizedBox(width: 14),
          Icon(Icons.volume_down_rounded, size: 17, color: colors.muted),
          SizedBox(
            width: 130,
            child: Slider(value: volume.clamp(0.0, 1.0), onChanged: onVolume),
          ),
        ],
      ],
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline_rounded, size: 14, color: colors.danger),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: colors.danger),
            ),
          ),
        ],
      ),
    );
  }
}
