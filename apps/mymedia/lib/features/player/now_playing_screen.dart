import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../domain/playback.dart';
import '../../domain/track.dart';
import '../../ui/glass.dart';
import '../../ui/spring_menu.dart';
import '../../ui/spring_buttons.dart';
import '../../ui/spring_press.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'lyrics_sheet.dart';
import 'lyrics_view.dart';
import 'player_controller.dart';
import 'queue_sheet.dart';

class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final track = state.currentTrack;
    final colors = context.appColors;
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    if (track == null) {
      return Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          child: Column(
            children: [
              _PlayerTopBar(
                track: null,
                isWide: isWide,
                trailing: const [],
                onClose: () => _close(context),
              ),
              const Expanded(
                child: EmptyState(
                  icon: Icons.music_off_rounded,
                  title: '还没有正在播放的歌曲',
                ),
              ),
            ],
          ),
        ),
      );
    }

    final controller = ref.read(playerControllerProvider.notifier);
    final favorites = ref.watch(favoriteIdsProvider).value ?? const {};
    final isFavorite = favorites.contains(track.id);
    void toggleFavorite() {
      ref.read(libraryServiceProvider).toggleFavorite(track.id);
    }

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _PlayerBackdrop(track: track),
          SafeArea(
            child: Column(
              children: [
                _PlayerTopBar(
                  track: track,
                  isWide: isWide,
                  onClose: () => _close(context),
                  trailing: isWide
                      ? [
                          _PlayerIconButton(
                            icon: Icons.queue_music_rounded,
                            size: 22,
                            tooltip: '播放列表',
                            onTap: () => showPlaybackQueue(context),
                          ),
                          const SizedBox(width: 2),
                          _PlayerIconButton(
                            icon: Icons.info_outline_rounded,
                            size: 22,
                            tooltip: '歌曲信息',
                            onTap: () => _showInfo(context, track),
                          ),
                        ]
                      : [
                          SpringMenuButton(
                            items: _mobileMenuItems(context, track),
                            tooltip: '更多',
                            icon: Icons.more_vert_rounded,
                            iconColor: colors.text,
                            surface: false,
                            buttonSize: 44,
                          ),
                        ],
                ),
                Expanded(
                  child: isWide
                      ? _DesktopPlayer(
                          state: state,
                          track: track,
                          controller: controller,
                          isFavorite: isFavorite,
                          onFavorite: toggleFavorite,
                        )
                      : _MobilePlayer(
                          state: state,
                          track: track,
                          controller: controller,
                          isFavorite: isFavorite,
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

  List<SpringMenuItem> _mobileMenuItems(BuildContext context, Track track) {
    return [
      SpringMenuItem(
        icon: Icons.queue_music_rounded,
        label: '播放列表',
        onTap: () => showPlaybackQueue(context),
      ),
      SpringMenuItem(
        icon: Icons.lyrics_outlined,
        label: '歌词',
        dividerAfter: true,
        onTap: () => _openLyrics(context, track),
      ),
      SpringMenuItem(
        icon: Icons.info_outline_rounded,
        label: '歌曲信息',
        onTap: () => _showInfo(context, track),
      ),
    ];
  }

  void _close(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  void _openLyrics(BuildContext context, Track track) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.32),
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

/// The tinted wash behind the player. It takes its colour from the same
/// album-derived gradient as the artwork, so each track changes the mood of
/// the whole page rather than sitting on a flat panel.
class _PlayerBackdrop extends StatelessWidget {
  const _PlayerBackdrop({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tint = coverGradientFor(track, colors).last;
    final top = Color.lerp(colors.background, tint, dark ? 0.58 : 0.26)!;
    final mid = Color.lerp(colors.background, tint, dark ? 0.24 : 0.12)!;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, mid, colors.background],
          stops: const [0, 0.52, 1],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -190,
            left: -100,
            right: -100,
            height: 620,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.topCenter,
                    radius: 0.72,
                    colors: [
                      tint.withValues(alpha: dark ? 0.30 : 0.16),
                      tint.withValues(alpha: 0),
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
}

class _PlayerTopBar extends StatelessWidget {
  const _PlayerTopBar({
    required this.track,
    required this.isWide,
    required this.trailing,
    required this.onClose,
  });

  final Track? track;
  final bool isWide;
  final List<Widget> trailing;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isMacOS = Theme.of(context).platform == TargetPlatform.macOS;
    final current = track;

    return Padding(
      padding: EdgeInsets.fromLTRB(isMacOS ? 84 : 8, 4, 8, 4),
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            _PlayerIconButton(
              icon: Icons.keyboard_arrow_down_rounded,
              size: 30,
              tooltip: '收起',
              onTap: onClose,
            ),
            if (isWide) ...[
              const SizedBox(width: 6),
              Text(
                '正在播放',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colors.text,
                ),
              ),
            ],
            Expanded(
              child: isWide || current == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _sourceLabel(current),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.2,
                              color: colors.muted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            current.displayArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: colors.text,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            if (trailing.isEmpty) const SizedBox(width: 44) else ...trailing,
          ],
        ),
      ),
    );
  }

  String _sourceLabel(Track track) {
    final album = track.album?.trim();
    if (album == null || album.isEmpty) {
      return '正在播放';
    }
    return '播放自「${track.displayAlbum}」';
  }
}

class _MobilePlayer extends StatelessWidget {
  const _MobilePlayer({
    required this.state,
    required this.track,
    required this.controller,
    required this.isFavorite,
    required this.onFavorite,
  });

  final PlayerViewState state;
  final Track track;
  final PlayerController controller;
  final bool isFavorite;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = MediaQuery.sizeOf(context).width;
        final maxCover = math.min(width - 48, 390.0);
        final chrome = 356.0 + (state.error == null ? 0.0 : 32.0);
        final available = constraints.maxHeight - chrome;
        final scrolls = available < 220;
        final cover = scrolls
            ? math.min(maxCover, math.max(200.0, constraints.maxHeight * 0.42))
            : math.min(maxCover, available);

        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: _PlayerCover(track: track, size: cover, wide: false),
            ),
            const SizedBox(height: 26),
            CurrentLyricLine(track: track, height: 52, fontSize: 18),
            const SizedBox(height: 20),
            _TrackTitleRow(
              track: track,
              isFavorite: isFavorite,
              onFavorite: onFavorite,
              wide: false,
            ),
            const SizedBox(height: 14),
            _SeekBar(
              position: state.position,
              duration: state.duration,
              onSeek: controller.seek,
            ),
            if (state.error != null)
              _ErrorLine(message: state.error!, onRetry: controller.retry),
            SizedBox(height: scrolls ? 24 : 36),
            _TransportControls(
              state: state,
              controller: controller,
              wide: false,
            ),
          ],
        );

        if (scrolls) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
            child: content,
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
          child: content,
        );
      },
    );
  }
}

