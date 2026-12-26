import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../data/library_cleanup_service.dart';
import '../../domain/media.dart';
import '../../domain/source_config.dart';
import '../../domain/track.dart';
import '../../domain/video.dart';
import '../../ui/adaptive_panel.dart';
import '../../ui/error_view.dart';
import '../../ui/form_buttons.dart';
import '../../ui/glass.dart';
import '../../ui/overlay_inset.dart';
import '../../ui/spring_buttons.dart';
import '../../ui/spring_menu.dart';
import '../../ui/theme.dart';
import '../../ui/toast.dart';
import '../../ui/widgets.dart';
import 'source_controller.dart';
import 'source_editor_panel.dart';
import 'source_scan_panel.dart';
import 'source_type_ui.dart';

class SourcesScreen extends ConsumerStatefulWidget {
  const SourcesScreen({super.key, this.openAddOnStart = false});

  /// Set when arriving from `/sources?add=1` (the empty-library
  /// 「添加媒体源」button): the add-source panel opens by itself on first
  /// build so one tap is enough.
  final bool openAddOnStart;

  @override
  ConsumerState<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends ConsumerState<SourcesScreen> {
  String? _handledEditRequest;

  /// `/sources?edit=<id>` is how the error states' 「去修改」 / 「编辑媒体源」 /
  /// 「重新选择」 buttons land here: open that source's editor once, then drop
  /// the query so coming back does not reopen it.
  void _handleEditRequest(
    BuildContext context,
    AsyncValue<List<SourceConfig>> sourcesAsync,
  ) {
    if (GoRouter.maybeOf(context) == null) return;
    final editId = GoRouterState.of(context).uri.queryParameters['edit'];
    if (editId == null || editId == _handledEditRequest) return;
    final sources = sourcesAsync.value;
    if (sources == null) return;
    _handledEditRequest = editId;
    final source = sources.where((item) => item.id == editId).firstOrNull;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!context.mounted) return;
      if (source != null) {
        await _showEditor(source: source);
      }
      final router = context.mounted ? GoRouter.maybeOf(context) : null;
      if (router == null) return;
      if (router.routeInformationProvider.value.uri.queryParameters['edit'] !=
          null) {
        router.go('/sources');
      }
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.openAddOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showEditor();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sourcesAsync = ref.watch(sourcesProvider);
    _handleEditRequest(context, sourcesAsync);
    final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
    final videos = ref.watch(videosProvider).value ?? const <VideoItem>[];
    final overlayInset = AppOverlayInset.of(context);
    final compact = MediaQuery.sizeOf(context).width < 620;
    final counts = <String, int>{};
    for (final track in tracks) {
      counts[track.accountId] = (counts[track.accountId] ?? 0) + 1;
    }
    final videoCounts = <String, int>{};
    for (final video in videos) {
      videoCounts[video.accountId] = (videoCounts[video.accountId] ?? 0) + 1;
    }

    return PageContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(
              top: compact ? 20 : 24,
              bottom: compact ? 14 : 16,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    '媒体源',
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                ),
                const SizedBox(width: 12),
                SpringGlassButton(
                  label: '添加媒体源',
                  icon: Icons.add_rounded,
                  onPressed: () => _showEditor(),
                ),
              ],
            ),
          ),
          Expanded(
            child: sourcesAsync.when(
              loading: () => const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              ),
              error: (error, stackTrace) => AppErrorView(
                error: error,
                onRetry: () => ref.invalidate(sourcesProvider),
              ),
              data: (sources) {
                if (sources.isEmpty) {
                  return EmptyState(
                    icon: Icons.cloud_queue_rounded,
                    title: '还没有媒体源',
                    actionLabel: '添加媒体源',
                    onAction: () => _showEditor(),
                  );
                }
                return _buildGroupedList(
                  sources: sources,
                  trackCounts: counts,
                  videoCounts: videoCounts,
                  overlayInset: overlayInset,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupedList({
    required List<SourceConfig> sources,
    required Map<String, int> trackCounts,
    required Map<String, int> videoCounts,
    required double overlayInset,
  }) {
    final grouped = <SourceCategory, List<SourceConfig>>{};
    for (final source in sources) {
      grouped.putIfAbsent(source.kind.category, () => []).add(source);
    }

    final children = <Widget>[];
    for (final category in sourceCategoryOrder) {
      final items = grouped[category];
      if (items == null || items.isEmpty) continue;
      if (children.isNotEmpty) children.add(const SizedBox(height: 22));
      children.add(
        SectionHeader(title: category.title, subtitle: category.subtitle),
      );
      for (var index = 0; index < items.length; index++) {
        if (index > 0) children.add(const SizedBox(height: 12));
        final source = items[index];
        final staleCount =
            ref.watch(staleCountProvider(source.id)).value?.total ?? 0;
        children.add(
          _SourceCard(
            key: ValueKey('source-card-${source.id}'),
            source: source,
            trackCount: trackCounts[source.id] ?? 0,
            videoCount: videoCounts[source.id] ?? 0,
            staleCount: staleCount,
            onScanAll: () => _runScan(source, SourceScanMode.all),
            onScan: () => _runScan(source, SourceScanMode.audio),
            onScanVideo: () => _runScan(source, SourceScanMode.video),
            onVideoP0: () => context.push('/video-p0?source=${source.id}'),
            onCleanupStale: () => _cleanupStale(source),
            onEdit: () => _showEditor(source: source),
            onRemove: () => _remove(source),
          ),
        );
      }
    }
    children.add(const SizedBox(height: 22));
    children.add(const _SourceNote());

    return ListView(
      padding: EdgeInsets.only(top: 4, bottom: 32 + overlayInset),
      children: children,
    );
  }

  Future<void> _showEditor({SourceConfig? source}) async {
    final saved = await showAdaptivePanel<bool>(
      context: context,
      dismissible: false,
      builder: (_) => SourceEditorPanel(source: source),
    );
    if (saved != true || !mounted) return;
    context.showToast(source == null ? '媒体源已添加' : '已保存 ${source.label}');
  }

  Future<void> _runScan(SourceConfig source, SourceScanMode mode) async {
    await runSourceScan(
      context: context,
      ref: ref,
      source: source,
      mode: mode,
    );
    // A scan that saw nothing leaves the rows in place but moves the scan
    // marker, so "已消失" counts change without any track/video row changing.
    if (mounted) ref.invalidate(staleCountProvider);
  }

  /// Manual fallback for a source that was legitimately emptied: the scan
  /// itself never deletes on a 0-entry result, so the user confirms here.
  Future<void> _cleanupStale(SourceConfig source) async {
    final cleanup = ref.read(libraryCleanupServiceProvider);
    final StaleEntryCount count;
    try {
      count = await cleanup.countStale(source.id);
    } catch (error) {
      if (!mounted) return;
      context.showToast(
        '读取已消失条目失败',
        detail: error.toString().replaceFirst('Exception: ', ''),
      );
      return;
    }
    if (!mounted) return;
    if (count.total == 0) {
      context.showToast('没有已消失的条目');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = context.appColors;
        return GlassDialog(
          title: '清理已消失的条目',
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: colors.danger),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text('清理 ${count.total} 条'),
            ),
          ],
          child: Text(
            '${source.label} 里有 ${count.total} 条记录在源中已经找不到了，'
            '清掉后它们不会再出现在曲库和续播里。收藏会保留。',
          ),
        );
      },
    );
    if (confirmed != true || !mounted) return;

    try {
      final removed = await cleanup.cleanupStale(source.id);
      if (!mounted) return;
      ref.invalidate(staleCountProvider);
      context.showToast(
        '已清理 ${removed.total} 条',
        detail: '已消失的条目已从索引中移除',
      );
    } catch (error) {
      if (!mounted) return;
      context.showToast(
        '清理失败',
        detail: error.toString().replaceFirst('Exception: ', ''),
      );
    }
  }

  Future<void> _remove(SourceConfig source) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return GlassDialog(
          title: '移除 ${source.label}？',
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('移除'),
            ),
          ],
          child: const Text('会删除本地索引和保存的凭据，不会删除源里的文件。'),
        );
      },
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(sourceControllerProvider.notifier).remove(source.id);
      if (!mounted) return;
      context.showToast('已移除 ${source.label}');
    } catch (error) {
      if (!mounted) return;
      context.showErrorToast(
        error,
        sourceId: source.id,
        onRetry: () => _remove(source),
      );
    }
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    super.key,
    required this.source,
    required this.trackCount,
    required this.videoCount,
    required this.staleCount,
    required this.onScanAll,
    required this.onScan,
    required this.onScanVideo,
    required this.onVideoP0,
    required this.onCleanupStale,
    required this.onEdit,
    required this.onRemove,
  });

  final SourceConfig source;
  final int trackCount;
  final int videoCount;
  final int staleCount;
  final VoidCallback onScanAll;
  final VoidCallback onScan;
  final VoidCallback onScanVideo;
  final VoidCallback onVideoP0;
  final VoidCallback onCleanupStale;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final kind = source.kind;
    final isDemo = source.isDemo;
    final accent = kind.accentColor(colors);
    final stats =
        '曲库 $trackCount 首 · 视频 $videoCount 个 · 根目录 ${source.rootPath}';

    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(kind.icon, color: accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sourceKindSubtitle(source),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: colors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusChip(
                label: isDemo ? '内置' : kind.shortName,
                color: isDemo ? colors.muted : accent,
              ),
              const SizedBox(width: 4),
              SpringMenuButton(
                tooltip: '媒体源操作',
                icon: Icons.more_horiz_rounded,
                surface: false,
                buttonSize: 32,
                items: [
                  if (!isDemo)
                    SpringMenuItem(
                      icon: Icons.library_music_outlined,
                      label: '扫描音频',
                      onTap: onScan,
                      dividerAfter: true,
                    ),
                  if (!isDemo)
                    SpringMenuItem(
                      icon: Icons.video_library_outlined,
                      label: '扫描视频',
                      onTap: onScanVideo,
                      dividerAfter: true,
                    ),
                  if (!isDemo)
                    SpringMenuItem(
                      icon: Icons.movie_outlined,
                      label: '浏览原始目录（P0）',
                      onTap: onVideoP0,
                      dividerAfter: true,
                    ),
                  if (!isDemo)
                    SpringMenuItem(
                      icon: Icons.auto_delete_outlined,
                      label: '清理已消失条目',
                      onTap: onCleanupStale,
                      enabled: staleCount > 0,
                      dividerAfter: true,
                    ),
                  if (!isDemo)
                    SpringMenuItem(
                      icon: Icons.edit_outlined,
                      label: '编辑媒体源',
                      onTap: onEdit,
                      dividerAfter: true,
                    ),
                  SpringMenuItem(
                    icon: Icons.delete_outline_rounded,
                    label: '移除媒体源',
                    onTap: onRemove,
                  ),
                ],
              ),
            ],
          ),
          if (!isDemo) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(_locationIcon(kind), size: 14, color: colors.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Tooltip(
                    message: sourceLocationLabel(source),
                    child: Text(
                      sourceLocationLabel(source),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: colors.muted),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.schedule_rounded,
                  size: 12,
                  color: colors.muted.withValues(alpha: 0.8),
                ),
                const SizedBox(width: 4),
                Text(
                  _lastConnectedLabel(source.lastConnectedAt),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: colors.muted.withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: stats,
                  child: Row(
                    children: [
                      Icon(
                        Icons.folder_outlined,
                        size: 13,
                        color: colors.muted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          stats,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: colors.muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              if (!isDemo)
                FilledButton.icon(
                  style: formSoftButtonStyle(context, dense: true),
                  onPressed: onScanAll,
                  icon: const Icon(Icons.manage_search_rounded, size: 17),
                  label: const Text('扫描全部'),
                )
              else
                Text(
                  '内置演示数据',
                  style: TextStyle(fontSize: 11, color: colors.muted),
                ),
            ],
          ),
        ],
      ),
    );
  }

  IconData _locationIcon(SourceKind kind) => switch (kind) {
    SourceKind.webdav => Icons.link_rounded,
    SourceKind.smb => Icons.lan_outlined,
    SourceKind.local => Icons.folder_outlined,
    SourceKind.demo => Icons.auto_awesome_rounded,
  };

  String _lastConnectedLabel(DateTime? time) {
    if (time == null) return '尚未连接';
    return '${formatRelativeTime(time)}连接';
  }
}

class _SourceNote extends StatelessWidget {
  const _SourceNote();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 15, color: colors.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '支持 WebDAV、SMB / CIFS 与本地目录；不同类型的媒体源共用同一套曲库、视频库和播放器。'
              '密码保存在系统钥匙串；扫描只建立索引，不会移动或修改源文件。',
              style: TextStyle(
                fontSize: 10.5,
                height: 1.6,
                color: colors.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
