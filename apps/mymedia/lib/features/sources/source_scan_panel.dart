import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/app_error.dart';
import '../../domain/scan.dart';
import '../../domain/source_config.dart';
import '../../domain/video.dart';
import '../../ui/adaptive_panel.dart';
import '../../ui/error_view.dart';
import '../../ui/form_buttons.dart';
import '../../ui/toast.dart';
import '../../ui/theme.dart';

enum SourceScanMode { all, audio, video }

class SourceScanStatus {
  const SourceScanStatus({
    this.stage = '准备中…',
    this.detail = '',
    this.path = '',
  });

  final String stage;
  final String detail;
  final String path;
}

class _ScanProgressPanel extends StatefulWidget {
  const _ScanProgressPanel({
    required this.source,
    required this.status,
    required this.onCancel,
  });

  final SourceConfig source;
  final ValueListenable<SourceScanStatus> status;
  final VoidCallback onCancel;

  @override
  State<_ScanProgressPanel> createState() => _ScanProgressPanelState();
}

class _ScanProgressPanelState extends State<_ScanProgressPanel> {
  bool _cancelling = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final desktop = MediaQuery.sizeOf(context).width >= adaptivePanelBreakpoint;
    final horizontal = desktop ? 22.0 : 18.0;
    return PopScope(
      canPop: false,
      child: AdaptivePanelShell(
        title: '扫描 ${widget.source.label}',
        body: Padding(
          padding: EdgeInsets.fromLTRB(horizontal, 18, horizontal, 18),
          child: ValueListenableBuilder<SourceScanStatus>(
            valueListenable: widget.status,
            builder: (context, value, child) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.manage_search_rounded,
                        size: 19,
                        color: colors.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          value.stage,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: const LinearProgressIndicator(minHeight: 4),
                  ),
                  if (value.detail.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      value.detail,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: colors.muted,
                      ),
                    ),
                  ],
                  if (value.path.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        value.path,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.45,
                          color: colors.muted,
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        footer: SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: formSecondaryButtonStyle(context, expand: true),
            onPressed: _cancelling
                ? null
                : () {
                    setState(() => _cancelling = true);
                    widget.onCancel();
                  },
            child: Text(_cancelling ? '正在取消…' : '取消扫描'),
          ),
        ),
      ),
    );
  }
}

/// Runs the chosen scan pipeline behind an adaptive progress panel (bottom
/// sheet on phones, right-side drawer on desktop).
Future<void> runSourceScan({
  required BuildContext context,
  required WidgetRef ref,
  required SourceConfig source,
  required SourceScanMode mode,
}) async {
  final status = ValueNotifier<SourceScanStatus>(
    SourceScanStatus(
      stage: switch (mode) {
        SourceScanMode.all => '准备扫描音频和视频…',
        SourceScanMode.audio => '准备扫描音频…',
        SourceScanMode.video => '准备扫描视频…',
      },
    ),
  );
  var cancelled = false;
  final panelReady = Completer<BuildContext>();

  final panelFuture = showAdaptivePanel<void>(
    context: context,
    dismissible: false,
    enableDrag: false,
    mobileHeight: 380,
    builder: (panelContext) {
      if (!panelReady.isCompleted) panelReady.complete(panelContext);
      return _ScanProgressPanel(
        source: source,
        status: status,
        onCancel: () => cancelled = true,
      );
    },
  );
  unawaited(panelFuture.whenComplete(status.dispose));

  final panelContext = await panelReady.future;
  void closePanel() {
    if (panelContext.mounted) Navigator.of(panelContext).pop();
  }

  try {
    ScanResult? audio;
    VideoScanResult? video;
    VideoScrapeResult? scrape;

    if (mode != SourceScanMode.video) {
      status.value = const SourceScanStatus(
        stage: '正在扫描音频',
        detail: '目录 0 · 文件 0 · 曲目 0',
      );
      audio = await ref
          .read(libraryServiceProvider)
          .scan(
            source,
            onProgress: (value) => status.value = SourceScanStatus(
              stage: '正在扫描音频',
              detail:
                  '目录 ${value.directories} · 文件 ${value.files} · 曲目 ${value.tracks}',
              path: value.currentPath,
            ),
            isCancelled: () => cancelled,
          );
      if (cancelled) {
        closePanel();
        if (context.mounted) context.showToast('扫描已取消');
        return;
      }
    }

    if (mode != SourceScanMode.audio) {
      status.value = const SourceScanStatus(
        stage: '正在扫描视频',
        detail: '目录 0 · 文件 0 · 视频 0',
      );
      video = await ref
          .read(videoLibraryServiceProvider)
          .scan(
            source,
            onProgress: (value) => status.value = SourceScanStatus(
              stage: '正在扫描视频',
              detail:
                  '目录 ${value.directories} · 文件 ${value.files} · 视频 ${value.videos}',
              path: value.currentPath ?? '',
            ),
            isCancelled: () => cancelled,
          );
      if (cancelled) {
        closePanel();
        if (context.mounted) context.showToast('扫描已取消');
        return;
      }

      try {
        scrape = await ref
            .read(videoMetadataServiceProvider)
            .scrapeSource(
              source.id,
              onProgress: (value) => status.value = SourceScanStatus(
                stage: '正在刮削元数据（TMDB）',
                detail: '已完成 ${value.metadataDone}/${value.metadataTotal}',
                path: value.currentPath ?? '',
              ),
              isCancelled: () => cancelled,
            );
      } catch (_) {
        // Indexing succeeded; scraping is best-effort.
      }
      if (cancelled) {
        closePanel();
        if (context.mounted) context.showToast('扫描已取消');
        return;
      }
    }

    if (!panelContext.mounted) return;
    closePanel();
    if (!context.mounted) return;

    final String title;
    final String summary;
    final needsTmdb =
        mode != SourceScanMode.audio && scrape != null && !scrape.configured;
    switch (mode) {
      case SourceScanMode.all:
        title = '扫描完成';
        summary =
            '音频 ${audio!.tracks} 首 · 视频 ${video!.videos} 个 · ${_scrapeSummary(scrape)}';
      case SourceScanMode.audio:
        title = '扫描完成';
        summary = '${audio!.tracks} 首 · ${audio.directories} 个目录';
      case SourceScanMode.video:
        title = '视频扫描完成';
        summary =
            '${video!.videos} 个视频 · ${video.directories} 个目录 · ${_scrapeSummary(scrape)}';
    }
    final router = needsTmdb ? GoRouter.of(context) : null;
    context.showToast(
      title,
      detail: summary,
      actionLabel: needsTmdb ? '配置 TMDB' : null,
      onAction: router == null ? null : () => router.go('/settings'),
      duration: const Duration(seconds: 5),
    );
  } catch (error) {
    closePanel();
    if (!context.mounted) return;
    context.showErrorToast(
      error,
      // A scan that fails in an unrecognised way still interrupted the scan.
      fallback: AppErrorKind.interrupted,
      sourceId: source.id,
      onRetry: () => runSourceScan(
        context: context,
        ref: ref,
        source: source,
        mode: mode,
      ),
      duration: const Duration(seconds: 5),
    );
  }
}

String _scrapeSummary(VideoScrapeResult? scrape) {
  return switch (scrape) {
    null => 'TMDB 刮削失败',
    VideoScrapeResult(configured: false) => '未配置 TMDB',
    VideoScrapeResult(:final scraped, :final total) =>
      'TMDB 刮削 $scraped/$total',
  };
}

