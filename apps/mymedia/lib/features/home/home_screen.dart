import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../domain/source_config.dart';
import '../../domain/track.dart';
import '../../domain/video.dart';
import '../../ui/overlay_inset.dart';
import '../../ui/spring_press.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../player/player_controller.dart';
import '../player/playlist_button.dart';
import '../video/video_play_request.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
    final albums = ref.watch(albumsProvider);
    final artists = ref.watch(artistsProvider);
    final sources = ref.watch(sourcesProvider).value ?? const <SourceConfig>[];
    final sourceIds = sources.map((source) => source.id).toSet();
    final continueWatching =
        (ref.watch(continueWatchingProvider).value ??
                const <VideoProgressEntry>[])
            .where((entry) => sourceIds.contains(entry.accountId))
            .toList();
    final continueWatchingQueue = [
      for (final entry in continueWatching) entry.toMediaItem(),
    ];
    final player = ref.watch(playerControllerProvider);
    final favorites = ref.watch(favoriteIdsProvider).value ?? const {};
    final controller = ref.read(playerControllerProvider.notifier);
    final current = player.currentTrack;
    final startTrack = current ?? (tracks.isEmpty ? null : tracks.first);
    final previewTracks = tracks.take(5).toList();
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final overlayInset = AppOverlayInset.of(context);

    final tracksSection = Column(
      children: [
        SectionHeader(
          title: '曲目速览',
          actionLabel: '进入曲库',
          onAction: () => context.go('/library'),
        ),
        if (previewTracks.isEmpty)
          const SurfaceCard(
            padding: EdgeInsets.all(16),
            child: Text('曲库还是空的，去媒体源页连接 OpenList 后扫描曲库。'),
          )
        else
          SurfaceCard(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: Column(
              children: [
                for (var index = 0; index < previewTracks.length; index++) ...[
                  if (index > 0)
                    const Divider(height: 1, indent: 56, endIndent: 10),
                  TrackTile(
                    track: previewTracks[index],
                    isCurrent: current?.id == previewTracks[index].id,
                    isPlaying: player.isPlaying,
                    isFavorite: favorites.contains(previewTracks[index].id),
                    onTap: () => controller.playTrack(
                      previewTracks[index],
                      queue: tracks,
                    ),
                    onFavorite: () {
                      ref
                          .read(libraryServiceProvider)
                          .toggleFavorite(previewTracks[index].id);
                    },
                    onPlayNext: () {
                      controller.playNext(previewTracks[index]);
                      _queueMessage('已设为下一首播放');
                    },
                    onAddToQueue: () {
                      controller.addToQueue(previewTracks[index]);
                      _queueMessage('已加入队列');
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );

    final sourcesSection = Column(
      children: [
        SectionHeader(
          title: '媒体源',
          actionLabel: '管理',
          onAction: () => context.go('/sources'),
        ),
        SurfaceCard(
          padding: const EdgeInsets.all(6),
          child: sources.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    '还没有媒体源',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.appColors.muted,
                    ),
                  ),
                )
              : Column(
                  children: [
                    for (final source in sources)
                      _SourceRow(
                        source: source,
                        onTap: () => context.go('/sources'),
                      ),
                  ],
                ),
        ),
      ],
    );

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
        return false;
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            children: [
              PageContainer(
                child: Padding(
                  padding: const EdgeInsets.only(top: 24, bottom: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          '首页',
                          style: Theme.of(context).textTheme.displaySmall,
                        ),
                      ),
                      const PlaylistButton(),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: PageContainer(
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(scrollbars: false),
                    child: CustomScrollView(
                      controller: _scrollController,
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.only(top: 12, bottom: 14),
                          sliver: SliverToBoxAdapter(
                            child: _NowCard(
                              track: startTrack,
                              isPlaying: player.isPlaying,
                              progress: player.progress,
                              position: player.position,
                              duration: player.duration ?? startTrack?.duration,
                              hasCurrent: current != null,
                              onPlay: () {
                                if (current == null && startTrack != null) {
                                  controller.playQueue(tracks, 0);
                                } else {
                                  controller.togglePlayPause();
                                }
                              },
                              onOpen: () {
                                if (current == null && startTrack != null) {
                                  controller.playQueue(tracks, 0);
                                }
                                context.push('/now-playing');
                              },
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.only(bottom: 28),
                          sliver: SliverToBoxAdapter(
                            child: _StatsGrid(
                              trackCount: tracks.length,
                              albumCount: albums.length,
                              sourceCount: sources.length,
                              artistCount: artists.length,
                            ),
                          ),
                        ),
                        if (continueWatching.isNotEmpty) ...[
                          SliverToBoxAdapter(
                            child: SectionHeader(
                              title: '继续观看',
                              actionLabel: '全部视频',
                              onAction: () => context.go('/videos'),
                            ),
                          ),
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: 104,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: continueWatching.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 12),
                                itemBuilder: (context, index) {
                                  final progress = continueWatching[index];
                                  return _ContinueVideoCard(
                                    progress: progress,
                                    onTap: () => context.push(
                                      '/video-player',
                                      extra: VideoPlayRequest(
                                        accountId: progress.accountId,
                                        item: progress.toMediaItem(),
                                        startAt: progress.position,
                                        playlist: continueWatchingQueue,
                                        playlistIndex: index,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 28)),
                        ],
                        if (albums.isNotEmpty) ...[
                          SliverToBoxAdapter(
                            child: SectionHeader(
                              title: '最近添加',
                              actionLabel: '查看全部',
                              onAction: () => context.go('/library'),
                            ),
                          ),
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: 206,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: albums.take(8).length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 14),
                                itemBuilder: (context, index) {
                                  final album = albums[index];
                                  return SizedBox(
                                    width: 156,
                                    child: AlbumCard(
                                      album: album,
                                      onTap: () =>
                                          context.push('/album', extra: album),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 28)),
                        ],
                        SliverToBoxAdapter(
                          child: wide
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(flex: 3, child: tracksSection),
                                    const SizedBox(width: 16),
                                    Expanded(flex: 2, child: sourcesSection),
                                  ],
                                )
                              : Column(
                                  children: [
                                    tracksSection,
                                    const SizedBox(height: 26),
                                    sourcesSection,
                                  ],
                                ),
                        ),
                        SliverPadding(
                          padding: EdgeInsets.only(
                            top: 28,
                            bottom: 36 + overlayInset,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  size: 14,
                                  color: context.appColors.muted,
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    'M0 骨架：只接 OpenList，先把音乐播放、曲库和四端 UI 跑通。视频与更多网盘后置。',
                                    style: TextStyle(
                                      fontSize: 11,
                                      height: 1.6,
                                      color: context.appColors.muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            right: 4,
            top: 76,
            bottom: 8 + overlayInset,
            child: EdgeScrollbar(controller: _scrollController),
          ),
        ],
      ),
    );
  }

  void _queueMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(milliseconds: 1200),
        ),
      );
  }
}

class _NowCard extends StatelessWidget {
  const _NowCard({
    required this.track,
    required this.isPlaying,
    required this.progress,
    required this.position,
    required this.duration,
    required this.hasCurrent,
    required this.onPlay,
    required this.onOpen,
  });

  final Track? track;
  final bool isPlaying;
  final double progress;
  final Duration position;
  final Duration? duration;
  final bool hasCurrent;
  final VoidCallback onPlay;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final track = this.track;

    if (track == null) {
      return SurfaceCard(
        child: Row(
          children: [
            Icon(Icons.music_note_rounded, color: colors.accent, size: 26),
            const SizedBox(width: 14),
            const Expanded(child: Text('添加一个媒体源，扫描曲库后就能在这里继续播放。')),
          ],
        ),
      );
    }

    return SurfaceCard(
      padding: EdgeInsets.zero,
      onTap: onOpen,
      child: Stack(
        children: [
          Positioned(
            right: -52,
            top: -64,
            child: Container(
              width: 190,
              height: 190,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    colors.accent.withValues(alpha: 0.18),
                    colors.accent.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CoverArt(track: track, size: 88, radius: 14, showShadow: true),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasCurrent ? '继续播放' : '从这里开始',
                        style: TextStyle(
                          fontSize: 10.5,
                          letterSpacing: 1.1,
                          fontWeight: FontWeight.w600,
                          color: colors.accent,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        track.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontSize: 20),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${track.displayArtist} · ${track.displayAlbum}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: colors.muted),
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3,
                          backgroundColor: colors.surfaceAlt,
                          color: colors.accent,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            formatDuration(position),
                            style: TextStyle(
                              fontSize: 10.5,
                              color: colors.muted,
                            ),
                          ),
                          Text(
                            formatDuration(duration),
                            style: TextStyle(
                              fontSize: 10.5,
                              color: colors.muted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SpringPress(
                  side: 52,
                  onTap: onPlay,
                  child: Material(
                    color: colors.accent,
                    shape: const CircleBorder(),
                    child: SizedBox(
                      width: 52,
                      height: 52,
                      child: Icon(
                        isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: colors.onAccent,
                        size: 28,
                      ),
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
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({
    required this.trackCount,
    required this.albumCount,
    required this.sourceCount,
    required this.artistCount,
  });

  final int trackCount;
  final int albumCount;
  final int sourceCount;
  final int artistCount;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final columns = constraints.maxWidth >= 720 ? 4 : 2;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        final stats = [
          _StatData('曲目', '$trackCount', Icons.music_note_rounded),
          _StatData('专辑', '$albumCount', Icons.album_rounded),
          _StatData('艺术家', '$artistCount', Icons.people_alt_rounded),
          _StatData('媒体源', '$sourceCount', Icons.cloud_queue_rounded),
        ];

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final stat in stats)
              SizedBox(
                width: width,
                child: SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: context.appColors.accent.withValues(
                            alpha: 0.10,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          stat.icon,
                          size: 17,
                          color: context.appColors.accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              stat.label,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: context.appColors.muted,
                              ),
                            ),
                            Text(
                              stat.value,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                height: 1.15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StatData {
  const _StatData(this.label, this.value, this.icon);

  final String label;
  final String value;
  final IconData icon;
}

class _ContinueVideoCard extends StatelessWidget {
  const _ContinueVideoCard({required this.progress, required this.onTap});

  final VideoProgressEntry progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final duration = progress.duration;
    return SizedBox(
      width: 270,
      child: SurfaceCard(
        padding: EdgeInsets.zero,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      colors.accent.withValues(alpha: 0.30),
                      colors.surfaceAlt,
                    ],
                  ),
                ),
                child: Icon(
                  Icons.movie_outlined,
                  size: 24,
                  color: colors.accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      progress.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 7),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: progress.fraction,
                        minHeight: 3,
                        backgroundColor: colors.surfaceAlt,
                        color: colors.accent,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      duration == null
                          ? '看到 ${formatDuration(progress.position)}'
                          : '${formatDuration(progress.position)} / '
                                '${formatDuration(duration)}',
                      style: TextStyle(fontSize: 10, color: colors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.play_circle_outline_rounded,
                size: 20,
                color: colors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.source, required this.onTap});

  final SourceConfig source;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isDemo = source.isDemo;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: colors.surfaceAlt.withValues(alpha: 0.65),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: colors.accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  isDemo
                      ? Icons.auto_awesome_rounded
                      : Icons.cloud_queue_rounded,
                  size: 16,
                  color: colors.accent,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      isDemo ? '内置演示 · 无需账号' : 'OpenList · ${source.rootPath}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: colors.muted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 16, color: colors.muted),
            ],
          ),
        ),
      ),
    );
  }
}
