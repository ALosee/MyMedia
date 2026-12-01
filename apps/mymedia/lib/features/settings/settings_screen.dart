import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../domain/media.dart';
import '../../domain/source_config.dart';
import '../../domain/track.dart';
import '../../ui/glass.dart';
import '../../ui/overlay_inset.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../player/player_controller.dart';
import 'theme_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final themeMode =
        ref.watch(themeModeControllerProvider).value ?? ThemeMode.dark;
    final glassMode =
        ref.watch(glassModeControllerProvider).value ??
        LiquidGlassMode.standard;
    final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
    final sources = ref.watch(sourcesProvider).value ?? const <SourceConfig>[];
    final tmdbToken = ref.watch(tmdbTokenProvider);
    final tmdbConfigured = (tmdbToken.value ?? '').trim().isNotEmpty;
    final player = ref.watch(playerControllerProvider);
    final openListCount = sources
        .where((source) => source.kind == SourceKind.openList)
        .length;
    final platform = _platformName();
    final backgroundReady =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;

    return PageContainer(
      maxWidth: 1000,
      child: ListView(
        padding: EdgeInsets.only(
          top: 24,
          bottom: 40 + AppOverlayInset.of(context),
        ),
        children: [
          Text('设置', style: Theme.of(context).textTheme.displaySmall),
          const SizedBox(height: 26),
          const SectionHeader(title: '外观'),
          _SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '主题',
                  style: TextStyle(fontSize: 11.5, color: colors.muted),
                ),
                const SizedBox(height: 10),
                _ThemeModeChooser(
                  value: themeMode,
                  onChanged: (mode) {
                    ref
                        .read(themeModeControllerProvider.notifier)
                        .setMode(mode);
                  },
                ),
                const SizedBox(height: 18),
                Divider(height: 1, color: colors.divider),
                const SizedBox(height: 14),
                Text(
                  '液态玻璃',
                  style: TextStyle(fontSize: 11.5, color: colors.muted),
                ),
                const SizedBox(height: 10),
                _GlassModeChooser(
                  value: glassMode,
                  onChanged: (mode) {
                    ref
                        .read(glassModeControllerProvider.notifier)
                        .setMode(mode);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 26),
          const SectionHeader(title: '播放'),
          _SettingsCard(
            child: Column(
              children: [
                _InfoTile(
                  icon: Icons.graphic_eq_rounded,
                  title: '音频引擎',
                  subtitle: _engineDescription(),
                ),
                const Divider(height: 1),
                _InfoTile(
                  icon: Icons.play_circle_outline_rounded,
                  title: '当前播放',
                  subtitle: player.currentTrack == null
                      ? '等待播放'
                      : '${player.currentTrack!.displayTitle} · ${player.currentTrack!.displayArtist}',
                ),
                const Divider(height: 1),
                _InfoTile(
                  icon: Icons.headphones_rounded,
                  title: '后台媒体控制',
                  subtitle: backgroundReady
                      ? _backgroundControlDescription()
                      : '桌面端 MPRIS / SMTC 待 M1 接入',
                  ok: backgroundReady,
                ),
              ],
            ),
          ),
          const SizedBox(height: 26),
          const SectionHeader(title: '视频'),
          _SettingsCard(
            child: _InfoTile(
              icon: Icons.movie_filter_outlined,
              title: 'TMDB 刮削',
              subtitle: tmdbToken.when(
                data: (token) => (token ?? '').trim().isEmpty
                    ? '未配置 · 扫描视频后只做本地分类'
                    : '已配置 · 扫描视频时获取海报和简介',
                loading: () => '读取中…',
                error: (_, _) => '读取失败',
              ),
              onTap: () => _showTmdbDialog(context, tmdbConfigured),
            ),
          ),
          const SizedBox(height: 26),
          const SectionHeader(title: '曲库'),
          _SettingsCard(
            child: Column(
              children: [
                _InfoTile(
                  icon: Icons.music_note_rounded,
                  title: '曲目',
                  subtitle: '${tracks.length} 首 · drift / SQLite',
                ),
                const Divider(height: 1),
                _InfoTile(
                  icon: Icons.cloud_queue_rounded,
                  title: '媒体源',
                  subtitle: '${sources.length} 个 · OpenList $openListCount 个',
                  onTap: () => context.go('/sources'),
                ),
                const Divider(height: 1),
                const _InfoTile(
                  icon: Icons.tune_rounded,
                  title: '元数据',
                  subtitle: '首次播放时自动读取标题、封面与时长',
                ),
              ],
            ),
          ),
          const SizedBox(height: 26),
          const SectionHeader(title: 'M0 验证状态'),
          SurfaceCard(
            child: Column(
              children: [
                _StatusRow(title: '四端工程', subtitle: platform, ok: true),
                const SizedBox(height: 14),
                _StatusRow(
                  title: '本地曲库',
                  subtitle: '${tracks.length} 首 · SQLite 索引',
                  ok: tracks.isNotEmpty,
                ),
                const SizedBox(height: 14),
                _StatusRow(
                  title: 'OpenList 源',
                  subtitle: openListCount == 0
                      ? '未配置，去媒体源页添加'
                      : '$openListCount 个已配置',
                  ok: openListCount > 0,
                ),
                const SizedBox(height: 14),
                _StatusRow(
                  title: '音频播放',
                  subtitle: player.hasTrack
                      ? '已加载 ${player.currentTrack!.displayTitle}'
                      : '等待播放',
                  ok: player.hasTrack,
                ),
                const SizedBox(height: 14),
                _StatusRow(
                  title: '元数据解析',
                  subtitle: 'MP3 / FLAC / OGG / Opus · HTTP Range',
                  ok: true,
                ),
                const SizedBox(height: 14),
                _StatusRow(
                  title: '后台会话',
                  subtitle: backgroundReady
                      ? 'Android / macOS 已接入'
                      : 'Windows / Linux 待 M1',
                  ok: backgroundReady,
                ),
              ],
            ),
          ),
          const SizedBox(height: 26),
          const SectionHeader(title: '关于'),
          _SettingsCard(
            child: Column(
              children: [
                _InfoTile(
                  icon: Icons.album_rounded,
                  title: 'MyMedia',
                  subtitle: 'M0 骨架 · 音乐优先 · 只接 OpenList',
                ),
                const Divider(height: 1),
                _InfoTile(
                  icon: Icons.description_outlined,
                  title: '执行方案',
                  subtitle: 'docs/MyMedia-音乐优先-MVP-v0.2.md',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _platformName() {
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.macOS => 'macOS',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.iOS => 'iOS',
      TargetPlatform.fuchsia => 'Fuchsia',
    };
  }

  String _backgroundControlDescription() {
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => '通知栏 / 锁屏媒体控制已启用',
      TargetPlatform.iOS => '锁屏 / 控制中心媒体控制已启用',
      TargetPlatform.macOS => 'Now Playing 媒体控制已启用',
      _ => '后台媒体控制已启用',
    };
  }

  String _engineDescription() {
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'just_audio · ExoPlayer',
      TargetPlatform.macOS => 'just_audio · AVPlayer',
      TargetPlatform.windows => 'just_audio · media_kit / libmpv',
      TargetPlatform.linux => 'just_audio · media_kit / libmpv',
      _ => 'just_audio',
    };
  }
}

class _ThemeModeChooser extends StatelessWidget {
  const _ThemeModeChooser({required this.value, required this.onChanged});

  final ThemeMode value;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _ThemeOption(
          label: '跟随系统',
          selected: value == ThemeMode.system,
          onTap: () => onChanged(ThemeMode.system),
          preview: const _SplitThemePreview(),
        ),
        _ThemeOption(
          label: '浅色',
          selected: value == ThemeMode.light,
          onTap: () => onChanged(ThemeMode.light),
          preview: const _ThemePreview(brightness: Brightness.light),
        ),
        _ThemeOption(
          label: '深色',
          selected: value == ThemeMode.dark,
          onTap: () => onChanged(ThemeMode.dark),
          preview: const _ThemePreview(brightness: Brightness.dark),
        ),
      ],
    );
  }
}

