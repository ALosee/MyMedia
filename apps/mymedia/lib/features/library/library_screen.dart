import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../domain/playback.dart';
import '../../domain/track.dart';
import '../../ui/overlay_inset.dart';
import '../../ui/error_view.dart';
import '../../ui/theme.dart';
import '../../ui/toast.dart';
import '../../ui/widgets.dart';
import '../player/player_controller.dart';
import '../player/playlist_button.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final TextEditingController _searchController = TextEditingController();
  int _tab = 0;
  String _query = '';
  String? _artistFilter;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tracksAsync = ref.watch(tracksProvider);
    final tracks = tracksAsync.value ?? const <Track>[];
    final albums = ref.watch(albumsProvider);
    final artists = ref.watch(artistsProvider);
    final favorites = ref.watch(favoriteIdsProvider).value ?? const {};
    final player = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final compact = MediaQuery.sizeOf(context).width < 620;
    final overlayInset = AppOverlayInset.of(context);

    final query = _query.trim().toLowerCase();
    var visibleTracks = tracks
        .where(
          (track) =>
              query.isEmpty ||
              '${track.title} ${track.artist} ${track.album} ${track.path}'
                  .toLowerCase()
                  .contains(query),
        )
        .toList();
    if (_artistFilter != null) {
      visibleTracks = visibleTracks
          .where((track) => track.displayArtist == _artistFilter)
          .toList();
    }

    final visibleAlbums = albums
        .where(
          (album) =>
              query.isEmpty ||
              '${album.name} ${album.artist}'.toLowerCase().contains(query),
        )
        .toList();
    final visibleArtists = artists
        .where(
          (artist) =>
              query.isEmpty ||
              artist.name.toLowerCase().contains(query.toLowerCase()),
        )
        .toList();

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
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    '曲库',
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                ),
                const PlaylistButton(expanded: true),
              ],
            ),
          ),
          TextField(
            controller: _searchController,
            onChanged: (value) => setState(() => _query = value),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded, size: 19),
              hintText: '搜索歌曲、专辑、艺术家',
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
            ),
          ),
          SizedBox(height: compact ? 10 : 12),
          SizedBox(
            height: 38,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: PillTabs<int>(
                      tabs: const [
                        PillTab<int>(value: 0, label: '曲目'),
                        PillTab<int>(value: 1, label: '专辑'),
                        PillTab<int>(value: 2, label: '艺术家'),
                      ],
                      value: _tab,
                      onChanged: (value) => setState(() => _tab = value),
                    ),
                  ),
                ),
                if (_tab == 0 && visibleTracks.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => controller.playQueue(visibleTracks, 0),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      textStyle: const TextStyle(fontSize: 12.5),
                    ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 17),
                    label: const Text('播放全部'),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(height: compact ? 10 : 14),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: overlayInset + 12),
              child: _buildBody(
                context: context,
                tracksAsync: tracksAsync,
                visibleTracks: visibleTracks,
                visibleAlbums: visibleAlbums,
                visibleArtists: visibleArtists,
                favorites: favorites,
                player: player,
                controller: controller,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required AsyncValue<List<Track>> tracksAsync,
    required List<Track> visibleTracks,
    required List<Album> visibleAlbums,
    required List<Artist> visibleArtists,
    required Set<String> favorites,
    required PlayerViewState player,
    required PlayerController controller,
  }) {
    final colors = context.appColors;
    if (tracksAsync.hasError) {
      return AppErrorView(
        error: tracksAsync.error,
        onRetry: () => ref.invalidate(tracksProvider),
      );
    }

    final allTracks = tracksAsync.value ?? const <Track>[];
    if (allTracks.isEmpty) {
      return EmptyState(
        icon: Icons.library_music_outlined,
        title: '曲库还是空的',
        actionLabel: '去添加媒体源',
        onAction: () => context.go('/sources'),
      );
    }

    return switch (_tab) {
      1 =>
        visibleAlbums.isEmpty
            ? const EmptyState(icon: Icons.album_outlined, title: '没有匹配的专辑')
            : GridView.builder(
                padding: const EdgeInsets.only(bottom: 28),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 190,
                  childAspectRatio: 0.76,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 18,
                ),
                itemCount: visibleAlbums.length,
                itemBuilder: (context, index) {
                  final album = visibleAlbums[index];
                  return AlbumCard(
                    album: album,
                    onTap: () => context.push('/album', extra: album),
                  );
                },
              ),
      2 =>
        visibleArtists.isEmpty
            ? const EmptyState(
                icon: Icons.people_outline_rounded,
                title: '没有匹配的艺术家',
              )
            : SurfaceCard(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                child: ListView.separated(
                  padding: const EdgeInsets.only(bottom: 8),
                  itemCount: visibleArtists.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 54, endIndent: 8),
                  itemBuilder: (context, index) {
                    final artist = visibleArtists[index];
                    final gradient = coverGradientFor(
                      artist.tracks.first,
                      colors,
                    );
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        mouseCursor: SystemMouseCursors.click,
                        borderRadius: BorderRadius.circular(10),
                        splashFactory: NoSplash.splashFactory,
                        highlightColor: Colors.transparent,
                        hoverColor: colors.surfaceAlt.withValues(alpha: 0.65),
                        onTap: () {
                          setState(() {
                            _artistFilter = artist.name;
                            _tab = 0;
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    colors: gradient,
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    artist.name.isEmpty
                                        ? '?'
                                        : artist.name.substring(0, 1),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      artist.name,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      '${artist.tracks.length} 首',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: colors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 17,
                                color: colors.muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
      _ => Column(
        children: [
          if (_artistFilter != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: InputChip(
                  label: Text(_artistFilter!),
                  mouseCursor: SystemMouseCursors.click,
                  deleteIcon: const MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Icon(Icons.cancel),
                  ),
                  onDeleted: () => setState(() => _artistFilter = null),
                ),
              ),
            ),
          Expanded(
            child: visibleTracks.isEmpty
                ? const EmptyState(
                    icon: Icons.search_off_rounded,
                    title: '没有匹配的曲目',
                  )
                : SurfaceCard(
                    padding: const EdgeInsets.symmetric(
                      vertical: 4,
                      horizontal: 4,
                    ),
                    child: ListView.separated(
                      padding: const EdgeInsets.only(bottom: 8),
                      itemCount: visibleTracks.length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, indent: 54, endIndent: 8),
                      itemBuilder: (context, index) {
                        final track = visibleTracks[index];
                        return TrackTile(
                          track: track,
                          isCurrent: player.currentTrack?.id == track.id,
                          isPlaying: player.isPlaying,
                          isFavorite: favorites.contains(track.id),
                          onTap: () =>
                              controller.playTrack(track, queue: visibleTracks),
                          onFavorite: () {
                            ref
                                .read(libraryServiceProvider)
                                .toggleFavorite(track.id);
                          },
                          onPlayNext: () {
                            controller.playNext(track);
                            _queueMessage('已设为下一首播放');
                          },
                          onAddToQueue: () {
                            controller.addToQueue(track);
                            _queueMessage('已加入队列');
                          },
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    };
  }

  void _queueMessage(String message) {
    context.showToast(message, duration: const Duration(seconds: 2));
  }
}
