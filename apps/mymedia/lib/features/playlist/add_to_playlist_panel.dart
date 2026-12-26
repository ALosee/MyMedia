import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../data/playlist_store.dart';
import '../../domain/track.dart';
import '../../ui/adaptive_panel.dart';
import '../../ui/theme.dart';
import '../../ui/toast.dart';
import '../../ui/widgets.dart';

/// Opens the「添加到歌单」form for [track]: a bottom sheet on phones capped at
/// 60% of the screen height, the queue-style right drawer on desktop.
/// Resolves to the playlist name the track was added to, or null when the
/// form is dismissed.
Future<String?> showAddToPlaylistPanel(BuildContext context, Track track) {
  final height = MediaQuery.sizeOf(context).height;
  return showAdaptivePanel<String>(
    context: context,
    mobileHeight: height * 0.6,
    builder: (_) => AddToPlaylistPanel(track: track),
  );
}

class AddToPlaylistPanel extends ConsumerStatefulWidget {
  const AddToPlaylistPanel({super.key, required this.track});

  final Track track;

  @override
  ConsumerState<AddToPlaylistPanel> createState() => _AddToPlaylistPanelState();
}

class _AddToPlaylistPanelState extends ConsumerState<AddToPlaylistPanel> {
  final TextEditingController _nameController = TextEditingController();
  bool _creating = false;
  bool _busy = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _addTo(Playlist playlist) async {
    if (_busy) return;
    setState(() => _busy = true);
    final added = await ref
        .read(playlistStoreProvider)
        .addTrack(playlist.id, widget.track.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (added) {
      Navigator.of(context, rootNavigator: true).pop(playlist.name);
    } else {
      context.showToast(
        '已经在「${playlist.name}」里了',
        duration: const Duration(seconds: 2),
      );
    }
  }

  Future<void> _createAndAdd() async {
    if (_busy) return;
    setState(() => _busy = true);
    final store = ref.read(playlistStoreProvider);
    final name = normalizePlaylistName(_nameController.text);
    final id = await store.createPlaylist(name);
    await store.addTrack(id, widget.track.id);
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
    final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
    final byId = {for (final track in tracks) track.id: track};

    return AdaptivePanelShell(
      title: '添加到歌单',
      trailing: TextButton.icon(
        onPressed: () => setState(() {
          _creating = !_creating;
          if (!_creating) _nameController.clear();
        }),
        icon: Icon(
          _creating ? Icons.close_rounded : Icons.add_rounded,
          size: 18,
        ),
        label: Text(_creating ? '取消' : '新建歌单'),
      ),
      onClose: () => Navigator.of(context, rootNavigator: true).pop(),
      body: Column(
        children: [
          if (_creating) _buildCreateRow(context),
          Expanded(
            child: playlists.isEmpty
                ? const EmptyState(
                    icon: Icons.queue_music_rounded,
                    title: '还没有歌单',
                    message: '点右上角「新建歌单」，建一个再加进来',
                    compact: true,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 16),
                    itemCount: playlists.length,
                    itemBuilder: (context, index) {
                      final playlist = playlists[index];
                      final coverTracks = <Track>[
                        for (final id in playlist.trackIds)
                          if (byId[id] != null && !byId[id]!.missing) byId[id]!,
                      ].take(4).toList();
                      return _PlaylistChoiceRow(
                        playlist: playlist,
                        coverTracks: coverTracks,
                        inPlaylist: playlist.trackIds.contains(widget.track.id),
                        onTap: () => _addTo(playlist),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCreateRow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _nameController,
              autofocus: true,
              onSubmitted: (_) => _createAndAdd(),
              decoration: const InputDecoration(hintText: '歌单名称'),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _busy ? null : _createAndAdd,
            child: const Text('创建并添加'),
          ),
        ],
      ),
    );
  }
}

class _PlaylistChoiceRow extends StatelessWidget {
  const _PlaylistChoiceRow({
    required this.playlist,
    required this.coverTracks,
    required this.inPlaylist,
    required this.onTap,
  });

  final Playlist playlist;
  final List<Track> coverTracks;
  final bool inPlaylist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Opacity(
      opacity: inPlaylist ? 0.55 : 1,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(10),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: colors.surfaceAlt.withValues(alpha: 0.65),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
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
                if (inPlaylist)
                  Icon(Icons.check_rounded, size: 18, color: colors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
