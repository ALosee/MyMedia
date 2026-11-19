import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/glass.dart';
import '../../ui/spring_press.dart';
import '../../ui/theme.dart';
import 'player_controller.dart';
import 'queue_sheet.dart';

/// The playback-queue shortcut. On phones the queue opens as a bottom sheet,
/// on desktop as a right-side drawer. Its press is the FlClash spring press.
class PlaylistButton extends ConsumerWidget {
  const PlaylistButton({super.key, this.expanded = false});

  /// A labelled pill for page headers; otherwise a round icon button.
  final bool expanded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final count = ref.watch(
      playerControllerProvider.select((state) => state.queue.length),
    );
    final width = expanded ? 104.0 : 38.0;
    return SpringPress(
      side: width,
      onTap: () => showPlaybackQueue(context),
      child: Tooltip(
        message: count == 0 ? '播放列表' : '播放列表 · $count 首',
        child: GlassBackground(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            width: width,
            height: 38,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.queue_music_rounded, size: 19, color: colors.accent),
                if (expanded) ...[
                  const SizedBox(width: 6),
                  Text(
                    '播放列表',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.text,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
