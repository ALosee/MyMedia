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
/// Top bar: name + count (all rows, missing included) +「播放全部」and a menu
/// with 重命名 / 删除歌单.
/// Rows reuse [TrackTile]: long-press drags a playable row to reorder, a right
/// swipe reveals「移除」. Removing shows a 5-second undo toast.
///
/// Missing tracks (the file vanished from its source) stay listed in the same
/// greyed style as the 收藏 tab, sunk below the playable rows in a fixed tail:
/// - they never take part in drag reorder (reordering only touches playable
///   rows; the grey tail stays at the end);
/// - tapping one only shows a toast, it does not play;
/// -「播放全部」/ playing a row queues playable tracks only and tells the user
///   how many missing tracks were skipped;
/// - their row menu offers only「从歌单移除」(playlist reference only).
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

  void _reorder(
    List<Track> playable,
    List<Track> missing,
    int oldIndex,
    int newIndex,
  ) {
    final ids = [for (final track in playable) track.id];
    if (oldIndex < 0 || oldIndex >= ids.length || newIndex < 0) return;
    // The grey missing section is fixed at the tail: a drag that lands inside
    // it settles at the last playable slot instead of mixing the two zones.
    final target = newIndex >= ids.length ? ids.length - 1 : newIndex;
    if (target == oldIndex) return;
    final moved = ids.removeAt(oldIndex);
    ids.insert(target, moved);
    // Persist playable order first and keep the missing tail after it.
    final ordered = <String>[...ids, for (final track in missing) track.id];
    ref.read(playlistStoreProvider).reorder(widget.playlistId, ordered);
  }

  void _notifySkipped(int missingCount) {
    if (missingCount == 0) return;
    context.showToast(
      '已跳过 $missingCount 首源中已不存在的歌',
      duration: const Duration(seconds: 2),
    );
  }

  void _playAll(List<Track> playable, int missingCount) {
    if (playable.isEmpty) return;
    ref.read(playerControllerProvider.notifier).playQueue(playable, 0);
    _notifySkipped(missingCount);
  }

  void _playTrack(List<Track> playable, int index, int missingCount) {
    if (index < 0 || index >= playable.length) return;
    ref
        .read(playerControllerProvider.notifier)
        .playTrack(playable[index], queue: playable);
    _notifySkipped(missingCount);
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
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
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
    final playable = <Track>[];
    final missing = <Track>[];
    for (final track in tracks) {
      (track.missing ? missing : playable).add(track);
    }
    final favorites = ref.watch(favoriteIdsProvider).value ?? const {};
    final player = ref.watch(playerControllerProvider);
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
                  if (playable.isNotEmpty)
                    FilledButton.icon(
                      onPressed: () => _playAll(playable, missing.length),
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
                          playlistsAsync.isLoading &&
                          playlistsAsync.value == null,
                      playlist: playlist,
                      playable: playable,
                      missing: missing,
                      favorites: favorites,
                      player: player,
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
    required List<Track> playable,
    required List<Track> missing,
    required Set<String> favorites,
    required PlayerViewState player,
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
    final ordered = <Track>[...playable, ...missing];
    if (ordered.isEmpty) {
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
      itemCount: ordered.length,
      onReorderItem: (oldIndex, newIndex) =>
          _reorder(playable, missing, oldIndex, newIndex),
      itemBuilder: (context, index) {
        final track = ordered[index];
        final row = Dismissible(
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
            isCurrent: !track.missing && player.currentTrack?.id == track.id,
            isPlaying: player.isPlaying,
            isFavorite: favorites.contains(track.id),
            onTap: track.missing
                ? null
                : () => _playTrack(playable, index, missing.length),
            // A missing row keeps only「从歌单移除」; favouriting is not
            // offered there (the 收藏 tab owns un-favouriting a missing track).
            onFavorite: track.missing
                ? null
                : () {
                    ref.read(libraryServiceProvider).toggleFavorite(track.id);
                  },
            onPlayNext: () {
              ref.read(playerControllerProvider.notifier).playNext(track);
              context.showToast(
                '已设为下一首播放',
                duration: const Duration(seconds: 2),
              );
            },
            onAddToQueue: () {
              ref.read(playerControllerProvider.notifier).addToQueue(track);
              context.showToast('已加入队列', duration: const Duration(seconds: 2));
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
        );
        if (track.missing) {
          // Grey rows sit in the fixed tail and are not drag handles.
          return KeyedSubtree(
            key: ValueKey('playlist-item-${track.id}'),
            child: row,
          );
        }
        return ReorderableDelayedDragStartListener(
          key: ValueKey('playlist-item-${track.id}'),
          index: index,
          child: row,
        );
      },
    );
  }
}
