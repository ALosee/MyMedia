import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/app_error.dart';
import '../../data/sources/webdav_client.dart';
import '../../domain/media.dart';
import '../../domain/source_config.dart';
import '../../ui/adaptive_panel.dart';
import '../../ui/form_buttons.dart';
import '../../ui/theme.dart';
import '../../ui/toast.dart';
import 'source_controller.dart';
import 'source_type_ui.dart';

/// The add/edit source flow. Opens inside [showAdaptivePanel]: on phones it
/// is a bottom sheet, on desktop a right-side drawer.
class SourceEditorPanel extends ConsumerStatefulWidget {
  const SourceEditorPanel({super.key, this.source});

  final SourceConfig? source;

  @override
  ConsumerState<SourceEditorPanel> createState() => _SourceEditorPanelState();
}

class _SourceEditorPanelState extends ConsumerState<SourceEditorPanel> {
  SourceKind? _kind;

  @override
  void initState() {
    super.initState();
    _kind = widget.source?.kind;
  }

  @override
  Widget build(BuildContext context) {
    final kind = _kind;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final offset = Tween(
          begin: const Offset(0.04, 0),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: offset, child: child),
        );
      },
      child: kind == null
          ? _TypePicker(
              key: const ValueKey('source-type-picker'),
              onPicked: (picked) => setState(() => _kind = picked),
            )
          : _SourceFormPanel(
              key: ValueKey('source-form-${kind.name}'),
              kind: kind,
              source: widget.source,
              onBack: widget.source == null
                  ? () => setState(() => _kind = null)
                  : null,
            ),
    );
  }
}

class _TypePicker extends StatelessWidget {
  const _TypePicker({super.key, required this.onPicked});

  final ValueChanged<SourceKind> onPicked;

  @override
  Widget build(BuildContext context) {
    const kinds = [SourceKind.webdav, SourceKind.smb, SourceKind.local];
    final desktop = MediaQuery.sizeOf(context).width >= adaptivePanelBreakpoint;
    final horizontal = desktop ? 22.0 : 18.0;
    return AdaptivePanelShell(
      title: '添加媒体源',
      onClose: () => Navigator.of(context).pop(),
      body: ListView(
        padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 16),
        children: [
          for (final kind in kinds) ...[
            _SourceTypeCard(kind: kind, onTap: () => onPicked(kind)),
            const SizedBox(height: 12),
          ],
        ],
      ),
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: formSecondaryButtonStyle(context, expand: true),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ),
    );
  }
}

class _SourceTypeCard extends StatefulWidget {
  const _SourceTypeCard({required this.kind, required this.onTap});

  final SourceKind kind;
  final VoidCallback onTap;

  @override
  State<_SourceTypeCard> createState() => _SourceTypeCardState();
}

