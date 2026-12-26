import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../domain/playback.dart';
import '../../domain/track.dart';
import '../../ui/overlay_inset.dart';
import '../../ui/error_view.dart';
import '../../ui/sort_menu_button.dart';
import '../../ui/theme.dart';
import '../../ui/toast.dart';
import '../../ui/widgets.dart';
import '../player/player_controller.dart';
import '../player/playlist_button.dart';
import '../playlist/add_to_playlist_panel.dart';
import 'favorites_view.dart';

enum TrackSort { recent, title, artist, duration, year }

enum AlbumSort { recent, title, artist, year }

enum ArtistSort { name, trackCount }

extension TrackSortLabel on TrackSort {
  String get label => switch (this) {
    TrackSort.recent => '最近添加',
    TrackSort.title => '标题 A–Z',
    TrackSort.artist => '艺术家 A–Z',
    TrackSort.duration => '时长',
    TrackSort.year => '年份（新→旧）',
  };
}

extension AlbumSortLabel on AlbumSort {
  String get label => switch (this) {
    AlbumSort.recent => '最近添加',
    AlbumSort.title => '标题 A–Z',
    AlbumSort.artist => '艺术家 A–Z',
    AlbumSort.year => '年份（新→旧）',
  };
}

extension ArtistSortLabel on ArtistSort {
  String get label => switch (this) {
    ArtistSort.name => '名称 A–Z',
    ArtistSort.trackCount => '曲目数多到少',
  };
}

/// In-memory sort choices for the library tabs. Kept across tab switches and
/// page navigation for the session (not persisted to disk).
class LibrarySortState {
  const LibrarySortState({
    this.track = TrackSort.recent,
    this.album = AlbumSort.recent,
    this.artist = ArtistSort.name,
  });

  final TrackSort track;
  final AlbumSort album;
  final ArtistSort artist;

  LibrarySortState copyWith({
    TrackSort? track,
    AlbumSort? album,
    ArtistSort? artist,
  }) {
    return LibrarySortState(
      track: track ?? this.track,
      album: album ?? this.album,
      artist: artist ?? this.artist,
    );
  }
}

class LibrarySortController extends Notifier<LibrarySortState> {
  @override
  LibrarySortState build() => const LibrarySortState();

  void setTrack(TrackSort value) => state = state.copyWith(track: value);

  void setAlbum(AlbumSort value) => state = state.copyWith(album: value);

  void setArtist(ArtistSort value) => state = state.copyWith(artist: value);
}

final librarySortProvider =
    NotifierProvider<LibrarySortController, LibrarySortState>(
      LibrarySortController.new,
    );

int _compareText(String a, String b) =>
    a.toLowerCase().compareTo(b.toLowerCase());

/// Newest first; entries without a timestamp sink to the bottom.
int _compareRecent(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return b.compareTo(a);
}

int _compareYear(int? a, int? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return b.compareTo(a);
}

