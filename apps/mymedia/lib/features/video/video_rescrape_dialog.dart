import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/app_error.dart';
import '../../data/tmdb_api.dart';
import '../../data/video_metadata_service.dart';
import '../../domain/video.dart';
import '../../ui/error_view.dart';
import '../../ui/glass.dart';
import '../../ui/theme.dart';
import '../../ui/toast.dart';

/// Manual re-bind for one movie: opens the picker prefilled with its title.
Future<void> openMovieRescrapeDialog(
  BuildContext context,
  WidgetRef ref,
  VideoItem movie,
) async {
  final service = ref.read(videoMetadataServiceProvider);
  final updated = await showDialog<bool>(
    context: context,
    builder: (_) => VideoRescrapeDialog(
      kind: VideoKind.movie,
      initialQuery: movie.title,
      currentTmdbId: movie.tmdbId,
      onBind: (match) => service.bindVideo(movie.id, match),
    ),
  );
  if (updated == true && context.mounted) {
    context.showToast('影片信息已更新');
  }
}

/// Manual re-bind for a show: the picked match is written to every episode.
Future<void> openShowRescrapeDialog(
  BuildContext context,
  WidgetRef ref,
  VideoShow show,
) async {
  final first = show.firstEpisode;
  if (first == null) return;
  final service = ref.read(videoMetadataServiceProvider);
  final episodeIds = [for (final episode in show.episodes) episode.id];
  final updated = await showDialog<bool>(
    context: context,
    builder: (_) => VideoRescrapeDialog(
      kind: VideoKind.episode,
      initialQuery: _showQuery(first),
      currentTmdbId: first.tmdbId,
      onBind: (match) => service.bindShow(episodeIds, match),
    ),
  );
  if (updated == true && context.mounted) {
    context.showToast('剧集信息已更新');
  }
}

String _showQuery(VideoItem episode) {
  final show = episode.showTitle?.trim();
  if (show != null && show.isNotEmpty) return show;
  return episode.title;
}

/// 「重新刮削」 for a movie: retries TMDB with the current title. When TMDB
/// has no match the toast offers the manual picker ("重新刮削").
Future<void> rescrapeMovieFromEntry(
  BuildContext context,
  WidgetRef ref,
  VideoItem movie,
) async {
  final outcome = await ref
      .read(videoMetadataServiceProvider)
      .rescrapeVideo(movie.id);
  if (!context.mounted) return;
  _reportOutcome(
    context,
    outcome,
    retry: () => rescrapeMovieFromEntry(context, ref, movie),
    openPicker: () => openMovieRescrapeDialog(context, ref, movie),
  );
}

/// 「重新刮削」 for a show; any episode row identifies the show.
Future<void> rescrapeShowFromEntry(
  BuildContext context,
  WidgetRef ref,
  VideoShow show,
) async {
  final first = show.firstEpisode;
  if (first == null) return;
  final outcome = await ref
      .read(videoMetadataServiceProvider)
      .rescrapeVideo(first.id);
  if (!context.mounted) return;
  _reportOutcome(
    context,
    outcome,
    retry: () => rescrapeShowFromEntry(context, ref, show),
    openPicker: () => openShowRescrapeDialog(context, ref, show),
  );
}

void _reportOutcome(
  BuildContext context,
  VideoScrapeOutcome outcome, {
  required VoidCallback retry,
  required VoidCallback openPicker,
}) {
  switch (outcome.kind) {
    case VideoScrapeOutcomeKind.scraped:
      final title = outcome.match?.title;
      context.showToast(title == null ? '信息已更新' : '已更新为《$title》');
    case VideoScrapeOutcomeKind.noResult:
      context.showAppErrorToast(
        AppErrorKind.tmdbNoResult,
        onAction: openPicker,
      );
    case VideoScrapeOutcomeKind.notConfigured:
      context.showAppErrorToast(AppErrorKind.tmdbNoKey);
    case VideoScrapeOutcomeKind.failed:
      context.showErrorToast(outcome.error, onRetry: retry);
  }
}

/// Search box + TMDB candidates, used for both 「改绑」 and the manual retry
/// after 「没找到这部片的信息」. Pops `true` once a candidate was bound.
class VideoRescrapeDialog extends ConsumerStatefulWidget {
  const VideoRescrapeDialog({
    super.key,
    required this.kind,
    required this.initialQuery,
    required this.onBind,
    this.currentTmdbId,
  });

  final VideoKind kind;
  final String initialQuery;
  final int? currentTmdbId;
  final Future<void> Function(TmdbMatch match) onBind;

  @override
  ConsumerState<VideoRescrapeDialog> createState() =>
      _VideoRescrapeDialogState();
}