class _SourceTypeCardState extends State<_SourceTypeCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final kind = widget.kind;
    final accent = kind.accentColor(colors);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(14),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          focusColor: accent.withValues(alpha: 0.06),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _hovered
                  ? colors.surfaceAlt.withValues(alpha: 0.92)
                  : colors.surfaceAlt.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(kind.icon, size: 20, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    kind.displayName,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: _hovered ? colors.text : colors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceFormPanel extends ConsumerStatefulWidget {
  const _SourceFormPanel({
    super.key,
    required this.kind,
    required this.source,
    required this.onBack,
  });

  final SourceKind kind;
  final SourceConfig? source;
  final VoidCallback? onBack;

  @override
  ConsumerState<_SourceFormPanel> createState() => _SourceFormPanelState();
}

class _SourceFormPanelState extends ConsumerState<_SourceFormPanel> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelController;
  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  late final TextEditingController _davPathController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _domainController;
  late final TextEditingController _shareController;
  late final TextEditingController _localPathController;
  late final TextEditingController _rootController;
  late final TextEditingController _videoRootController;

  late String _scheme;
  bool _insecureTls = false;
  bool _obscurePassword = true;
  bool _saving = false;
  bool _loadingShares = false;
  List<String> _shares = const [];
  String? _shareError;
  AppErrorInfo? _shareFailure;
  String? _error;
  AppErrorInfo? _failure;

  SourceKind get _kind => widget.kind;
  bool get _editing => widget.source != null;

  @override
  void initState() {
    super.initState();
    final source = widget.source;
    final kind = widget.kind;

    String label = source?.label ?? kind.defaultLabel;
    String host = '';
    String port = '';
    String davPath = '';
    String scheme = WebDavAddress.httpScheme;
    String username = '';
    String share = '';
    String domain = '';
    String localPath = '';
    var insecureTls = false;

    if (source != null) {
      switch (kind) {
        case SourceKind.webdav:
          final address = WebDavAddress.fromBaseUrl(source.baseUrl);
          scheme = address.scheme;
          host = address.host;
          port = address.portText;
          davPath = address.path;
          username = source.username ?? '';
          insecureTls = source.insecureTls;
        case SourceKind.smb:
          host = source.baseUrl ?? '';
          share = source.share;
          domain = source.smbDomain;
          username = source.username ?? '';
        case SourceKind.local:
          localPath = source.localPath;
        case SourceKind.demo:
          break;
      }
    }

    _scheme = scheme;
    _insecureTls = insecureTls;
    _labelController = TextEditingController(text: label);
    _hostController = TextEditingController(text: host);
    _portController = TextEditingController(text: port);
    _davPathController = TextEditingController(text: davPath);
    _usernameController = TextEditingController(text: username);
    _passwordController = TextEditingController();
    _domainController = TextEditingController(text: domain);
    _shareController = TextEditingController(text: share);
    _localPathController = TextEditingController(text: localPath);
    _rootController = TextEditingController(text: source?.rootPath ?? '/');
    _videoRootController = TextEditingController(
      text: source?.videoRootPath ?? '/',
    );
  }

  @override
  void dispose() {
    _labelController.dispose();
    _hostController.dispose();
    _portController.dispose();
    _davPathController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _domainController.dispose();
    _shareController.dispose();
    _localPathController.dispose();
    _rootController.dispose();
    _videoRootController.dispose();
    super.dispose();
  }

  WebDavAddress get _webDavAddress => WebDavAddress.fromFields(
    scheme: _scheme,
    host: _hostController.text,
    port: _portController.text,
    path: _davPathController.text,
  );

  bool get _connectionChanged {
    final source = widget.source;
    if (source == null) return true;
    return !source.sameConnection(_buildCandidateConfig());
  }

  SourceConfig _buildCandidateConfig() {
    final kind = _kind;
    String? baseUrl;
    String? username;
    var options = const <String, String>{};
    switch (kind) {
      case SourceKind.webdav:
        baseUrl = _webDavAddress.toBaseUrl();
        username = _usernameController.text.trim();
        options = {if (_insecureTls) SourceOptionKeys.insecureTls: 'true'};
      case SourceKind.smb:
        baseUrl = _hostController.text.trim();
        final user = _usernameController.text.trim();
        username = user.isEmpty ? null : user;
        final share = _shareController.text.trim();
        final domain = _domainController.text.trim();
        options = {
          SourceOptionKeys.smbShare: share,
          if (domain.isNotEmpty) SourceOptionKeys.smbDomain: domain,
        };
      case SourceKind.local:
        baseUrl = _localPathController.text.trim();
      case SourceKind.demo:
        break;
    }
    return SourceConfig(
      id: widget.source?.id ?? 'draft',
      kind: kind,
      label: _labelController.text.trim(),
      baseUrl: baseUrl,
      username: username,
      rootPath: normalizeSourcePath(_rootController.text),
      videoRootPath: normalizeSourcePath(_videoRootController.text),
      options: options,
    );
  }

  SourceDraft _buildDraft() {
    final kind = _kind;
    final rawLabel = _labelController.text.trim();
    switch (kind) {
      case SourceKind.webdav:
        return SourceDraft(
          kind: kind,
          label: rawLabel.isEmpty ? kind.defaultLabel : rawLabel,
          baseUrl: _webDavAddress.toBaseUrl(),
          username: _usernameController.text.trim(),
          secret: _passwordController.text,
          rootPath: _rootController.text,
          videoRootPath: _videoRootController.text,
          options: {if (_insecureTls) SourceOptionKeys.insecureTls: 'true'},
        );
      case SourceKind.smb:
        final host = _hostController.text.trim();
        final share = _shareController.text.trim();
        final domain = _domainController.text.trim();
        final username = _usernameController.text.trim();
        final fallback = share.isNotEmpty
            ? share
            : host.isNotEmpty
            ? host
            : kind.defaultLabel;
        return SourceDraft(
          kind: kind,
          label: rawLabel.isEmpty ? fallback : rawLabel,
          baseUrl: host,
          username: username.isEmpty ? null : username,
          secret: _passwordController.text.isEmpty
              ? null
              : _passwordController.text,
          rootPath: _rootController.text,
          videoRootPath: _videoRootController.text,
          options: {
            SourceOptionKeys.smbShare: share,
            if (domain.isNotEmpty) SourceOptionKeys.smbDomain: domain,
          },
        );
      case SourceKind.local:
        final path = _localPathController.text.trim();
        final fallbackName = _lastSegment(path);
        return SourceDraft(
          kind: kind,
          label: rawLabel.isEmpty
              ? (fallbackName.isEmpty ? kind.defaultLabel : fallbackName)
              : rawLabel,
          baseUrl: path,
          rootPath: _rootController.text,
          videoRootPath: _videoRootController.text,
        );
      case SourceKind.demo:
        throw StateError('demo source is not editable');
    }
  }

  String _lastSegment(String path) {
    final parts = path
        .replaceAll('\\', '/')
        .split('/')
        .where((part) => part.trim().isNotEmpty)
        .toList();
    return parts.isEmpty ? '' : parts.last;
  }

  String get _headerTitle {
    final latin = _kind == SourceKind.webdav || _kind == SourceKind.smb;
    final verb = _editing ? '编辑' : '添加';
    return '$verb${latin ? ' ' : ''}${_kind.displayName}';
  }

  String get _saveLabel {
    if (_editing) return '保存修改';
    return _kind == SourceKind.local ? '添加并保存' : '连接并保存';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final desktop = MediaQuery.sizeOf(context).width >= adaptivePanelBreakpoint;
    final horizontal = desktop ? 22.0 : 18.0;
    return PopScope(
      canPop: !_saving,
      child: AdaptivePanelShell(
        title: _headerTitle,
        leading: widget.onBack == null
            ? null
            : IconButton(
                tooltip: '返回选择类型',
                onPressed: _saving ? null : widget.onBack,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 44,
                ),
                alignment: Alignment.centerLeft,
                iconSize: 20,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
        onClose: () => Navigator.of(context).pop(),
        closeEnabled: !_saving,
        body: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 16),
          child: Theme(
            data: Theme.of(context).copyWith(
              inputDecorationTheme: Theme.of(context).inputDecorationTheme
                  .copyWith(
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                  ),
            ),
            child: Form(
              key: _formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    controller: _labelController,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: '显示名称',
                      hintText: _defaultLabelHint,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ..._buildKindFields(colors),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Text(
                        '扫描范围',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                          color: colors.muted,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Divider(height: 1, color: colors.divider),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _rootController,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: _kind == SourceKind.local
                                ? '音乐子目录'
                                : '音乐根目录',
                            hintText: '/Music',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _videoRootController,
                          textInputAction: TextInputAction.done,
                          decoration: InputDecoration(
                            labelText: _kind == SourceKind.local
                                ? '视频子目录'
                                : '视频根目录',
                            hintText: '/Movies',
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_failure != null || _error != null) ...[
                    const SizedBox(height: 14),
                    _ErrorBanner(message: _error, failure: _failure),
                  ],
                ],
              ),
            ),
          ),
        ),
        footer: Row(
          children: [
            Expanded(
              child: FilledButton(
                style: formSecondaryButtonStyle(context, expand: true),
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: formPrimaryButtonStyle(context, expand: true),
                onPressed: _saving ? null : _submit,
                child: _saving
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.onAccent,
                        ),
                      )
                    : Text(_saveLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _defaultLabelHint => switch (_kind) {
    SourceKind.webdav => '例如：家里的 NAS',
    SourceKind.smb => '例如：客厅 NAS 共享',
    SourceKind.local => '例如：本机媒体库',
    SourceKind.demo => '',
  };

  List<Widget> _buildKindFields(AppColors colors) {
    switch (_kind) {
      case SourceKind.webdav:
        return [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 92,
                child: _SchemeSelect(
                  value: _scheme,
                  onChanged: (scheme) {
                    if (scheme == _scheme) return;
                    setState(() => _scheme = scheme);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _hostController,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'IP 或域名',
                    hintText: '192.168.1.10',
                  ),
                  validator: _validateHost,
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 84,
                child: TextFormField(
                  controller: _portController,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(5),
                  ],
                  decoration: InputDecoration(
                    labelText: '端口',
                    hintText: _scheme == WebDavAddress.httpsScheme
                        ? '443'
                        : '80',
                  ),
                  validator: _validatePort,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _davPathController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '路径前缀',
              hintText: '/dav',
            ),
            validator: _validateDavPath,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _usernameController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: '用户名'),
            validator: _validateUsername,
          ),
          const SizedBox(height: 12),
          _PasswordField(
            controller: _passwordController,
            obscure: _obscurePassword,
            onToggle: () =>
                setState(() => _obscurePassword = !_obscurePassword),
            hintText: _editing ? '留空则保持不变' : null,
            validator: _validatePassword,
          ),
          if (_scheme == WebDavAddress.httpsScheme) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '忽略证书错误',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '适用于自签名证书的 NAS 或自建服务',
                        style: TextStyle(fontSize: 10.5, color: colors.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Semantics(
                  label: '忽略证书错误',
                  child: Switch(
                    value: _insecureTls,
                    mouseCursor: SystemMouseCursors.click,
                    onChanged: (value) => setState(() => _insecureTls = value),
                  ),
                ),
              ],
            ),
          ],
        ];
      case SourceKind.smb:
        return [
          TextFormField(
            controller: _hostController,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '主机地址',
              hintText: '192.168.1.10 或 nas.local',
            ),
            validator: _validateHost,
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  controller: _shareController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '共享名',
                    hintText: 'Music',
                  ),
                  validator: _validateShare,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  style: formSoftButtonStyle(context, dense: true),
                  onPressed: _loadingShares || _saving ? null : _loadShares,
                  icon: _loadingShares
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.accent,
                          ),
                        )
                      : const Icon(Icons.lan_outlined, size: 17),
                  label: Text(_loadingShares ? '查询中' : '列出共享'),
                ),
              ),
            ],
          ),
          if (_shares.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final share in _shares)
                  _ShareChip(
                    label: share,
                    selected: share == _shareController.text.trim(),
                    onTap: () => setState(() => _shareController.text = share),
                  ),
              ],
            ),
          ],
          if (_shareFailure != null || _shareError != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _shareFailure == null
                        ? _shareError!
                        : '${_shareFailure!.title} · ${_shareFailure!.message}',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                if (_shareFailure != null)
                  TextButton(
                    onPressed: _loadingShares ? null : _loadShares,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 28),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('重试'),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: _usernameController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '用户名',
              hintText: '可留空（访客 / 匿名）',
            ),
          ),
          const SizedBox(height: 12),
          _PasswordField(
            controller: _passwordController,
            obscure: _obscurePassword,
            onToggle: () =>
                setState(() => _obscurePassword = !_obscurePassword),
            hintText: _editing ? '留空则保持不变' : '可留空',
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _domainController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '域（可选）',
              hintText: '例如 WORKGROUP',
            ),
          ),
        ];
      case SourceKind.local:
        return [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  controller: _localPathController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '媒体目录',
                    hintText: '选择或输入目录路径',
                  ),
                  validator: _validateLocalPath,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  style: formSoftButtonStyle(context, dense: true),
                  onPressed: _saving ? null : _pickLocalDirectory,
                  icon: const Icon(Icons.folder_open_rounded, size: 17),
                  label: const Text('浏览'),
                ),
              ),
            ],
          ),
        ];
      case SourceKind.demo:
        return const [];
    }
  }

  String? _validateHost(String? value) {
    final host = value?.trim() ?? '';
    if (host.isEmpty) return '请输入 IP 或域名';
    if (host.contains('://') ||
        host.contains('/') ||
        host.contains(':') ||
        host.contains(' ')) {
      return '只填 IP 或域名，不要带 http:// 或端口';
    }
    final uri = Uri.tryParse('http://$host');
    if (uri == null || uri.host.isEmpty) return '地址格式不正确';
    return null;
  }

  String? _validatePort(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final port = int.tryParse(text);
    if (port == null || port < 1 || port > 65535) return '端口无效';
    return null;
  }

  String? _validateDavPath(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    if (text.contains('?') || text.contains('#')) {
      return '路径前缀不要包含 ? 或 #';
    }
    if (text.replaceAll('\\', '/').split('/').any((part) => part == '..')) {
      return '路径前缀不能包含 ..';
    }
    return null;
  }

  String? _validateUsername(String? value) {
    if (_kind == SourceKind.webdav && (value == null || value.trim().isEmpty)) {
      return '请输入用户名';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    if (_kind != SourceKind.webdav) return null;
    final text = value ?? '';
    if (text.isNotEmpty) return null;
    if (!_editing) return '请输入密码';
    if (_connectionChanged) return '修改连接地址或用户名后需要重新输入密码';
    return null;
  }

  String? _validateShare(String? value) {
    if ((value?.trim() ?? '').isEmpty) return '请输入共享名';
    return null;
  }

  String? _validateLocalPath(String? value) {
    if ((value?.trim() ?? '').isEmpty) return '请选择或输入媒体目录';
    return null;
  }

  Future<void> _loadShares() async {
    final host = _hostController.text.trim();
    if (host.isEmpty) {
      setState(() {
        _shares = const [];
        _shareError = '请先填写主机地址';
      });
      return;
    }
    setState(() {
      _loadingShares = true;
      _shareError = null;
      _shareFailure = null;
    });
    try {
      final shares = await ref
          .read(sourceControllerProvider.notifier)
          .listSmbShares(
            host: host,
            username: _usernameController.text,
            password: _passwordController.text,
            domain: _domainController.text,
            sourceId: widget.source?.id,
          );
      if (!mounted) return;
      setState(() {
        _loadingShares = false;
        _shares = shares;
        _shareError = shares.isEmpty ? '这台服务器没有可用的磁盘共享' : null;
        if (shares.length == 1 && _shareController.text.trim().isEmpty) {
          _shareController.text = shares.first;
        }
      });
    } catch (error) {
      if (!mounted) return;
      final info = describeAppError(error);
      if (info.detail != null) {
        debugPrint('[MyMedia][error:${info.kind.name}] ${info.detail}');
      }
      setState(() {
        _loadingShares = false;
        _shares = const [];
        _shareFailure = info;
      });
    }
  }

  Future<void> _pickLocalDirectory() async {
    if (Platform.isAndroid || Platform.isIOS) {
      _showMessage('当前平台请手动输入应用可访问的目录路径');
      return;
    }
    try {
      final uri = await FilePicker.pickDirectory(dialogTitle: '选择媒体目录');
      if (!mounted || uri == null) return;
      if (uri.scheme == 'file') {
        final path = uri.toFilePath();
        setState(() {
          _localPathController.text = path;
          if (_labelController.text.trim() == _kind.defaultLabel ||
              _labelController.text.trim().isEmpty) {
            final name = _lastSegment(path);
            if (name.isNotEmpty) _labelController.text = name;
          }
        });
      } else {
        _showMessage('无法将所选位置转换为本地路径，请手动输入');
      }
    } catch (_) {
      if (mounted) _showMessage('无法打开目录选择器，请手动输入路径');
    }
  }

  void _showMessage(String message) {
    context.showToast(message);
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_kind == SourceKind.local && Platform.isAndroid) {
      final audio = await Permission.audio.request();
      final video = await Permission.videos.request();
      if (!audio.isGranted && !video.isGranted) {
        if (mounted) {
          setState(() {
            _error = '需要授予媒体读取权限，才能扫描本地目录';
            _failure = null;
          });
        }
        return;
      }
    }
    final draft = _buildDraft();
    final controller = ref.read(sourceControllerProvider.notifier);
    setState(() {
      _saving = true;
      _error = null;
      _failure = null;
    });
    try {
      final source = widget.source;
      if (source == null) {
        await controller.add(draft);
      } else {
        await controller.updateSource(source.id, draft);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final info = describeAppError(error);
      if (info.detail != null) {
        debugPrint('[MyMedia][error:${info.kind.name}] ${info.detail}');
      }
      setState(() {
        _saving = false;
        _failure = info;
      });
    }
  }
}

