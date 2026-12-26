import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../domain/playback.dart';
import '../../domain/track.dart';
import '../../ui/glass.dart';
import '../../ui/overlay_inset.dart';
import '../../ui/spring_menu.dart';
import '../../ui/theme.dart';
import '../../ui/toast.dart';
import '../../ui/widgets.dart';
import '../player/player_controller.dart';
import 'add_to_playlist_panel.dart';

/// One user-built playlist (「歌单」) at `/playlist/:id`.
///
/// Top bar: name + count +「播放全部」and a menu with 重命名 / 删除歌单.
/// Rows reuse [TrackTile]; long-press drags the whole row to reorder, a right
/// swipe reveals「移除」. Removing shows a 5-second undo toast.
class PlaylistDetailScreen extends ConsumerStatefulWidget {
  const PlaylistDetailScreen({super.key, required this.playlistId});

  final String playlistId;

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/library?tab=playlists');
    }
  }

  Future<void> _remove(Track track) async {
    final store = ref.read(playlistStoreProvider);
    final position = await store.removeTrack(widget.playlistId, track.id);
    if (!mounted || position == null) return;
    context.showToast(
      '已移除',
      actionLabel: '撤销',
      duration: const Duration(seconds: 5),
      onAction: () {
        store.restoreTrack(widget.playlistId, track.id, position);
      },
    );
  }

  void _reorder(List<Track> tracks, int oldIndex, int newIndex) {
    final ids = [for (final track in tracks) track.id];
    if (oldIndex < 0 ||
        oldIndex >= ids.length ||
        newIndex < 0 ||
        newIndex >= ids.length ||
        oldIndex == newIndex) {
      return;
    }
    final moved = ids.removeAt(oldIndex);
    ids.insert(newIndex, moved);
    ref.read(playlistStoreProvider).reorder(widget.playlistId, ids);
  }

  Future<void> _rename(Playlist playlist) async {
    final controller = TextEditingController(text: playlist.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => GlassDialog(
        title: '重命名歌单',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
        child: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
          decoration: const InputDecoration(hintText: '歌单名称'),
        ),
      ),
    );
    controller.dispose();
    if (name == null || !mounted) return;
    await ref.read(playlistStoreProvider).renamePlaylist(playlist.id, name);
  }

  Future<void> _delete(Playlist playlist) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => GlassDialog(
        title: '删除歌单？',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
        child: Text('「${playlist.name}」会从歌单列表里消失，里面的歌曲不会被删除。'),
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(playlistStoreProvider).deletePlaylist(playlist.id);
    if (!mounted) return;
    context.showToast('已删除歌单', duration: const Duration(seconds: 2));
    _back();
  }

  @override
  Widget build(BuildContext context) {
    final playlistsAsync = ref.watch(playlistsProvider);
    final playlists = playlistsAsync.value ?? const <Playlist>[];
    Playlist? playlist;
    for (final candidate in playlists) {
      if (candidate.id == widget.playlistId) {
        playlist = candidate;
        break;
      }
    }
    final tracks = ref.watch(playlistTracksProvider(widget.playlistId));
    final favorites = ref.watch(favoriteIdsProvider).value ?? const {};
    final player = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final overlayInset = AppOverlayInset.of(context);
    final width = MediaQuery.sizeOf(context).width;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageTopBar(
              title: playlist == null
                  ? '歌单'
                  : '${playlist.name} · ${tracks.length} 首',
              onBack: _back,
              actions: [
                if (playlist != null) ...[
                  if (tracks.isNotEmpty)
                    FilledButton.icon(
                      onPressed: () => controller.playQueue(tracks, 0),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        textStyle: const TextStyle(fontSize: 12.5),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 17),
                      label: const Text('播放全部'),
                    ),
                  const SizedBox(width: 6),
                  SpringMenuButton(
                    tooltip: '歌单操作',
                    items: [
                      SpringMenuItem(
                        icon: Icons.edit_outlined,
                        label: '重命名',
                        onTap: () => _rename(playlist!),
                        dividerAfter: true,
                      ),
                      SpringMenuItem(
                        icon: Icons.delete_outline_rounded,
                        label: '删除歌单',
                        onTap: () => _delete(playlist!),
                      ),
                    ],
                  ),
                  const SizedBox(width: 4),
                ],
              ],
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      width >= 900 ? 16 : 8,
                      8,
                      width >= 900 ? 16 : 8,
                      0,
                    ),
                    child: _buildBody(
                      loading:
                          playlistsAsync.isLoading && playlistsAsync.value == null,
                      playlist: playlist,
                      tracks: tracks,
                      favorites: favorites,
                      player: player,
                      controller: controller,
                      overlayInset: overlayInset,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody({
    required bool loading,
    required Playlist? playlist,
    required List<Track> tracks,
    required Set<String> favorites,
    required PlayerViewState player,
    required PlayerController controller,
    required double overlayInset,
  }) {
    if (loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }
    if (playlist == null) {
      return EmptyState(
        icon: Icons.queue_music_rounded,
        title: '歌单不存在',
        message: '这个歌单可能已经被删除了',
        actionLabel: '去曲库',
        onAction: () => context.go('/library'),
      );
    }
    if (tracks.isEmpty) {
      return EmptyState(
        icon: Icons.queue_music_rounded,
        title: '歌单里还没有歌',
        message: '去曲库里挑几首加进来',
        actionLabel: '去曲库',
        onAction: () => context.go('/library'),
      );
    }
    final colors = context.appColors;
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      padding: EdgeInsets.only(top: 4, bottom: 28 + overlayInset),
      itemCount: tracks.length,
      onReorderItem: (oldIndex, newIndex) =>
          _reorder(tracks, oldIndex, newIndex),
      itemBuilder: (context, index) {
        final track = tracks[index];
        return ReorderableDelayedDragStartListener(
          key: ValueKey('playlist-item-${track.id}'),
          index: index,
          child: Dismissible(
            key: ValueKey('playlist-dismiss-${track.id}'),
            direction: DismissDirection.startToEnd,
            background: Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                color: colors.danger.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: colors.danger,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '移除',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.danger,
                    ),
                  ),
                ],
              ),
            ),
            confirmDismiss: (_) async {
              await _remove(track);
              return false;
            },
            child: TrackTile(
              track: track,
              isCurrent: player.currentTrack?.id == track.id,
              isPlaying: player.isPlaying,
              isFavorite: favorites.contains(track.id),
              onTap: () => controller.playTrack(track, queue: tracks),
              onFavorite: () {
                ref.read(libraryServiceProvider).toggleFavorite(track.id);
              },
              onPlayNext: () {
                controller.playNext(track);
                context.showToast(
                  '已设为下一首播放',
                  duration: const Duration(seconds: 2),
                );
              },
              onAddToQueue: () {
                controller.addToQueue(track);
                context.showToast(
                  '已加入队列',
                  duration: const Duration(seconds: 2),
                );
              },
              onAddToPlaylist: () async {
                final added = await showAddToPlaylistPanel(context, track);
                if (added != null && context.mounted) {
                  context.showToast(
                    '已添加到「$added」',
                    duration: const Duration(seconds: 2),
                  );
                }
              },
              onRemoveFromPlaylist: () => _remove(track),
            ),
          ),
        );
      },
    );
  }
}
