import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../playback/video_engine.dart';

const Color _surface = Color(0xFF17181B);
const Color _text = Color(0xFFF3F4F6);
const Color _muted = Color(0xFF9AA0A8);
const Color _divider = Color(0xFF2A2D33);
const Color _accent = Color(0xFFFF8A3C);

/// The result of a track sheet. [picked] distinguishes "关闭字幕" from the
/// sheet having been dismissed.
class PlayerTrackChoice {
  const PlayerTrackChoice({required this.picked, this.id});

  final bool picked;
  final String? id;
}

/// Portrait-mobile audio/subtitle picker. A bottom sheet reads more naturally
/// than an anchored popover on a phone.
Future<PlayerTrackChoice?> showVideoTrackSheet({
  required BuildContext context,
  required String title,
  required List<VideoTrackInfo> tracks,
  required String? currentId,
  bool includeOff = false,
}) {
  final height = math.min(MediaQuery.sizeOf(context).height * 0.55, 520.0);
  return showModalBottomSheet<PlayerTrackChoice>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height),
      child: Container(
        decoration: const BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: Color(0x14FFFFFF))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: _text,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tracks.isEmpty && !includeOff
                              ? '没有可切换的轨道'
                              : '${tracks.length + (includeOff ? 1 : 0)} 个选项',
                          style: const TextStyle(color: _muted, fontSize: 10.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    iconSize: 19,
                    style: IconButton.styleFrom(
                      foregroundColor: Colors.white70,
                      hoverColor: Colors.white.withValues(alpha: 0.08),
                      highlightColor: Colors.transparent,
                    ),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: _divider),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 24),
                children: [
                  if (includeOff)
                    _TrackTile(
                      icon: Icons.subtitles_off_rounded,
                      title: '关闭字幕',
                      selected: currentId == null || currentId == 'no',
                      onTap: () =>
                          Navigator.of(context)
                              .pop(const PlayerTrackChoice(picked: true)),
                    ),
                  for (final track in tracks)
                    _TrackTile(
                      icon: includeOff
                          ? Icons.subtitles_rounded
                          : Icons.graphic_eq_rounded,
                      title: track.label,
                      subtitle: _trackDetail(track),
                      selected: track.id == currentId,
                      onTap: () => Navigator.of(context)
                          .pop(PlayerTrackChoice(picked: true, id: track.id)),
                    ),
                  if (tracks.isEmpty && !includeOff)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(10, 8, 10, 8),
                      child: Text(
                        '当前文件只有默认音轨。',
                        style: TextStyle(
                          color: _muted,
                          fontSize: 11.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

String _trackDetail(VideoTrackInfo track) {
  return [
    if (track.language != null && track.language!.trim().isNotEmpty)
      track.language!.trim(),
    if (track.codec != null && track.codec!.trim().isNotEmpty) track.codec!,
    if (track.channels != null) '${track.channels}ch',
    if (track.isExternal) '外挂',
  ].join(' · ');
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final special = title == '关闭字幕' || title == '自动' || title == '关闭';
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected && !special
            ? _accent.withValues(alpha: 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          // Auto / off are states, not "chosen tracks": no tint or focus
          // highlight for them, only the check mark.
          hoverColor: special
              ? Colors.transparent
              : Colors.white.withValues(alpha: 0.055),
          focusColor: special
              ? Colors.transparent
              : Colors.white.withValues(alpha: 0.06),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: selected && !special
                      ? _accent
                      : Colors.white.withValues(alpha: 0.82),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected && !special ? _accent : _text,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10.5, color: _muted),
                        ),
                      ],
                    ],
                  ),
                ),
                if (selected)
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: special ? Colors.white54 : _accent,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
