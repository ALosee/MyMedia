import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/filename_parser.dart';
import '../../core/formatters.dart';
import '../../domain/media.dart';
import '../../domain/source_config.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'video_play_request.dart';

/// P0 diagnostic browser: lists real OpenList directories and opens one video
/// with the media_kit engine. It deliberately stays outside the app shell so
/// the player gets the full window.
class VideoP0BrowseScreen extends ConsumerStatefulWidget {
  const VideoP0BrowseScreen({super.key, required this.sourceId});

  final String sourceId;

  @override
  ConsumerState<VideoP0BrowseScreen> createState() =>
      _VideoP0BrowseScreenState();
}

class _VideoP0BrowseScreenState extends ConsumerState<VideoP0BrowseScreen> {
  final TextEditingController _pathController = TextEditingController(
    text: '/',
  );
  String _path = '/';
  List<MediaItem> _entries = const [];
  bool _loading = true;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load('/');
    });
  }

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sourcesAsync = ref.watch(sourcesProvider);
    final source = _findSource(sourcesAsync.value);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            PageTopBar(
              title: source == null ? '视频 P0' : '视频 P0 · ${source.label}',
              onBack: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/sources');
                }
              },
              actions: [
                IconButton(
                  tooltip: '刷新目录',
                  onPressed: _loading ? null : () => _load(_path),
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
              ],
            ),
            Expanded(
              child: PageContainer(
                maxWidth: 980,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 8),
                    _PathBar(
                      controller: _pathController,
                      onOpen: () => _load(_pathController.text),
                      onUp: _path == '/' ? null : () => _load(parentOf(_path)),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'P0 验证：直接浏览 OpenList 目录，点视频验证 raw_url、请求头、'
                      'seek、音轨/字幕轨。只显示文件夹和视频文件。',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.55,
                        color: context.appColors.muted,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Expanded(child: _buildBody()),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }

    final error = _error;
    if (error != null) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: '目录读取失败',
        message: error,
        actionLabel: '重试',
        onAction: () => _load(_path),
      );
    }

    if (_entries.isEmpty) {
      return EmptyState(
        icon: Icons.movie_filter_outlined,
        title: '这个目录没有视频',
        message: '当前路径：$_path。可以输入 /Movies、/Media 等目录继续浏览。',
      );
    }

    final files = _entries.where((entry) => !entry.isFolder).toList();
    final playlistIndexById = {
      for (var index = 0; index < files.length; index++) files[index].id: index,
    };
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: _entries.length,
        separatorBuilder: (_, _) =>
            const Divider(height: 1, indent: 60, endIndent: 12),
        itemBuilder: (context, index) {
          final entry = _entries[index];
          return _EntryTile(
            entry: entry,
            onTap: () {
              if (entry.isFolder) {
                _load(entry.path);
              } else {
                context.push(
                  '/video-player',
                  extra: VideoPlayRequest(
                    accountId: widget.sourceId,
                    item: entry,
                    diagnostics: true,
                    playlist: files,
                    playlistIndex: playlistIndexById[entry.id] ?? 0,
                  ),
                );
              }
            },
          );
        },
      ),
    );
  }

  SourceConfig? _findSource(List<SourceConfig>? sources) {
    if (sources == null) return null;
    for (final source in sources) {
      if (source.id == widget.sourceId) return source;
    }
    return null;
  }

  Future<void> _load(String input) async {
    final path = _normalizePath(input);
    final generation = ++_generation;
    _pathController.text = path;
    setState(() {
      _path = path;
      _loading = true;
      _error = null;
    });

    try {
      final source = await ref
          .read(sourceServiceProvider)
          .sourceFor(widget.sourceId);
      final entries = await source.list(path);
      if (!mounted || generation != _generation) return;

      final visible =
          entries.where((entry) => entry.isFolder || entry.isVideo).toList()
            ..sort((a, b) {
              if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
            });

      setState(() {
        _entries = visible;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  String _normalizePath(String input) {
    var value = input.trim().replaceAll('\\', '/');
    if (value.isEmpty) return '/';
    if (!value.startsWith('/')) value = '/$value';
    while (value.length > 1 && value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }
}

class _PathBar extends StatelessWidget {
  const _PathBar({
    required this.controller,
    required this.onOpen,
    required this.onUp,
  });

  final TextEditingController controller;
  final VoidCallback onOpen;
  final VoidCallback? onUp;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconButton(
          tooltip: '上一级',
          onPressed: onUp,
          icon: const Icon(Icons.arrow_upward_rounded, size: 20),
        ),
        const SizedBox(width: 2),
        Expanded(
          child: TextField(
            controller: controller,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => onOpen(),
            decoration: const InputDecoration(
              labelText: 'OpenList 目录',
              hintText: '/Movies',
              prefixIcon: Icon(Icons.folder_open_rounded, size: 19),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: onOpen,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          child: const Text('打开'),
        ),
      ],
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.onTap});

  final MediaItem entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final folder = entry.isFolder;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: colors.surfaceAlt.withValues(alpha: 0.65),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  folder ? Icons.folder_rounded : Icons.movie_outlined,
                  size: 18,
                  color: colors.accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      folder
                          ? '文件夹'
                          : '${formatBytes(entry.size)} · '
                                '${extensionOf(entry.name).toUpperCase()}',
                      style: TextStyle(fontSize: 10.5, color: colors.muted),
                    ),
                  ],
                ),
              ),
              Icon(
                folder
                    ? Icons.chevron_right_rounded
                    : Icons.play_circle_outline_rounded,
                size: 18,
                color: colors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
