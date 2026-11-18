import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../domain/lyrics.dart';
import '../../domain/track.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'player_controller.dart';

final lyricsProvider = FutureProvider.family<Lyrics?, Track>((ref, track) {
  return ref.watch(lyricsServiceProvider).load(track);
});

class LyricsSheet extends ConsumerStatefulWidget {
  const LyricsSheet({super.key, required this.track});

  final Track track;

  @override
  ConsumerState<LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends ConsumerState<LyricsSheet> {
  static const _itemExtent = 52.0;

  final ScrollController _scrollController = ScrollController();
  int _lastIndex = -1;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final lyrics = ref.watch(lyricsProvider(widget.track));
    final position = ref.watch(
      playerControllerProvider.select((state) => state.position),
    );
    final height = MediaQuery.sizeOf(context).height * 0.72;

    return Container(
      height: height,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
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
            padding: const EdgeInsets.fromLTRB(20, 14, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '歌词 · ${widget.track.displayTitle}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: lyrics.when(
              loading: () => const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              ),
              error: (error, stackTrace) => EmptyState(
                icon: Icons.lyrics_outlined,
                title: '歌词加载失败',
                message: error.toString(),
              ),
              data: (data) {
                if (data == null || data.isEmpty) {
                  return const EmptyState(
                    icon: Icons.lyrics_outlined,
                    title: '暂无歌词',
                    message: '把同名 .lrc 文件放在音频旁边，就会自动识别。',
                  );
                }
                return _buildLyrics(context, data, position);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLyrics(BuildContext context, Lyrics lyrics, Duration position) {
    final colors = context.appColors;
    final currentIndex = lyrics.indexAt(position);

    if (currentIndex != _lastIndex) {
      _lastIndex = currentIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        final target = (currentIndex * _itemExtent - 90).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        );
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      });
    }

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      itemExtent: _itemExtent,
      itemCount: lyrics.lines.length,
      itemBuilder: (context, index) {
        final active = index == currentIndex;
        return Center(
          child: Text(
            lyrics.lines[index].text,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: active ? 17 : 14.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w400,
              color: active ? colors.accent : colors.muted,
              height: 1.35,
            ),
          ),
        );
      },
    );
  }
}
