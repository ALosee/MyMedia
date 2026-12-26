import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../domain/media.dart';
import '../../domain/video.dart';
import '../../ui/spring_menu.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'video_play_request.dart';
import 'video_poster.dart';
import 'video_rescrape_dialog.dart';

/// Show detail: seasons and episodes derived from indexed files. There are
/// no folders here; the route only receives the grouped show model.
class VideoShowScreen extends ConsumerStatefulWidget {
  const VideoShowScreen({super.key, required this.show});

  final VideoShow show;

  @override
  ConsumerState<VideoShowScreen> createState() => _VideoShowScreenState();
}

class _VideoShowScreenState extends ConsumerState<VideoShowScreen> {
  final ScrollController _episodeScrollController = ScrollController();
  int? _selectedSeasonIndex;

  @override
  void didUpdateWidget(covariant VideoShowScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.show.id != widget.show.id) {
      _selectedSeasonIndex = null;
      if (_episodeScrollController.hasClients) {
        _episodeScrollController.jumpTo(0);
      }
    }
  }

  @override
  void dispose() {
    _episodeScrollController.dispose();
    super.dispose();
  }

  int _defaultSeasonIndex(
    List<int?> seasons,
    Map<int?, List<VideoItem>> bySeason,
    Map<String, VideoProgressEntry> progressById,
  ) {
    var bestIndex = 0;
    DateTime? bestTime;
    for (var index = 0; index < seasons.length; index++) {
      for (final episode in bySeason[seasons[index]]!) {
        final updatedAt = progressById[episode.id]?.updatedAt;
        if (updatedAt != null &&
            (bestTime == null || updatedAt.isAfter(bestTime))) {
          bestTime = updatedAt;
          bestIndex = index;
        }
      }
    }
    return bestIndex;
  }

  @override
  Widget build(BuildContext context) {
    final progress =
        ref.watch(videoProgressProvider).value ?? const <VideoProgressEntry>[];
    final progressById = <String, VideoProgressEntry>{
      for (final entry in progress) entry.id: entry,
    };
    final show = ref
            .watch(videoShowsProvider)
            .where((item) => item.id == widget.show.id)
            .firstOrNull ??
        widget.show;

    final bySeason = <int?, List<VideoItem>>{};
    for (final episode in show.episodes) {
      bySeason.putIfAbsent(episode.season, () => <VideoItem>[]).add(episode);
    }
    final seasons = bySeason.keys.toList()
      ..sort((a, b) => (a ?? 0).compareTo(b ?? 0));
    final orderedEpisodes = [
      for (final season in seasons) ...bySeason[season]!,
    ];
    final playlist = [
      for (final episode in orderedEpisodes) episode.toMediaItem(),
    ];
    final playlistIndexById = {
      for (var index = 0; index < orderedEpisodes.length; index++)
        orderedEpisodes[index].id: index,
    };

    final storedIndex = _selectedSeasonIndex;
    final selectedSeasonIndex =
        storedIndex != null && storedIndex >= 0 && storedIndex < seasons.length
        ? storedIndex
        : _defaultSeasonIndex(seasons, bySeason, progressById);
    final seasonEpisodes = seasons.isEmpty
        ? const <VideoItem>[]
        : bySeason[seasons[selectedSeasonIndex]]!;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            PageTopBar(
              title: show.title,
              onBack: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/videos');
                }
              },
            ),
            Expanded(
              child: PageContainer(
                maxWidth: 980,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _ShowHeader(
                        show: show,
                        onRescrape: () =>
                            rescrapeShowFromEntry(context, ref, show),
                        onRebind: () =>
                            openShowRescrapeDialog(context, ref, show),
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (show.episodes.isEmpty)
                      const Expanded(
                        child: EmptyState(
                          icon: Icons.live_tv_outlined,
                          title: '还没有剧集',
                        ),
                      )
                    else ...[
                      _SeasonSegment(
                        seasons: seasons,
                        value: seasons[selectedSeasonIndex],
                        onChanged: (season) {
                          final index = seasons.indexOf(season);
                          if (index == selectedSeasonIndex) return;
                          setState(() => _selectedSeasonIndex = index);
                          if (_episodeScrollController.hasClients) {
                            _episodeScrollController.jumpTo(0);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: ListView(
                          controller: _episodeScrollController,
                          padding: const EdgeInsets.only(bottom: 32),
                          children: [
                            SurfaceCard(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Column(
                                children: [
                                  for (final episode in seasonEpisodes)
                                    _EpisodeTile(
                                      episode: episode,
                                      progress: progressById[episode.id],
                                      playlist: playlist,
                                      playlistIndex:
                                          playlistIndexById[episode.id] ?? 0,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SeasonSegment extends StatefulWidget {
  const _SeasonSegment({
    required this.seasons,
    required this.value,
    required this.onChanged,
  });

  final List<int?> seasons;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  State<_SeasonSegment> createState() => _SeasonSegmentState();
}

class _SeasonSegmentState extends State<_SeasonSegment> {
  static const double _tabWidth = 78;
  final ScrollController _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _reveal(animate: false),
    );
  }

  @override
  void didUpdateWidget(covariant _SeasonSegment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _reveal(animate: true),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _reveal({required bool animate}) {
    if (!mounted || !_controller.hasClients) return;
    final index = widget.seasons.indexOf(widget.value);
    if (index < 0) return;
    final position = _controller.position;
    final target =
        (index * _tabWidth - (position.viewportDimension - _tabWidth) / 2)
            .clamp(0.0, position.maxScrollExtent);
    if (!animate) {
      _controller.jumpTo(target);
      return;
    }
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      for (final season in widget.seasons)
        PillTab<int?>(
          value: season,
          label: season == null ? '剧集' : '第 $season 季',
        ),
    ];
    return SizedBox(
      height: 38,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          child: PillTabs<int?>(
            tabs: tabs,
            value: widget.value,
            onChanged: widget.onChanged,
            tabWidth: _tabWidth,
          ),
        ),
      ),
    );
  }
}

class _ShowHeader extends StatelessWidget {
  const _ShowHeader({
    required this.show,
    required this.onRescrape,
    required this.onRebind,
  });

  final VideoShow show;
  final VoidCallback onRescrape;
  final VoidCallback onRebind;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final meta = [
      if (show.year != null) '${show.year}',
      '${show.seasonCount} 季',
      '${show.episodes.length} 集',
      if (show.needsRescrape) '未匹配',
    ].join(' · ');

    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          VideoPoster(
            path: show.posterPath,
            icon: Icons.live_tv_outlined,
            width: 76,
            height: 104,
            radius: 12,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  show.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  meta,
                  style: TextStyle(fontSize: 11.5, color: colors.muted),
                ),
              ],
            ),
          ),
          SpringMenuButton(
            tooltip: '剧集操作',
            surface: false,
            buttonSize: 34,
            items: [
              SpringMenuItem(
                icon: Icons.refresh_rounded,
                label: '重新刮削',
                onTap: onRescrape,
              ),
              SpringMenuItem(
                icon: Icons.swap_horiz_rounded,
                label: '改绑为其他剧集…',
                onTap: onRebind,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile({
    required this.episode,
    required this.progress,
    required this.playlist,
    required this.playlistIndex,
  });

  final VideoItem episode;
  final VideoProgressEntry? progress;
  final List<MediaItem> playlist;
  final int playlistIndex;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final fraction = progress?.fraction ?? 0;
    final label = episode.episodeLabel.isEmpty ? 'EP' : episode.episodeLabel;
    final meta = [
      if (episode.format != null) episode.format!,
      if (episode.size != null) formatBytes(episode.size),
      if (progress != null && fraction > 0) '已看 ${(fraction * 100).round()}%',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: () => context.push(
            '/video-player',
            extra: VideoPlayRequest(
              accountId: episode.accountId,
              item: episode.toMediaItem(),
              startAt: progress != null && !progress!.completed
                  ? progress!.position
                  : null,
              playlist: playlist,
              playlistIndex: playlistIndex,
            ),
          ),
          borderRadius: BorderRadius.circular(10),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: colors.surfaceAlt.withValues(alpha: 0.65),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 52,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: colors.accent.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: colors.accent,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        episode.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        meta.isEmpty ? '剧集' : meta,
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
