import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../domain/media.dart';
import '../../domain/video.dart';
import '../../ui/error_view.dart';
import '../../ui/overlay_inset.dart';
import '../../ui/sort_menu_button.dart';
import '../../ui/spring_menu.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'video_play_request.dart';
import 'video_poster.dart';
import 'video_rescrape_dialog.dart';

/// v0.3.0 slice B: videos sort by title or recency only (year tiers wait for
/// the 0.3.1 filter chips).
enum VideoSort { recent, title }

extension VideoSortLabel on VideoSort {
  String get label => switch (this) {
    VideoSort.title => '标题 A–Z',
    VideoSort.recent => '最近添加',
  };
}

/// In-memory video sort choice, kept across page navigation for the session.
class VideoSortController extends Notifier<VideoSort> {
  @override
  VideoSort build() => VideoSort.recent;

  void setSort(VideoSort value) => state = value;
}

final videoSortProvider = NotifierProvider<VideoSortController, VideoSort>(
  VideoSortController.new,
);

/// Folder-free video library: indexed movies and TV shows, mirroring the
/// track/album structure of the music library.
class VideoLibraryScreen extends ConsumerStatefulWidget {
  const VideoLibraryScreen({super.key});

  @override
  ConsumerState<VideoLibraryScreen> createState() => _VideoLibraryScreenState();
}

class _VideoLibraryScreenState extends ConsumerState<VideoLibraryScreen> {
  final TextEditingController _searchController = TextEditingController();
  int _tab = 0;
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  DateTime? _latestEpisodeMtime(VideoShow show) {
    DateTime? latest;
    for (final episode in show.episodes) {
      final mtime = episode.mtime;
      if (mtime != null && (latest == null || mtime.isAfter(latest))) {
        latest = mtime;
      }
    }
    return latest;
  }

  List<VideoItem> _sortMovies(List<VideoItem> input, VideoSort sort) {
    final list = [...input];
    if (sort == VideoSort.title) {
      list.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    }
    return list;
  }

