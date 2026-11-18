import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../ui/glass.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'player_controller.dart';

class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final track = state.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final colors = context.appColors;
    final controller = ref.read(playerControllerProvider.notifier);
    final dark = Theme.of(context).brightness == Brightness.dark;
    const radius = 18.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.26 : 0.08),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            children: [
              Positioned.fill(
                child: GlassBackground(
                  borderRadius: BorderRadius.circular(radius),
                ),
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => context.push('/now-playing'),
                  splashFactory: NoSplash.splashFactory,
                  highlightColor: Colors.transparent,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LinearProgressIndicator(
                        value: state.progress,
                        minHeight: 2,
                        backgroundColor: colors.surfaceAlt,
                        color: colors.accent,
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
                        child: Row(
                          children: [
                            Hero(
                              tag: 'cover-${track.id}',
                              child: CoverArt(
                                track: track,
                                size: 44,
                                radius: 10,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.displayTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    track.displayArtist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: colors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: controller.togglePlayPause,
                              tooltip: state.isPlaying ? '暂停' : '播放',
                              visualDensity: VisualDensity.compact,
                              iconSize: 21,
                              icon: Icon(
                                state.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                            ),
                            IconButton(
                              onPressed: controller.next,
                              tooltip: '下一首',
                              visualDensity: VisualDensity.compact,
                              iconSize: 21,
                              icon: const Icon(Icons.skip_next_rounded),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