class _VideoRescrapeDialogState extends ConsumerState<VideoRescrapeDialog> {
  late final TextEditingController _queryController;
  List<TmdbMatch> _results = const [];
  AppErrorInfo? _failure;
  bool _searching = false;
  bool _searched = false;
  bool _binding = false;
  int _searchGeneration = 0;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.initialQuery);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _search(widget.initialQuery);
    });
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _search(String input) async {
    final query = input.trim();
    if (query.isEmpty || _binding) return;
    final generation = ++_searchGeneration;
    setState(() {
      _searching = true;
      _failure = null;
    });
    try {
      final results = await ref
          .read(videoMetadataServiceProvider)
          .searchCandidates(query, kind: widget.kind);
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _searching = false;
        _searched = true;
        _results = results;
      });
    } catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      final info = describeAppError(error);
      if (info.detail != null) {
        debugPrint('[MyMedia][error:${info.kind.name}] ${info.detail}');
      }
      setState(() {
        _searching = false;
        _searched = true;
        _results = const [];
        _failure = info;
      });
    }
  }

  Future<void> _bind(TmdbMatch match) async {
    if (_binding) return;
    setState(() {
      _binding = true;
      _failure = null;
    });
    try {
      await widget.onBind(match);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final info = describeAppError(error);
      if (info.detail != null) {
        debugPrint('[MyMedia][error:${info.kind.name}] ${info.detail}');
      }
      setState(() {
        _binding = false;
        _failure = info;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final listHeight = math.min(340.0, MediaQuery.sizeOf(context).height * 0.44);
    final query = _queryController.text.trim();
    return GlassDialog(
      title: '重新刮削',
      actions: [
        TextButton(
          onPressed: _binding ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
      ],
      child: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _queryController,
              enabled: !_binding,
              textInputAction: TextInputAction.search,
              onSubmitted: _search,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded, size: 19),
                hintText: widget.kind == VideoKind.episode ? '输入剧名搜索' : '输入片名搜索',
                suffixIcon: IconButton(
                  tooltip: '搜索',
                  onPressed: _searching || _binding
                      ? null
                      : () => _search(_queryController.text),
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: listHeight,
              child: _buildBody(context, colors, query),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, AppColors colors, String query) {
    if (_binding) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }
    if (_searching) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }

    final failure = _failure;
    if (failure != null) {
      return _FailurePane(
        info: failure,
        onRetry: () => _search(query),
        onOpenSettings: () {
          Navigator.of(context).pop(false);
          context.go('/settings');
        },
      );
    }

    if (_results.isEmpty) {
      if (!_searched) {
        return const SizedBox.shrink();
      }
      final copy = appErrorCopy(AppErrorKind.tmdbNoResult);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              appErrorIcon(AppErrorKind.tmdbNoResult),
              color: colors.muted,
              size: 30,
            ),
            const SizedBox(height: 10),
            Text(
              copy.title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              copy.message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.45, color: colors.muted),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: _results.length,
      itemBuilder: (context, index) {
        final match = _results[index];
        return _MatchTile(
          match: match,
          isCurrent: match.id == widget.currentTmdbId,
          onTap: () => _bind(match),
        );
      },
    );
  }
}

class _FailurePane extends StatelessWidget {
  const _FailurePane({
    required this.info,
    required this.onRetry,
    required this.onOpenSettings,
  });

  final AppErrorInfo info;
  final VoidCallback onRetry;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final openSettings = info.action == AppErrorAction.openSettings;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(appErrorIcon(info.kind), color: colors.muted, size: 30),
          const SizedBox(height: 10),
          Text(
            info.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            info.message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, height: 1.45, color: colors.muted),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: openSettings ? onOpenSettings : onRetry,
            child: Text(info.actionLabel),
          ),
        ],
      ),
    );
  }
}

class _MatchTile extends StatelessWidget {
  const _MatchTile({
    required this.match,
    required this.isCurrent,
    required this.onTap,
  });

  final TmdbMatch match;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final subtitle = [
      if (match.year != null) '${match.year}',
      if (match.originalTitle != null &&
          match.originalTitle!.trim().isNotEmpty &&
          match.originalTitle != match.title)
        match.originalTitle!.trim(),
    ].join(' · ');
    final overview = match.overview?.trim() ?? '';
    final posterUrl = match.posterUrl;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 42,
                    height: 60,
                    child: posterUrl == null
                        ? _posterFallback(colors)
                        : Image.network(
                            posterUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => _posterFallback(colors),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        match.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.text,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: colors.muted),
                        ),
                      ],
                      if (overview.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          overview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.35,
                            color: colors.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (isCurrent)
                  Text(
                    '当前',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: colors.accent,
                    ),
                  )
                else
                  Icon(Icons.chevron_right_rounded, size: 18, color: colors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _posterFallback(AppColors colors) {
    return ColoredBox(
      color: colors.surfaceAlt,
      child: Icon(Icons.movie_outlined, size: 18, color: colors.muted),
    );
  }
}