class _PasswordField extends StatelessWidget {
  const _PasswordField({
    required this.controller,
    required this.obscure,
    required this.onToggle,
    this.hintText,
    this.validator,
  });

  final TextEditingController controller;
  final bool obscure;
  final VoidCallback onToggle;
  final String? hintText;
  final String? Function(String?)? validator;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: '密码',
        hintText: hintText,
        suffixIcon: IconButton(
          tooltip: obscure ? '显示密码' : '隐藏密码',
          onPressed: onToggle,
          icon: Icon(
            obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            size: 18,
            color: colors.muted,
          ),
        ),
      ),
      validator: validator,
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({this.message, this.failure});

  final String? message;

  /// Fixed, plain-language copy for a thrown error (see `appErrorCopies`).
  final AppErrorInfo? failure;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    final title = failure?.title;
    final body = failure?.message ?? message ?? '';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: error.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 16, color: error),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      height: 1.4,
                      color: error,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  body,
                  style: TextStyle(fontSize: 12, height: 1.45, color: error),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ShareChip extends StatelessWidget {
  const _ShareChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: colors.text.withValues(alpha: 0.04),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? colors.accent.withValues(alpha: 0.16)
                : colors.surfaceAlt,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: selected
                  ? colors.accent.withValues(alpha: 0.55)
                  : colors.divider,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(Icons.check_rounded, size: 13, color: colors.accent),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? colors.accent : colors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SchemeSelect extends StatelessWidget {
  const _SchemeSelect({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  static const _schemes = [WebDavAddress.httpScheme, WebDavAddress.httpsScheme];

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return PopupMenuButton<String>(
      tooltip: '协议',
      onSelected: onChanged,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 4),
      padding: EdgeInsets.zero,
      borderRadius: BorderRadius.circular(12),
      color: colors.surfaceAlt,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      menuPadding: const EdgeInsets.all(6),
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints.tightFor(width: 136),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.divider),
      ),
      itemBuilder: (context) => [
        for (final scheme in _schemes)
          PopupMenuItem<String>(
            value: scheme,
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Text(
                  scheme,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: scheme == value ? colors.accent : colors.text,
                  ),
                ),
                const Spacer(),
                if (scheme == value)
                  Icon(Icons.check_rounded, size: 15, color: colors.accent),
              ],
            ),
          ),
      ],
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: InputDecorator(
          decoration: const InputDecoration(
            labelText: '协议',
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
          child: SizedBox(
            height: 24,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: colors.text),
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: colors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