  List<VideoShow> _sortShows(List<VideoShow> input, VideoSort sort) {
    final list = [...input];
    switch (sort) {
      case VideoSort.title:
        list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case VideoSort.recent:
        final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
        indexed.sort((a, b) {
          final aTime = _latestEpisodeMtime(a.$2);
          final bTime = _latestEpisodeMtime(b.$2);
          int result;
          if (aTime == null && bTime == null) {
            result = 0;
          } else if (aTime == null) {
            result = 1;
          } else if (bTime == null) {
            result = -1;
          } else {
            result = bTime.compareTo(aTime);
          }
          return result != 0 ? result : a.$1.compareTo(b.$1);
        });
        return [for (final item in indexed) item.$2];
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final videosAsync = ref.watch(videosProvider);
    final movies = ref.watch(videoMoviesProvider);
    final shows = ref.watch(videoShowsProvider);
    final progress =
        ref.watch(videoProgressProvider).value ?? const <VideoProgressEntry>[];
    final progressById = <String, VideoProgressEntry>{
      for (final entry in progress) entry.id: entry,
    };
    final compact = MediaQuery.sizeOf(context).width < 620;
    final overlayInset = AppOverlayInset.of(context);
    final sort = ref.watch(videoSortProvider);
    final query = _query.trim().toLowerCase();

    final visibleMovies = _sortMovies(
      movies
          .where(
            (video) =>
                query.isEmpty ||
                '${video.title} ${video.year ?? ''} ${video.format ?? ''}'
                    .toLowerCase()
                    .contains(query),
          )
          .toList(),
      sort,
    );
    final visibleShows = _sortShows(
      shows
          .where(
            (show) =>
                query.isEmpty || show.title.toLowerCase().contains(query),
          )
          .toList(),
      sort,
    );
    final hasVideos = (videosAsync.value?.isNotEmpty ?? false);
    final keyword = _query.trim();

    return PageContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(
              top: compact ? 18 : 24,
              bottom: compact ? 12 : 16,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '视频',
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                ),
                IconButton(
                  tooltip: '管理媒体源',
                  onPressed: () => context.go('/sources'),
                  icon: const Icon(Icons.cloud_queue_outlined, size: 20),
                ),
              ],
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  enabled: hasVideos,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    hintText: '搜索电影、剧集',
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            onPressed: _clearSearch,
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                  ),
                ),
              ),
              if (hasVideos) ...[
                const SizedBox(width: 8),
                SortMenuButton<VideoSort>(
                  value: sort,
                  options: [
                    for (final option in const [
                      VideoSort.title,
                      VideoSort.recent,
                    ])
                      SortOption(value: option, label: option.label),
                  ],
                  onChanged: ref
                      .read(videoSortProvider.notifier)
                      .setSort,
                ),
              ],
            ],
          ),
          SizedBox(height: compact ? 10 : 12),
          SizedBox(
            height: 38,
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: PillTabs<int>(
                      tabs: const [
                        PillTab<int>(value: 0, label: '电影'),
                        PillTab<int>(value: 1, label: '剧集'),
                      ],
                      value: _tab,
                      onChanged: (value) => setState(() => _tab = value),
                    ),
                  ),
                ),
                if (_tab == 0 && visibleMovies.isNotEmpty)
                  StatusChip(
                    label: '${visibleMovies.length} 部',
                    color: context.appColors.muted,
                  ),
                if (_tab == 1 && visibleShows.isNotEmpty)
                  StatusChip(
                    label: '${visibleShows.length} 部',
                    color: context.appColors.muted,
                  ),
              ],
            ),
          ),
          SizedBox(height: compact ? 10 : 14),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: overlayInset + 12),
              child: _buildBody(
                videosAsync: videosAsync,
                visibleMovies: visibleMovies,
                visibleShows: visibleShows,
                progressById: progressById,
                keyword: keyword,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody({
    required AsyncValue<List<VideoItem>> videosAsync,
    required List<VideoItem> visibleMovies,
    required List<VideoShow> visibleShows,
    required Map<String, VideoProgressEntry> progressById,
    required String keyword,
  }) {
    if (videosAsync.isLoading && videosAsync.value == null) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }
    if (videosAsync.hasError) {
      return AppErrorView(
        error: videosAsync.error,
        onRetry: () => ref.invalidate(videosProvider),
      );
    }
    if ((videosAsync.value ?? const <VideoItem>[]).isEmpty) {
      return EmptyState(
        icon: Icons.video_library_outlined,
        title: '视频库还是空的',
        message: '先从媒体源扫描一次',
        actionLabel: '去媒体源',
        onAction: () => context.go('/sources'),
      );
    }

    final hasKeyword = keyword.isNotEmpty;

    if (_tab == 0) {
      if (visibleMovies.isEmpty) {
        return EmptyState(
          icon: Icons.movie_filter_outlined,
          title: '没有电影',
          message: hasKeyword ? '没有找到匹配的电影' : '这个库里现在只有剧集',
          secondaryLabel: hasKeyword ? '清空搜索' : '看剧集',
          onSecondary: hasKeyword
              ? _clearSearch
              : () => setState(() => _tab = 1),
        );
      }
      final playlist = [for (final movie in visibleMovies) movie.toMediaItem()];
      return SurfaceCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: visibleMovies.length,
          itemBuilder: (context, index) {
            final movie = visibleMovies[index];
            return _MovieTile(
              movie: movie,
              progress: progressById[movie.id],
              onTap: () => _openVideo(
                movie,
                progressById[movie.id],
                playlist: playlist,
                index: index,
              ),
              onRescrape: () => rescrapeMovieFromEntry(context, ref, movie),
              onRebind: () => openMovieRescrapeDialog(context, ref, movie),
            );
          },
        ),
      );
    }

    if (visibleShows.isEmpty) {
      return EmptyState(
        icon: Icons.live_tv_outlined,
        title: '没有剧集',
        message: hasKeyword ? '没有找到匹配的剧集' : '这个库里现在只有电影',
        secondaryLabel: hasKeyword ? '清空搜索' : '看电影',
        onSecondary: hasKeyword
            ? _clearSearch
            : () => setState(() => _tab = 0),
      );
    }
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ListView.separated(
        padding: EdgeInsets.zero,
        itemCount: visibleShows.length,
        separatorBuilder: (_, _) =>
            const Divider(height: 1, indent: 80, endIndent: 12),
        itemBuilder: (context, index) {
          final show = visibleShows[index];
          return _ShowTile(
            show: show,
            onTap: () => context.push('/show', extra: show),
            onRescrape: () => rescrapeShowFromEntry(context, ref, show),
            onRebind: () => openShowRescrapeDialog(context, ref, show),
          );
        },
      ),
    );
  }

  void _openVideo(
    VideoItem video,
    VideoProgressEntry? progress, {
    required List<MediaItem> playlist,
    required int index,
  }) {
    context.push(
      '/video-player',
      extra: VideoPlayRequest(
        accountId: video.accountId,
        item: video.toMediaItem(),
        startAt: progress != null && !progress.completed
            ? progress.position
            : null,
        playlist: playlist,
        playlistIndex: index,
      ),
    );
  }
}