class _DesktopPlayer extends StatelessWidget {
  const _DesktopPlayer({
    required this.state,
    required this.track,
    required this.controller,
    required this.isFavorite,
    required this.onFavorite,
  });

  final PlayerViewState state;
  final Track track;
  final PlayerController controller;
  final bool isFavorite;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = math.min(constraints.maxWidth - 80, 1280.0);
        return Center(
          child: SizedBox(
            width: contentWidth,
            height: constraints.maxHeight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
              child: Column(
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 5, child: _DesktopArtwork(track: track)),
                        const SizedBox(width: 56),
                        Expanded(
                          flex: 6,
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 660),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _DesktopTitleBlock(
                                    track: track,
                                    isFavorite: isFavorite,
                                    onFavorite: onFavorite,
                                  ),
                                  const SizedBox(height: 18),
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 13,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colors.accent.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Text(
                                          '歌词',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: colors.accent,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Divider(
                                          height: 1,
                                          color: colors.text.withValues(
                                            alpha: 0.06,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Expanded(
                                    child: LyricsView(
                                      track: track,
                                      alignment: TextAlign.center,
                                      activeSize: 28,
                                      inactiveSize: 18.5,
                                      itemExtent: 76,
                                      horizontalPadding: 24,
                                      anchor: 0.40,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  _DesktopControlBar(state: state, controller: controller),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DesktopArtwork extends StatelessWidget {
  const _DesktopArtwork({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final tint = coverGradientFor(track, context.appColors).last;
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = math.min(
          constraints.maxWidth - 12,
          constraints.maxHeight - 24,
        );
        final side = math.max(180.0, math.min(available, 560.0));
        return Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      radius: 0.62,
                      colors: [
                        tint.withValues(alpha: 0.24),
                        tint.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            _PlayerCover(track: track, size: side, wide: true),
          ],
        );
      },
    );
  }
}

class _DesktopTitleBlock extends StatelessWidget {
  const _DesktopTitleBlock({
    required this.track,
    required this.isFavorite,
    required this.onFavorite,
  });

  final Track track;
  final bool isFavorite;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                track.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 34,
                  height: 1.12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.8,
                  color: colors.text,
                ),
              ),
            ),
            const SizedBox(width: 16),
            IconButton(
              onPressed: onFavorite,
              tooltip: isFavorite ? '取消收藏' : '收藏',
              iconSize: 30,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              icon: Icon(
                isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: isFavorite ? colors.accent : colors.muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Flexible(
              child: _DesktopMetaLine(label: '专辑', value: track.displayAlbum),
            ),
            const SizedBox(width: 24),
            Flexible(
              child: _DesktopMetaLine(label: '歌手', value: track.displayArtist),
            ),
          ],
        ),
      ],
    );
  }
}