class _GlassModeChooser extends StatelessWidget {
  const _GlassModeChooser({required this.value, required this.onChanged});

  final LiquidGlassMode value;
  final ValueChanged<LiquidGlassMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final mode in LiquidGlassMode.values)
          _ThemeOption(
            label: switch (mode) {
              LiquidGlassMode.none => '无',
              LiquidGlassMode.standard => '标准',
              LiquidGlassMode.ultra => '极致',
            },
            selected: value == mode,
            onTap: () => onChanged(mode),
            preview: _GlassPreview(mode: mode),
          ),
      ],
    );
  }
}

class _GlassPreview extends StatelessWidget {
  const _GlassPreview({required this.mode});

  final LiquidGlassMode mode;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final glass = mode != LiquidGlassMode.none;
    final barColor = glass
        ? Colors.white.withValues(
            alpha: mode == LiquidGlassMode.ultra
                ? (dark ? 0.16 : 0.52)
                : (dark ? 0.24 : 0.66),
          )
        : colors.surfaceAlt;
    return Container(
      color: colors.background,
      child: Stack(
        children: [
          Positioned(
            left: 7,
            top: 7,
            width: 27,
            height: 27,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: colors.fallbackGradients[1],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
          ),
          Positioned(
            right: 7,
            top: 12,
            width: 38,
            height: 7,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.text.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          Positioned(
            left: 5,
            right: 5,
            bottom: 5,
            height: 14,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: Colors.white.withValues(
                    alpha: mode == LiquidGlassMode.ultra ? 0.34 : 0.16,
                  ),
                  width: 0.7,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (var i = 0; i < 4; i++)
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: i == 0
                            ? colors.accent
                            : colors.muted.withValues(alpha: 0.7),
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.preview,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget preview;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 88,
            height: 54,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? colors.accent : colors.divider,
                width: selected ? 1.6 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: preview,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? colors.text : colors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemePreview extends StatelessWidget {
  const _ThemePreview({required this.brightness});

  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    final dark = brightness == Brightness.dark;
    final background = dark ? const Color(0xFF0D0E10) : const Color(0xFFF2F3F5);
    final sidebar = dark ? const Color(0xFF16171A) : const Color(0xFFFFFFFF);
    final card = dark ? const Color(0xFF1E2024) : const Color(0xFFFFFFFF);
    final border = dark ? const Color(0xFF272A2F) : const Color(0xFFE4E6EA);
    final accent = dark ? const Color(0xFFFF8A3C) : const Color(0xFFF97316);
    final line = dark ? const Color(0xFF4A4F58) : const Color(0xFFB8BDC5);

    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox(
        width: 140,
        height: 70,
        child: Row(
          children: [
            Container(
              width: 22,
              color: sidebar,
              padding: const EdgeInsets.all(6),
              child: Column(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(width: 10, height: 2, color: line),
                  const SizedBox(height: 4),
                  Container(width: 10, height: 2, color: line),
                ],
              ),
            ),
            Expanded(
              child: Container(
                color: background,
                padding: const EdgeInsets.all(7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 30,
                          height: 3,
                          decoration: BoxDecoration(
                            color: line,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const Spacer(),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: card,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Container(
                                height: 12,
                                decoration: BoxDecoration(
                                  color: border,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Container(
                              width: 14,
                              height: 12,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(3),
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
          ],
        ),
      ),
    );
  }
}

class _SplitThemePreview extends StatelessWidget {
  const _SplitThemePreview();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        Expanded(child: _ThemePreview(brightness: Brightness.light)),
        Expanded(child: _ThemePreview(brightness: Brightness.dark)),
      ],
    );
  }
}

Future<void> _showTmdbDialog(BuildContext context, bool hasToken) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _TmdbTokenDialog(hasToken: hasToken),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('TMDB 配置已更新')));
  }
}

class _TmdbTokenDialog extends ConsumerStatefulWidget {
  const _TmdbTokenDialog({required this.hasToken});

  final bool hasToken;

  @override
  ConsumerState<_TmdbTokenDialog> createState() => _TmdbTokenDialogState();
}

class _TmdbTokenDialogState extends ConsumerState<_TmdbTokenDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final token = _controller.text.trim();
    if (token.isEmpty) return;
    setState(() => _saving = true);
    try {
      await ref.read(secureTokenStoreProvider).saveTmdbToken(token);
      ref.invalidate(tmdbTokenProvider);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '保存失败：${error.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    }
  }

  Future<void> _clear() async {
    setState(() => _saving = true);
    try {
      await ref.read(secureTokenStoreProvider).deleteTmdbToken();
      ref.invalidate(tmdbTokenProvider);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '清除失败：${error.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return GlassDialog(
      title: 'TMDB 刮削',
      actions: [
        if (widget.hasToken)
          TextButton(
            onPressed: _saving ? null : _clear,
            child: const Text('清除'),
          ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('保存'),
        ),
      ],
      child: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '填入 TMDB v3 API Key 或 v4 Read Access Token。Token 只保存在系统钥匙串；扫描视频时用于查询海报、简介和本地化标题。',
              style: TextStyle(fontSize: 12, height: 1.55, color: colors.muted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _controller,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                labelText: 'API Key / Read Access Token',
                hintText: widget.hasToken ? '已保存；输入新值可替换' : '粘贴 TMDB API Key',
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '获取方式：TMDB → Settings → API',
              style: TextStyle(fontSize: 10.5, color: colors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: child,
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.ok,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool? ok;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ListTile(
      onTap: onTap,
      hoverColor: Colors.transparent,
      contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      leading: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: colors.surfaceAlt,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(icon, size: 16, color: colors.muted),
      ),
      title: Text(title, style: const TextStyle(fontSize: 13.5)),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11.5, color: colors.muted),
      ),
      trailing: ok == null
          ? (onTap == null
                ? null
                : Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: colors.muted,
                  ))
          : StatusChip(
              label: ok! ? '就绪' : '待接入',
              color: ok! ? colors.success : colors.muted,
            ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.title,
    required this.subtitle,
    required this.ok,
  });

  final String title;
  final String subtitle;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final color = ok ? colors.success : colors.muted;
    return Row(
      children: [
        Icon(
          ok
              ? Icons.check_circle_rounded
              : Icons.radio_button_unchecked_rounded,
          color: color,
          size: 17,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: colors.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
