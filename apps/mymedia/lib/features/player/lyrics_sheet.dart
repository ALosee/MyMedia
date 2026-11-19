import 'package:material_ui/material_ui.dart';

import '../../domain/track.dart';
import '../../ui/glass.dart';
import '../../ui/theme.dart';
import 'lyrics_view.dart';

/// Phone lyrics drawer. It hangs off the bottom of the immersive player and
/// follows the theme-wide glass setting, so it reads as the same material as
/// the queue sheet and the menus above it.
class LyricsSheet extends StatelessWidget {
  const LyricsSheet({super.key, required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final height = MediaQuery.sizeOf(context).height * 0.76;
    const radius = BorderRadius.vertical(top: Radius.circular(26));

    return SizedBox(
      height: height,
      child: GlassBackground(
        borderRadius: radius,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.divider,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 14, 10, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '歌词',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: colors.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: colors.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: '关闭',
                      icon: const Icon(Icons.close_rounded, size: 22),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              Expanded(
                child: LyricsView(
                  track: track,
                  activeSize: 18,
                  inactiveSize: 15,
                  itemExtent: 58,
                  horizontalPadding: 24,
                  anchor: 0.38,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