class _DesktopMetaLine extends StatelessWidget {
  const _DesktopMetaLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label：',
            style: TextStyle(
              fontSize: 12.5,
              color: colors.muted.withValues(alpha: 0.7),
            ),
          ),
          TextSpan(
            text: value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: colors.muted,
            ),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _DesktopControlBar extends StatelessWidget {
  const _DesktopControlBar({required this.state, required this.controller});

  final PlayerViewState state;
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SeekBar(
          position: state.position,
          duration: state.duration,
          onSeek: controller.seek,
        ),
        if (state.error != null)
          _ErrorLine(message: state.error!, onRetry: controller.retry),
        const SizedBox(height: 2),
        SizedBox(
          height: 92,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                children: [
                  _TransportButton(
                    icon: Icons.shuffle_rounded,
                    tooltip: '随机播放',
                    size: 24,
                    color: state.shuffle ? colors.accent : colors.muted,
                    onTap: controller.toggleShuffle,
                  ),
                  const SizedBox(width: 2),
                  _TransportButton(
                    icon: state.repeatMode == RepeatMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    tooltip: '循环模式',
                    size: 24,
                    color: state.repeatMode == RepeatMode.off
                        ? colors.muted
                        : colors.accent,
                    onTap: controller.cycleRepeat,
                  ),
                  const Spacer(),
                  SizedBox(
                    width: 210,
                    child: _VolumeRow(
                      volume: state.volume,
                      onVolume: controller.setVolume,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _TransportButton(
                    icon: Icons.skip_previous_rounded,
                    tooltip: '上一首',
                    size: 40,
                    color: colors.text,
                    onTap: controller.previous,
                  ),
                  const SizedBox(width: 18),
                  _PlayButton(state: state, controller: controller, side: 88),
                  const SizedBox(width: 18),
                  _TransportButton(
                    icon: Icons.skip_next_rounded,
                    tooltip: '下一首',
                    size: 40,
                    color: colors.text,
                    onTap: controller.next,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlayerCover extends StatelessWidget {
  const _PlayerCover({
    required this.track,
    required this.size,
    required this.wide,
  });

  final Track track;
  final double size;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final art = CoverArt(
      track: track,
      size: size,
      radius: wide ? 16 : 14,
      showShadow: true,
    );
    // The desktop route fades around a shared-element cover. The phone route
    // slides the whole page from the bottom, so a Hero flight there would
    // leave the artwork slot empty while the page is still visible.
    if (!wide) {
      return art;
    }
    return Hero(tag: 'cover-${track.id}', child: art);
  }
}

class _TrackTitleRow extends StatelessWidget {
  const _TrackTitleRow({
    required this.track,
    required this.isFavorite,
    required this.onFavorite,
    required this.wide,
  });

  final Track track;
  final bool isFavorite;
  final VoidCallback onFavorite;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                track.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: wide ? 30 : 25,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: colors.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                track.displayArtist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: wide ? 14 : 13,
                  fontWeight: FontWeight.w500,
                  color: colors.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        IconButton(
          onPressed: onFavorite,
          tooltip: isFavorite ? '取消收藏' : '收藏',
          iconSize: wide ? 30 : 27,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          icon: Icon(
            isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: isFavorite ? colors.accent : colors.muted,
          ),
        ),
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
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: colors.accent,
            inactiveTrackColor: colors.text.withValues(alpha: 0.16),
            thumbColor: colors.accent,
            overlayColor: colors.accent.withValues(alpha: 0.12),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
          ),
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
                style: TextStyle(fontSize: 11, color: colors.muted),
              ),
              Text(
                formatDuration(widget.duration),
                style: TextStyle(fontSize: 11, color: colors.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TransportControls extends StatelessWidget {
  const _TransportControls({
    required this.state,
    required this.controller,
    required this.wide,
  });

  final PlayerViewState state;
  final PlayerController controller;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final playSide = wide ? 88.0 : 80.0;
    final sideIcon = wide ? 42.0 : 38.0;
    final smallIcon = wide ? 26.0 : 24.0;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _TransportButton(
          icon: Icons.shuffle_rounded,
          tooltip: '随机播放',
          size: smallIcon,
          color: state.shuffle ? colors.accent : colors.muted,
          onTap: controller.toggleShuffle,
        ),
        _TransportButton(
          icon: Icons.skip_previous_rounded,
          tooltip: '上一首',
          size: sideIcon,
          color: colors.text,
          onTap: controller.previous,
        ),
        _PlayButton(state: state, controller: controller, side: playSide),
        _TransportButton(
          icon: Icons.skip_next_rounded,
          tooltip: '下一首',
          size: sideIcon,
          color: colors.text,
          onTap: controller.next,
        ),
        _TransportButton(
          icon: state.repeatMode == RepeatMode.one
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          tooltip: '循环模式',
          size: smallIcon,
          color: state.repeatMode == RepeatMode.off
              ? colors.muted
              : colors.accent,
          onTap: controller.cycleRepeat,
        ),
      ],
    );
  }
}

class _TransportButton extends StatelessWidget {
  const _TransportButton({
    required this.icon,
    required this.tooltip,
    required this.size,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final double size;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hit = math.max(48.0, size + 16);
    return SpringIconButton(
      icon: icon,
      tooltip: tooltip,
      onPressed: onTap,
      size: hit,
      iconSize: size,
      color: color,
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.state,
    required this.controller,
    required this.side,
  });

  final PlayerViewState state;
  final PlayerController controller;
  final double side;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final label = state.isPlaying ? '暂停' : '播放';

    return Semantics(
      button: true,
      label: label,
      onTap: controller.togglePlayPause,
      child: SpringPress(
        side: side,
        onTap: controller.togglePlayPause,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: colors.accent.withValues(alpha: 0.20),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Material(
            color: colors.accent,
            shape: const CircleBorder(),
            child: SizedBox(
              width: side,
              height: side,
              child: state.isLoading
                  ? Padding(
                      padding: EdgeInsets.all(side * 0.31),
                      child: CircularProgressIndicator(
                        strokeWidth: 2.6,
                        color: colors.onAccent,
                      ),
                    )
                  : Icon(
                      state.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: side * 0.44,
                      color: colors.onAccent,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VolumeRow extends StatelessWidget {
  const _VolumeRow({required this.volume, required this.onVolume});

  final double volume;
  final ValueChanged<double> onVolume;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final level = volume.clamp(0.0, 1.0);
    final icon = level <= 0.001
        ? Icons.volume_off_rounded
        : level < 0.5
        ? Icons.volume_down_rounded
        : Icons.volume_up_rounded;

    return Row(
      children: [
        Icon(icon, size: 19, color: colors.muted),
        const SizedBox(width: 6),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              activeTrackColor: colors.accent,
              inactiveTrackColor: colors.text.withValues(alpha: 0.14),
              thumbColor: colors.accent,
              overlayColor: colors.accent.withValues(alpha: 0.12),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(value: level, onChanged: onVolume),
          ),
        ),
      ],
    );
  }
}

class _PlayerIconButton extends StatelessWidget {
  const _PlayerIconButton({
    required this.icon,
    required this.size,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final double size;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SpringIconButton(
      icon: icon,
      tooltip: tooltip,
      onPressed: onTap,
      size: 44,
      iconSize: size,
      color: colors.text,
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 14, color: colors.danger),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: colors.danger),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 28),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }
}
