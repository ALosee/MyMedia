import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../domain/source_config.dart';
import '../../domain/track.dart';
import '../../domain/video.dart';
import '../../ui/error_view.dart';
import '../../ui/overlay_inset.dart';
import '../../ui/spring_press.dart';
import '../../ui/toast.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../player/player_controller.dart';
import '../player/playlist_button.dart';
import '../playlist/add_to_playlist_panel.dart';
import '../sources/source_type_ui.dart';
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
    final tracksAsync = ref.watch(tracksProvider);
    final tracks = tracksAsync.value ?? const <Track>[];
    final albums = ref.watch(albumsProvider);
    final artists = ref.watch(artistsProvider);
    final sourcesAsync = ref.watch(sourcesProvider);
    final sources = sourcesAsync.value ?? const <SourceConfig>[];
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
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
    final trackById = {for (final track in tracks) track.id: track};
    final controller = ref.read(playerControllerProvider.notifier);
    final current = player.currentTrack;
    // Missing favourites live in the 收藏 tab only; they never show on 首页.
    final playableTracks = tracks.where((track) => !track.missing).toList();
    final startTrack =
        current ?? (playableTracks.isEmpty ? null : playableTracks.first);
    final previewTracks = playableTracks.take(5).toList();
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final overlayInset = AppOverlayInset.of(context);

    final tracksSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: '曲目速览',
          actionLabel: '进入曲库',
          onAction: () => context.go('/library'),
        ),
        if (tracksAsync.hasError)
          AppErrorView(
            error: tracksAsync.error,
            compact: true,
            onRetry: () => ref.invalidate(tracksProvider),
          )
        else if (previewTracks.isEmpty)
          EmptyState(
            icon: Icons.library_music_outlined,
            title: '曲库还是空的',
            message: '添加一个媒体源，扫描后歌曲就会出现在这里',
            actionLabel: '添加媒体源',
            onAction: () => context.go('/sources?add=1'),
            compact: true,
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
                    onAddToPlaylist: () async {
                      final added = await showAddToPlaylistPanel(
                        context,
                        previewTracks[index],
                      );
                      if (added != null && mounted) {
                        _queueMessage('已添加到「$added」');
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );

    final sourcesSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: '媒体源',
          actionLabel: '管理',
          onAction: () => context.go('/sources'),
        ),
        if (sourcesAsync.hasError)
          AppErrorView(
            error: sourcesAsync.error,
            compact: true,
            onRetry: () => ref.invalidate(sourcesProvider),
          )
        else if (sources.isEmpty)
          EmptyState(
            icon: Icons.cloud_queue_rounded,
            title: '还没有媒体源',
            message: '支持 WebDAV、SMB 和本地目录',
            actionLabel: '添加媒体源',
            onAction: () => context.go('/sources?add=1'),
            compact: true,
          )
        else
          SurfaceCard(
            padding: const EdgeInsets.all(6),
            child: Column(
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
                    crossAxisAlignment: CrossAxisAlignment.center,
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
                        if (playlists.isNotEmpty) ...[
                          SliverToBoxAdapter(
                            child: SectionHeader(
                              title: '我的歌单',
                              actionLabel: '全部',
                              onAction: () =>
                                  context.go('/library?tab=playlists'),
                            ),
                          ),
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height: 190,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: playlists.take(6).length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 14),
                                itemBuilder: (context, index) {
                                  final playlist = playlists[index];
                                  // Four-cell cover: playable tracks only —
                                  // a missing track never lends its art.
                                  final coverTracks = <Track>[
                                    for (final id in playlist.trackIds)
                                      if (trackById[id] != null &&
                                          !trackById[id]!.missing)
                                        trackById[id]!,
                                  ].take(4).toList();
                                  return _PlaylistShelfCard(
                                    playlist: playlist,
                                    coverTracks: coverTracks,
                                    onTap: () => context.push(
                                      '/playlist/${playlist.id}',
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
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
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
                                    '本地目录、WebDAV 与 SMB 共享统一索引，音乐和视频共用同一套媒体源。',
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
    context.showToast(message, duration: const Duration(seconds: 2));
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
      return const EmptyState(
        icon: Icons.music_note_rounded,
        title: '还没有正在播放的歌曲',
        compact: true,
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
        final stats = [
          _StatData('曲目', '$trackCount', Icons.music_note_rounded),
          _StatData('专辑', '$albumCount', Icons.album_rounded),
          _StatData('艺术家', '$artistCount', Icons.people_alt_rounded),
          _StatData('媒体源', '$sourceCount', Icons.cloud_queue_rounded),
        ];

        Widget buildStat(_StatData stat) {
          return Expanded(
            child: SurfaceCard(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: context.appColors.accent.withValues(alpha: 0.10),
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
          );
        }

        final rows = <Widget>[];
        for (var start = 0; start < stats.length; start += columns) {
          if (start > 0) rows.add(const SizedBox(height: gap));
          final rowStats = stats.skip(start).take(columns).toList();
          rows.add(
            Row(
              children: [
                for (var index = 0; index < rowStats.length; index++) ...[
                  if (index > 0) const SizedBox(width: gap),
                  buildStat(rowStats[index]),
                ],
              ],
            ),
          );
        }
        return Column(mainAxisSize: MainAxisSize.min, children: rows);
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
    final accent = source.kind.accentColor(colors);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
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
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(source.kind.icon, size: 16, color: accent),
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
                      isDemo
                          ? '内置演示 · 无需账号'
                          : '${source.kind.shortName} · ${source.rootPath}',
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

class _PlaylistShelfCard extends StatelessWidget {
  const _PlaylistShelfCard({
    required this.playlist,
    required this.coverTracks,
    required this.onTap,
  });

  final Playlist playlist;
  final List<Track> coverTracks;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      width: 132,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(14),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              PlaylistCover(
                name: playlist.name,
                tracks: coverTracks,
                size: 132,
                radius: 14,
              ),
              const SizedBox(height: 9),
              Text(
                playlist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                '${playlist.trackCount} 首',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: colors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
