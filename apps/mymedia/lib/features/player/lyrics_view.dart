import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../domain/lyrics.dart';
import '../../domain/track.dart';
import '../../ui/theme.dart';
import 'player_controller.dart';

final lyricsProvider = FutureProvider.family<Lyrics?, Track>((ref, track) {
  return ref.watch(lyricsServiceProvider).load(track);
});

/// The line that is being sung right now, used by the immersive phone player.
///
/// It keeps the line centred in a fixed height so the surrounding layout does
/// not jump when a track has no lyrics, and cross-fades only the text when the
/// line changes.
class CurrentLyricLine extends ConsumerWidget {
  const CurrentLyricLine({
    super.key,
    required this.track,
    this.height = 52,
    this.fontSize = 18,
  });

  final Track track;
  final double height;
  final double fontSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final lyrics = ref.watch(lyricsProvider(track)).value;
    final position = ref.watch(
      playerControllerProvider.select((state) => state.position),
    );

    String? text;
    if (lyrics != null && !lyrics.isEmpty) {
      final index = lyrics.indexAt(position);
      if (index >= 0 && index < lyrics.lines.length) {
        text = lyrics.lines[index].text;
      }
    }

    return SizedBox(
      height: height,
      width: double.infinity,
      child: Align(
        alignment: Alignment.centerLeft,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.centerLeft,
            children: [...previousChildren, ?currentChild],
          ),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.22),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: text == null
              ? const SizedBox.shrink()
              : Text(
                  text,
                  key: ValueKey<String>(text),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fontSize,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: colors.text,
                  ),
                ),
        ),
      ),
    );
  }
}

/// A scrolling lyric column shared by the phone sheet and the desktop player.
class LyricsView extends ConsumerStatefulWidget {
  const LyricsView({
    super.key,
    required this.track,
    this.alignment = TextAlign.left,
    this.activeSize = 18,
    this.inactiveSize = 15,
    this.itemExtent = 58,
    this.horizontalPadding = 24,
    this.verticalPadding = 24,
    this.anchor = 0.38,
  });

  final Track track;
  final TextAlign alignment;
  final double activeSize;
  final double inactiveSize;
  final double itemExtent;
  final double horizontalPadding;
  final double verticalPadding;

  /// Where the active line sits in the viewport, as a fraction of its height.
  final double anchor;

  @override
  ConsumerState<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<LyricsView> {
  final ScrollController _scrollController = ScrollController();
  int _lastIndex = -1;

  @override
  void didUpdateWidget(LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.id != widget.track.id) {
      _lastIndex = -1;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _syncScroll(int index) {
    if (index == _lastIndex) {
      return;
    }
    _lastIndex = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      final position = _scrollController.position;
      final target =
          (widget.verticalPadding +
                  index * widget.itemExtent -
                  position.viewportDimension * widget.anchor)
              .clamp(0.0, position.maxScrollExtent);
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final lyricsAsync = ref.watch(lyricsProvider(widget.track));
    final position = ref.watch(
      playerControllerProvider.select((state) => state.position),
    );

    return lyricsAsync.when(
      loading: () => const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      ),
      error: (error, stackTrace) => const _LyricsMessage(
        title: '歌词加载失败',
        message: '可以稍后重试，或检查同目录下的 .lrc 文件。',
      ),
      data: (lyrics) {
        if (lyrics == null || lyrics.isEmpty) {
          return const _LyricsMessage(
            title: '暂无歌词',
            message: '把同名 .lrc 文件放在音频旁边，就会自动识别。',
          );
        }
        final currentIndex = lyrics.indexAt(position);
        _syncScroll(currentIndex);
        return ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.symmetric(
            horizontal: widget.horizontalPadding,
            vertical: widget.verticalPadding,
          ),
          itemExtent: widget.itemExtent,
          itemCount: lyrics.lines.length,
          itemBuilder: (context, index) {
            final active = index == currentIndex;
            final colors = context.appColors;
            return AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              style: DefaultTextStyle.of(context).style.copyWith(
                fontSize: active ? widget.activeSize : widget.inactiveSize,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                height: 1.32,
                letterSpacing: active ? -0.2 : 0,
                color: active
                    ? colors.text
                    : colors.muted.withValues(alpha: 0.78),
              ),
              child: Text(
                lyrics.lines[index].text,
                textAlign: widget.alignment,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            );
          },
        );
      },
    );
  }
}

class _LyricsMessage extends StatelessWidget {
  const _LyricsMessage({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lyrics_outlined,
              size: 30,
              color: colors.muted.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.muted,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: colors.muted.withValues(alpha: 0.72),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
