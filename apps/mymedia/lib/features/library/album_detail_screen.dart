import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../domain/track.dart';
import '../../ui/theme.dart';
import '../../ui/toast.dart';
import '../../ui/widgets.dart';
import '../player/player_controller.dart';
import '../playlist/add_to_playlist_panel.dart';

class AlbumDetailScreen extends ConsumerWidget {
  const AlbumDetailScreen({super.key, required this.album});

  final Album album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerControllerProvider);
    final favorites = ref.watch(favoriteIdsProvider).value ?? const {};
    final controller = ref.read(playerControllerProvider.notifier);
    final colors = context.appColors;
    final width = MediaQuery.sizeOf(context).width;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageTopBar(
              title: '专辑',
              onBack: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/library');
                }
              },
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          width >= 900 ? 24 : 16,
                          12,
                          width >= 900 ? 24 : 16,
                          20,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: SurfaceCard(
                            padding: const EdgeInsets.all(20),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final wide = constraints.maxWidth >= 700;
                                final cover = CoverArt(
                                  track: album.first,
                                  size: wide ? 200 : 150,
                                  radius: 18,
                                  showShadow: true,
                                );
                                final info = Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '专辑',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 1.4,
                                        color: colors.accent,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      album.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineMedium,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      album.artist ?? '未知艺术家',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: colors.muted,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${album.tracks.length} 首 · ${formatDuration(album.totalDuration)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colors.muted,
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    FilledButton.icon(
                                      onPressed: () =>
                                          controller.playQueue(album.tracks, 0),
                                      icon: const Icon(
                                        Icons.play_arrow_rounded,
                                        size: 18,
                                      ),
                                      label: const Text('播放全部'),
                                    ),
                                  ],
                                );

                                if (wide) {
                                  return Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      cover,
                                      const SizedBox(width: 26),
                                      Expanded(child: info),
                                    ],
                                  );
                                }
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Center(child: cover),
                                    const SizedBox(height: 18),
                                    info,
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          width >= 900 ? 24 : 16,
                          0,
                          width >= 900 ? 24 : 16,
                          6,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: Text(
                            '曲目',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontSize: 16),
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: EdgeInsets.symmetric(
                          horizontal: width >= 900 ? 16 : 8,
                        ),
                        sliver: SliverList.builder(
                          itemCount: album.tracks.length,
                          itemBuilder: (context, index) {
                            final track = album.tracks[index];
                            return TrackTile(
                              track: track,
                              isCurrent: player.currentTrack?.id == track.id,
                              isPlaying: player.isPlaying,
                              isFavorite: favorites.contains(track.id),
                              onTap: () =>
                                  controller.playQueue(album.tracks, index),
                              onFavorite: () {
                                ref
                                    .read(libraryServiceProvider)
                                    .toggleFavorite(track.id);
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
                                final added = await showAddToPlaylistPanel(
                                  context,
                                  track,
                                );
                                if (added != null && context.mounted) {
                                  context.showToast(
                                    '已添加到「$added」',
                                    duration: const Duration(seconds: 2),
                                  );
                                }
                              },
                            );
                          },
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 32)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