/// Dart's sort is not stable; ties keep their incoming order via the index.
List<T> _stableSort<T>(List<T> input, int Function(T a, T b) compare) {
  final indexed = [for (var i = 0; i < input.length; i++) (i, input[i])];
  indexed.sort((a, b) {
    final result = compare(a.$2, b.$2);
    return result != 0 ? result : a.$1.compareTo(b.$1);
  });
  return [for (final item in indexed) item.$2];
}

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, this.initialTab = 0});

  /// 0 曲目 · 1 专辑 · 2 艺术家 · 3 歌单 · 4 收藏.
  /// Set from `/library?tab=playlists`.
  final int initialTab;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final TextEditingController _searchController = TextEditingController();
  late int _tab = widget.initialTab.clamp(0, 4);
  String _query = '';
  String? _artistFilter;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _artistFilter = null;
    });
  }

  Future<void> _addToPlaylist(Track track) async {
    final added = await showAddToPlaylistPanel(context, track);
    if (added != null && mounted) {
      _queueMessage('已添加到「$added」');
    }
  }

  List<Track> _sortTracks(List<Track> input, TrackSort sort) {
    switch (sort) {
      case TrackSort.recent:
        return _stableSort(
          input,
          (a, b) => _compareRecent(a.mtime, b.mtime),
        );
      case TrackSort.title:
        return _stableSort(
          input,
          (a, b) => _compareText(a.displayTitle, b.displayTitle),
        );
      case TrackSort.artist:
        return _stableSort(input, (a, b) {
          final byArtist = _compareText(a.displayArtist, b.displayArtist);
          return byArtist != 0
              ? byArtist
              : _compareText(a.displayTitle, b.displayTitle);
        });
      case TrackSort.duration:
        return _stableSort(input, (a, b) {
          final aDuration = a.duration;
          final bDuration = b.duration;
          if (aDuration == null && bDuration == null) {
            return _compareText(a.displayTitle, b.displayTitle);
          }
          if (aDuration == null) return 1;
          if (bDuration == null) return -1;
          final byDuration = aDuration.compareTo(bDuration);
          return byDuration != 0
              ? byDuration
              : _compareText(a.displayTitle, b.displayTitle);
        });
      case TrackSort.year:
        return _stableSort(input, (a, b) {
          final byYear = _compareYear(a.year, b.year);
          return byYear != 0
              ? byYear
              : _compareText(a.displayTitle, b.displayTitle);
        });
    }
  }

  DateTime? _albumLatestMtime(Album album) {
    DateTime? latest;
    for (final track in album.tracks) {
      final mtime = track.mtime;
      if (mtime != null && (latest == null || mtime.isAfter(latest))) {
        latest = mtime;
      }
    }
    return latest;
  }

  int? _albumYear(Album album) {
    int? newest;
    for (final track in album.tracks) {
      final year = track.year;
      if (year != null && (newest == null || year > newest)) newest = year;
    }
    return newest;
  }

  List<Album> _sortAlbums(List<Album> input, AlbumSort sort) {
    switch (sort) {
      case AlbumSort.recent:
        return _stableSort(
          input,
          (a, b) => _compareRecent(_albumLatestMtime(a), _albumLatestMtime(b)),
        );
      case AlbumSort.title:
        return _stableSort(input, (a, b) => _compareText(a.name, b.name));
      case AlbumSort.artist:
        return _stableSort(input, (a, b) {
          final byArtist = _compareText(a.artist ?? '', b.artist ?? '');
          return byArtist != 0 ? byArtist : _compareText(a.name, b.name);
        });
      case AlbumSort.year:
        return _stableSort(input, (a, b) {
          final byYear = _compareYear(_albumYear(a), _albumYear(b));
          return byYear != 0 ? byYear : _compareText(a.name, b.name);
        });
    }
  }

  List<Artist> _sortArtists(List<Artist> input, ArtistSort sort) {
    switch (sort) {
      case ArtistSort.name:
        return _stableSort(input, (a, b) => _compareText(a.name, b.name));
      case ArtistSort.trackCount:
        return _stableSort(input, (a, b) {
          final byCount = b.tracks.length.compareTo(a.tracks.length);
          return byCount != 0 ? byCount : _compareText(a.name, b.name);
        });
    }
  }

  Widget? _buildSortButton(bool libraryEmpty, LibrarySortState sortState) {
    if (libraryEmpty) return null;
    final controller = ref.read(librarySortProvider.notifier);
    switch (_tab) {
      case 0:
        return SortMenuButton<TrackSort>(
          value: sortState.track,
          options: [
            for (final sort in TrackSort.values)
              SortOption(value: sort, label: sort.label),
          ],
          onChanged: controller.setTrack,
        );
      case 1:
        return SortMenuButton<AlbumSort>(
          value: sortState.album,
          options: [
            for (final sort in AlbumSort.values)
              SortOption(value: sort, label: sort.label),
          ],
          onChanged: controller.setAlbum,
        );
      case 2:
        return SortMenuButton<ArtistSort>(
          value: sortState.artist,
          options: [
            for (final sort in ArtistSort.values)
              SortOption(value: sort, label: sort.label),
          ],
          onChanged: controller.setArtist,
        );
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tracksAsync = ref.watch(tracksProvider);
    final tracks = tracksAsync.value ?? const <Track>[];
    final albums = ref.watch(albumsProvider);
    final artists = ref.watch(artistsProvider);
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
    final favorites = ref.watch(favoriteIdsProvider).value ?? const {};
    final sortState = ref.watch(librarySortProvider);
    final player = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final compact = MediaQuery.sizeOf(context).width < 620;
    final overlayInset = AppOverlayInset.of(context);

    final query = _query.trim().toLowerCase();
    var visibleTracks = tracks
        .where(
          (track) =>
              // Missing favourites only show up in the 收藏 tab, greyed out.
              !track.missing &&
              (query.isEmpty ||
                  '${track.title} ${track.artist} ${track.album} ${track.path}'
                      .toLowerCase()
                      .contains(query)),
        )
        .toList();
    if (_artistFilter != null) {
      visibleTracks = visibleTracks
          .where((track) => track.displayArtist == _artistFilter)
          .toList();
    }
    visibleTracks = _sortTracks(visibleTracks, sortState.track);

    final visibleAlbums = _sortAlbums(
      albums
          .where(
            (album) =>
                query.isEmpty ||
                '${album.name} ${album.artist}'.toLowerCase().contains(query),
          )
          .toList(),
      sortState.album,
    );
    final visibleArtists = _sortArtists(
      artists
          .where(
            (artist) =>
                query.isEmpty || artist.name.toLowerCase().contains(query),
          )
          .toList(),
      sortState.artist,
    );
    final visiblePlaylists = playlists
        .where(
          (playlist) =>
              query.isEmpty || playlist.name.toLowerCase().contains(query),
        )
        .toList();
    final libraryEmpty = tracks.isEmpty;
    final sortButton = _buildSortButton(libraryEmpty, sortState);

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
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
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
              ),
              if (sortButton != null) ...[
                const SizedBox(width: 8),
                sortButton,
              ],
            ],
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
                        PillTab<int>(value: 3, label: '歌单'),
                        PillTab<int>(value: 4, label: '收藏'),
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
                allTracks: tracks,
                visibleTracks: visibleTracks,
                visibleAlbums: visibleAlbums,
                visibleArtists: visibleArtists,
                playlists: playlists,
                visiblePlaylists: visiblePlaylists,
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
    required List<Track> allTracks,
    required List<Track> visibleTracks,
    required List<Album> visibleAlbums,
    required List<Artist> visibleArtists,
    required List<Playlist> playlists,
    required List<Playlist> visiblePlaylists,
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

    if (allTracks.isEmpty) {
      return EmptyState(
        icon: Icons.library_music_outlined,
        title: '曲库还是空的',
        message: '添加一个媒体源，扫描后歌曲就会出现在这里',
        actionLabel: '添加媒体源',
        onAction: () => context.go('/sources?add=1'),
      );
    }

    final keyword = _query.trim();
    final trackById = {for (final track in allTracks) track.id: track};

    switch (_tab) {
      case 1:
        if (visibleAlbums.isEmpty) {
          return EmptyState(
            icon: Icons.album_outlined,
            title: '没有匹配的专辑',
            message: '换个关键词试试',
            secondaryLabel: keyword.isEmpty ? null : '清空搜索',
            onSecondary: keyword.isEmpty ? null : _clearFilters,
          );
        }
        return GridView.builder(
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
        );
      case 2:
        if (visibleArtists.isEmpty) {
          return EmptyState(
            icon: Icons.people_outline_rounded,
            title: '没有匹配的艺术家',
            message: '换个关键词试试',
            secondaryLabel: keyword.isEmpty ? null : '清空搜索',
            onSecondary: keyword.isEmpty ? null : _clearFilters,
          );
        }
        return SurfaceCard(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: ListView.separated(
            padding: const EdgeInsets.only(bottom: 8),
            itemCount: visibleArtists.length,
            separatorBuilder: (_, _) =>
                const Divider(height: 1, indent: 54, endIndent: 8),
            itemBuilder: (context, index) {
              final artist = visibleArtists[index];
              final gradient = coverGradientFor(artist.tracks.first, colors);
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
        );
      case 3:
        if (playlists.isEmpty) {
          return EmptyState(
            icon: Icons.queue_music_rounded,
            title: '歌单里还没有歌',
            message: '去曲库里挑几首加进来',
            actionLabel: '去曲库',
            onAction: () => setState(() {
              _tab = 0;
              _artistFilter = null;
            }),
          );
        }
        if (visiblePlaylists.isEmpty) {
          return EmptyState(
            icon: Icons.search_off_rounded,
            title: '没找到「$keyword」',
            message: '换个关键词试试，或清空筛选',
            secondaryLabel: '清空筛选',
            onSecondary: _clearFilters,
          );
        }
        return SurfaceCard(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: ListView.separated(
            padding: const EdgeInsets.only(bottom: 8),
            itemCount: visiblePlaylists.length,
            separatorBuilder: (_, _) =>
                const Divider(height: 1, indent: 66, endIndent: 8),
            itemBuilder: (context, index) {
              final playlist = visiblePlaylists[index];
              final coverTracks = <Track>[
                for (final id in playlist.trackIds.take(4))
                  if (trackById[id] != null) trackById[id]!,
              ];
              return _PlaylistRow(
                playlist: playlist,
                coverTracks: coverTracks,
                onTap: () => context.push('/playlist/${playlist.id}'),
              );
            },
          ),
        );
      case 4:
        return const FavoritesView();
      default:
        return Column(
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
                  ? EmptyState(
                      icon: Icons.search_off_rounded,
                      title: keyword.isEmpty
                          ? '没有匹配的曲目'
                          : '没找到「$keyword」',
                      message: keyword.isEmpty
                          ? '换个筛选试试，或清空筛选'
                          : '换个关键词试试，或清空筛选',
                      secondaryLabel: '清空筛选',
                      onSecondary: _clearFilters,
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
                            onTap: () => controller.playTrack(
                              track,
                              queue: visibleTracks,
                            ),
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
                            onAddToPlaylist: () => _addToPlaylist(track),
                          );
                        },
                      ),
                    ),
            ),
          ],
        );
    }
  }

  void _queueMessage(String message) {
    context.showToast(message, duration: const Duration(seconds: 2));
  }
}

class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow({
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(10),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: colors.surfaceAlt.withValues(alpha: 0.65),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              PlaylistCover(
                name: playlist.name,
                tracks: coverTracks,
                size: 44,
                radius: 8,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${playlist.trackCount} 首',
                      style: TextStyle(fontSize: 11, color: colors.muted),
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
  }
}
