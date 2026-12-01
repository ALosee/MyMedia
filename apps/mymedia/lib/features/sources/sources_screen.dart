import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../data/demo_video_data.dart';
import '../../domain/scan.dart';
import '../../domain/source_config.dart';
import '../../domain/track.dart';
import '../../ui/glass.dart';
import '../../ui/overlay_inset.dart';
import '../../ui/spring_menu.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'openlist_source_dialog.dart';
import 'source_controller.dart';

class SourcesScreen extends ConsumerStatefulWidget {
  const SourcesScreen({super.key});

  @override
  ConsumerState<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends ConsumerState<SourcesScreen> {
  @override
  Widget build(BuildContext context) {
    final sourcesAsync = ref.watch(sourcesProvider);
    final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
    final overlayInset = AppOverlayInset.of(context);
    final counts = <String, int>{};
    for (final track in tracks) {
      counts[track.accountId] = (counts[track.accountId] ?? 0) + 1;
    }

    return PageContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(
              top: MediaQuery.sizeOf(context).width < 620 ? 20 : 24,
              bottom: MediaQuery.sizeOf(context).width < 620 ? 14 : 16,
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
                FilledButton.icon(
                  onPressed: () => _showSourceEditor(),
                  style: MediaQuery.sizeOf(context).width < 620
                      ? FilledButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 13),
                          textStyle: const TextStyle(fontSize: 13),
                        )
                      : null,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('添加 OpenList'),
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
              error: (error, stackTrace) => EmptyState(
                icon: Icons.cloud_off_rounded,
                title: '媒体源读取失败',
                message: error.toString(),
              ),
              data: (sources) {
                if (sources.isEmpty) {
                  return EmptyState(
                    icon: Icons.cloud_queue_rounded,
                    title: '还没有媒体源',
                    message: '添加一个 OpenList 实例，然后扫描音乐目录。',
                    actionLabel: '添加 OpenList',
                    onAction: () => _showSourceEditor(),
                  );
                }
                return ListView.separated(
                  padding: EdgeInsets.only(bottom: 32 + overlayInset),
                  itemCount: sources.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(height: 14),
                  itemBuilder: (context, index) {
                    if (index == sources.length) return const _SourceNote();
                    final source = sources[index];
                    return _SourceCard(
                      source: source,
                      trackCount: counts[source.id] ?? 0,
                      onScan: () => _scan(source),
                      onVideoP0: () =>
                          context.push('/video-p0?source=${source.id}'),
                      onEdit: () => _showSourceEditor(source: source),
                      onRemove: () => _remove(source),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showSourceEditor({SourceConfig? source}) {
    if (MediaQuery.sizeOf(context).width < 900) {
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: 0.42),
        builder: (_) => OpenListSourceSheet(source: source),
      );
      return;
    }
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OpenListSourceDialog(source: source),
    );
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
          child: const Text('会删除本地索引和登录 token，不会删除网盘里的文件。'),
        );
      },
    );
    if (confirmed != true) return;
    if (!mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(sourceControllerProvider.notifier).remove(source.id);
      messenger.showSnackBar(SnackBar(content: Text('已移除 ${source.label}')));
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '移除失败：${error.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    }
  }

  Future<void> _scan(SourceConfig source) async {
    final progress = ValueNotifier<ScanProgress?>(const ScanProgress());
    final dialogReady = Completer<BuildContext>();
    var cancelled = false;

    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          if (!dialogReady.isCompleted) {
            dialogReady.complete(dialogContext);
          }
          final colors = context.appColors;
          return PopScope(
            canPop: false,
            child: GlassDialog(
              title: '扫描 ${source.label}',
              actions: [
                TextButton(
                  onPressed: () {
                    cancelled = true;
                  },
                  child: const Text('取消'),
                ),
              ],
              child: SizedBox(
                width: 380,
                child: ValueListenableBuilder<ScanProgress?>(
                  valueListenable: progress,
                  builder: (context, value, child) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const LinearProgressIndicator(minHeight: 3),
                        const SizedBox(height: 16),
                        Text(
                          '目录 ${value?.directories ?? 0} · 文件 ${value?.files ?? 0} · 曲目 ${value?.tracks ?? 0}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          value?.currentPath ?? '准备中…',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: colors.muted),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '扫描在后台进行，可以取消；已写入的曲目会保留。',
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.5,
                            color: colors.muted,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );

    final dialogContext = await dialogReady.future;
    try {
      final result = await ref
          .read(libraryServiceProvider)
          .scan(
            source,
            onProgress: (value) => progress.value = value,
            isCancelled: () => cancelled,
          );
      if (!mounted) return;
      if (dialogContext.mounted) {
        Navigator.of(dialogContext).pop();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('扫描完成：${result.tracks} 首，${result.directories} 个目录'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      if (dialogContext.mounted) {
        Navigator.of(dialogContext).pop();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '扫描失败：${error.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    } finally {
      progress.dispose();
    }
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.source,
    required this.trackCount,
    required this.onScan,
    required this.onVideoP0,
    required this.onEdit,
    required this.onRemove,
  });

  final SourceConfig source;
  final int trackCount;
  final VoidCallback onScan;
  final VoidCallback onVideoP0;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isDemo = source.isDemo;
    final isDemoVideo = source.id == DemoVideoData.sourceId;
    final showsVideoP0 = !isDemo || isDemoVideo;

    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isDemo
                      ? colors.surfaceAlt
                      : colors.accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  isDemoVideo
                      ? Icons.movie_outlined
                      : isDemo
                      ? Icons.auto_awesome_rounded
                      : Icons.cloud_queue_rounded,
                  color: isDemo && !isDemoVideo ? colors.muted : colors.accent,
                  size: 19,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isDemoVideo
                          ? '内置演示视频 · 无需账号'
                          : isDemo
                          ? '内置演示 · 无需账号'
                          : 'OpenList · ${source.username ?? '已配置'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: colors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusChip(
                label: isDemo ? '内置' : '已配置',
                color: isDemo ? colors.muted : colors.success,
              ),
              const SizedBox(width: 8),
              SpringMenuButton(
                tooltip: '媒体源操作',
                icon: Icons.more_horiz_rounded,
                surface: false,
                buttonSize: 32,
                items: [
                  if (showsVideoP0)
                    SpringMenuItem(
                      icon: Icons.movie_outlined,
                      label: isDemoVideo ? '打开演示视频' : '视频 P0 测试',
                      onTap: onVideoP0,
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
                Icon(Icons.link_rounded, size: 14, color: colors.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    source.baseUrl ?? '未配置地址',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: colors.muted),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.folder_outlined, size: 13, color: colors.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isDemoVideo
                      ? '示例视频 · 12 秒 · 本地打包'
                      : '根目录 ${source.rootPath} · $trackCount 首',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: colors.muted),
                ),
              ),
              const SizedBox(width: 10),
              if (showsVideoP0)
                IconButton(
                  tooltip: isDemoVideo ? '打开演示视频' : '视频 P0 测试',
                  onPressed: onVideoP0,
                  icon: const Icon(Icons.movie_outlined, size: 20),
                ),
              if (!isDemo)
                FilledButton.tonalIcon(
                  onPressed: onScan,
                  icon: const Icon(Icons.manage_search_rounded, size: 18),
                  label: const Text('扫描曲库'),
                )
              else
                Text(
                  isDemoVideo ? '内置示例视频' : '内置演示数据',
                  style: TextStyle(fontSize: 11, color: colors.muted),
                ),
            ],
          ),
        ],
      ),
    );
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
              'M0 验证范围：OpenList 登录、列目录、raw_url、扫描曲库、流式播放。每家网盘的 App 内直连放到后续阶段。',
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