class _MovieTile extends StatelessWidget {
  const _MovieTile({
    required this.movie,
    required this.progress,
    required this.onTap,
    this.onRescrape,
    this.onRebind,
  });

  final VideoItem movie;
  final VideoProgressEntry? progress;
  final VoidCallback onTap;
  final VoidCallback? onRescrape;
  final VoidCallback? onRebind;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final fraction = progress?.fraction ?? 0;
    final metaParts = [
      if (movie.year != null) '${movie.year}',
      if (movie.format != null) movie.format!,
      if (movie.size != null) formatBytes(movie.size),
      if (movie.needsRescrape) '未匹配',
    ];
    final meta = metaParts.join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: colors.surfaceAlt.withValues(alpha: 0.65),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                VideoPoster(
                  path: movie.posterPath,
                  icon: Icons.movie_outlined,
                  width: 72,
                  height: 48,
                  radius: 8,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        movie.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        meta.isEmpty ? '电影' : meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: colors.muted),
                      ),
                      if (fraction > 0) ...[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: fraction,
                            minHeight: 2,
                            backgroundColor: colors.surfaceAlt,
                            color: colors.accent,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (onRescrape != null || onRebind != null)
                  SpringMenuButton(
                    tooltip: '影片操作',
                    surface: false,
                    buttonSize: 32,
                    items: [
                      if (onRescrape case final rescrape?)
                        SpringMenuItem(
                          icon: Icons.refresh_rounded,
                          label: '重新刮削',
                          onTap: rescrape,
                        ),
                      if (onRebind case final rebind?)
                        SpringMenuItem(
                          icon: Icons.swap_horiz_rounded,
                          label: '改绑为其他影片…',
                          onTap: rebind,
                        ),
                    ],
                  ),
                Icon(
                  Icons.play_circle_outline_rounded,
                  size: 20,
                  color: colors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShowTile extends StatelessWidget {
  const _ShowTile({
    required this.show,
    required this.onTap,
    this.onRescrape,
    this.onRebind,
  });

  final VideoShow show;
  final VoidCallback onTap;
  final VoidCallback? onRescrape;
  final VoidCallback? onRebind;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final meta = [
      if (show.year != null) '${show.year}',
      '${show.seasonCount} 季',
      '${show.episodes.length} 集',
      if (show.needsRescrape) '未匹配',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: colors.surfaceAlt.withValues(alpha: 0.65),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                VideoPoster(
                  path: show.posterPath,
                  icon: Icons.live_tv_outlined,
                  width: 48,
                  height: 64,
                  radius: 8,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        show.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: colors.muted),
                      ),
                    ],
                  ),
                ),
                if (onRescrape != null || onRebind != null)
                  SpringMenuButton(
                    tooltip: '剧集操作',
                    surface: false,
                    buttonSize: 32,
                    items: [
                      if (onRescrape case final rescrape?)
                        SpringMenuItem(
                          icon: Icons.refresh_rounded,
                          label: '重新刮削',
                          onTap: rescrape,
                        ),
                      if (onRebind case final rebind?)
                        SpringMenuItem(
                          icon: Icons.swap_horiz_rounded,
                          label: '改绑为其他剧集…',
                          onTap: rebind,
                        ),
                    ],
                  ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
