import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../domain/track.dart';
import '../../ui/toast.dart';
import '../../ui/widgets.dart';
import '../player/player_controller.dart';

/// Favourites list (曲库 · 收藏).
///
/// Favourited tracks that vanished from their source stay here greyed out with
/// the「源中已不存在」pill. They always sink below the playable favourites, do
/// not play when tapped, and can be removed for good from their row menu
/// (「从收藏移除」). Once the file shows up in a scan again the flag clears and
/// the track goes back to a normal row.
class FavoritesView extends ConsumerWidget {
  const FavoritesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
    final favorites = ref.watch(favoriteIdsProvider).value ?? const <String>{};
    final player = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    final playable = <Track>[];
    final missing = <Track>[];
    for (final track in tracks) {
      if (!favorites.contains(track.id)) continue;
      (track.missing ? missing : playable).add(track);
    }
    final ordered = <Track>[...playable, ...missing];

    if (ordered.isEmpty) {
      return const EmptyState(
        icon: Icons.favorite_border_rounded,
        title: '还没有收藏的曲目',
        message: '点曲目旁的♡，收藏的歌会出现在这里',
      );
    }

    return SurfaceCard(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 8),
        itemCount: ordered.length,
        separatorBuilder: (_, _) =>
            const Divider(height: 1, indent: 54, endIndent: 8),
        itemBuilder: (context, index) {
          final track = ordered[index];
          return TrackTile(
            key: ValueKey('favorite-${track.id}'),
            track: track,
            isCurrent: !track.missing && player.currentTrack?.id == track.id,
            isPlaying: player.isPlaying,
            // Every row here is a favourite, missing ones included: ♡ stays
            // filled. Tapping it on a missing row un-favourites it, and since
            // the track is kept only because of the favourite, that equals
            // removing it from the library.
            isFavorite: true,
            onTap: () => controller.playTrack(track, queue: playable),
            onFavorite: track.missing
                ? () {
                    ref.read(libraryServiceProvider).removeTrack(track.id);
                    context.showToast(
                      '已移除',
                      duration: const Duration(seconds: 2),
                    );
                  }
                : () {
                    ref.read(libraryServiceProvider).toggleFavorite(track.id);
                  },
            onPlayNext: track.missing
                ? null
                : () {
                    controller.playNext(track);
                    context.showToast(
                      '已设为下一首播放',
                      duration: const Duration(seconds: 2),
                    );
                  },
            onAddToQueue: track.missing
                ? null
                : () {
                    controller.addToQueue(track);
                    context.showToast(
                      '已加入队列',
                      duration: const Duration(seconds: 2),
                    );
                  },
            onRemoveFromLibrary: () {
              ref.read(libraryServiceProvider).removeTrack(track.id);
              context.showToast('已移除', duration: const Duration(seconds: 2));
            },
            removeLabel: '从收藏移除',
          );
        },
      ),
    );
  }
}
