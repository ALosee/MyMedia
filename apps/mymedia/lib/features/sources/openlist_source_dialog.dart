import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/openlist_api.dart';
import '../../domain/source_config.dart';
import '../../ui/glass.dart';
import '../../ui/theme.dart';
import 'source_controller.dart';

class OpenListSourceDialog extends StatelessWidget {
  const OpenListSourceDialog({super.key, this.source});

  final SourceConfig? source;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final height = math.min(600.0, MediaQuery.sizeOf(context).height - 160);
    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: SizedBox(
          width: 460,
          height: math.max(360, height),
          child: GlassBackground(
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      Text(
                        source == null ? '添加 OpenList' : '编辑 OpenList',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: colors.text,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: '取消',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: OpenListSourceForm(source: source, sheet: false),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class OpenListSourceSheet extends StatelessWidget {
  const OpenListSourceSheet({super.key, this.source});

  final SourceConfig? source;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final media = MediaQuery.of(context);
    final height = (media.size.height - media.viewInsets.bottom - 24).clamp(
      360.0,
      640.0,
    );
    final mode = GlassScope.of(context);
    final tint = switch (mode) {
      LiquidGlassMode.none => null,
      LiquidGlassMode.standard => colors.surface.withValues(
        alpha: Theme.of(context).brightness == Brightness.dark ? 0.84 : 0.88,
      ),
      LiquidGlassMode.ultra => colors.surface.withValues(
        alpha: Theme.of(context).brightness == Brightness.dark ? 0.74 : 0.8,
      ),
    };
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 30,
              offset: const Offset(0, -8),
            ),
          ],
        ),
        child: GlassBackground(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          color: tint,
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 8, 6),
                  child: Row(
                    children: [
                      Text(
                        source == null ? '添加 OpenList' : '编辑 OpenList',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: colors.text,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: '取消',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.divider),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                    child: OpenListSourceForm(source: source, sheet: true),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class OpenListSourceForm extends ConsumerStatefulWidget {
  const OpenListSourceForm({super.key, this.source, required this.sheet});

  final SourceConfig? source;
  final bool sheet;

  @override
  ConsumerState<OpenListSourceForm> createState() => _OpenListSourceFormState();
}

class _OpenListSourceFormState extends ConsumerState<OpenListSourceForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelController;
  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _otpController;
  late final TextEditingController _rootController;
  late final TextEditingController _videoRootController;

  String _scheme = OpenListAddress.httpScheme;
  bool _loading = false;
  String? _error;

  bool get _editing => widget.source != null;

  @override
  void initState() {
    super.initState();
    final source = widget.source;
    final address = OpenListAddress.fromBaseUrl(source?.baseUrl);
    _scheme = address.scheme;
    _labelController = TextEditingController(
      text: source?.label ?? '我的 OpenList',
    );
    _hostController = TextEditingController(text: address.host);
    _portController = TextEditingController(text: address.portText);
    _usernameController = TextEditingController(text: source?.username ?? '');
    _passwordController = TextEditingController();
    _otpController = TextEditingController();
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
    _usernameController.dispose();
    _passwordController.dispose();
    _otpController.dispose();
    _rootController.dispose();
    _videoRootController.dispose();
    super.dispose();
  }

  OpenListAddress get _currentAddress => OpenListAddress.fromFields(
    scheme: _scheme,
    host: _hostController.text,
    port: _portController.text,
  );

  bool get _connectionChanged {
    final source = widget.source;
    if (source == null) return true;
    return !_currentAddress.sameEndpoint(
          OpenListAddress.fromBaseUrl(source.baseUrl),
        ) ||
        _usernameController.text.trim() != (source.username ?? '');
  }

  String get _portHint =>
      _scheme == OpenListAddress.httpsScheme ? '443' : '5244';

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Form(
              key: _formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '只连接你自建的 OpenList。App 不做百度/联通直连，网盘能力由 OpenList 驱动提供。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: colors.muted,
                    ),
                  ),
                  const SizedBox(height: 18),
                  TextFormField(
                    controller: _labelController,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: '显示名称',
                      hintText: '例如：家里的 NAS',
                    ),
                  ),
                  const SizedBox(height: 12),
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
                            hintText: _portHint,
                          ),
                          validator: _validatePort,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '端口可留空：http 使用 5244，https 使用 443。',
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.5,
                      color: colors.muted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _usernameController,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: '用户名'),
                    validator: (value) =>
                        value == null || value.trim().isEmpty ? '请输入用户名' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: true,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: '密码',
                      hintText: _editing ? '留空则沿用已保存的 token' : null,
                    ),
                    validator: _validatePassword,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _otpController,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: '两步验证码（可选）'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _rootController,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: '音乐根目录',
                      hintText: '/Music',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _videoRootController,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: '视频根目录',
                      hintText: '/Movies 或留空使用 /',
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.error
                            .withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    _editing
                        ? '密码留空会沿用已保存的 token；修改地址或用户名时需要重新输入密码。'
                        : '账号密码只用于换取 token；token 存在系统钥匙串，不写入数据库。',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.5,
                      color: colors.muted,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (widget.sheet)
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _loading ? null : _cancel,
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: _loading ? null : _submit,
                  child: _saveLabel(),
                ),
              ),
            ],
          )
        else
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _loading ? null : _cancel,
                child: const Text('取消'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _loading ? null : _submit,
                child: _saveLabel(),
              ),
            ],
          ),
      ],
    );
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

  String? _validatePassword(String? value) {
    if (value != null && value.isNotEmpty) return null;
    if (!_editing) return '请输入密码';
    return _connectionChanged ? '修改地址或用户名后需重新输入密码' : null;
  }

  Widget _saveLabel() {
    return _loading
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.black,
            ),
          )
        : Text(_editing ? '保存修改' : '连接并保存');
  }

  void _cancel() => Navigator.of(context).pop();

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final baseUrl = _currentAddress.toBaseUrl();
    final controller = ref.read(sourceControllerProvider.notifier);
    final source = widget.source;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      if (source == null) {
        await controller.addOpenList(
          label: _labelController.text,
          baseUrl: baseUrl,
          username: _usernameController.text,
          password: _passwordController.text,
          otp: _otpController.text,
          rootPath: _rootController.text,
          videoRootPath: _videoRootController.text,
        );
      } else {
        await controller.updateOpenList(
          id: source.id,
          label: _labelController.text,
          baseUrl: baseUrl,
          username: _usernameController.text,
          password: _passwordController.text,
          otp: _otpController.text,
          rootPath: _rootController.text,
          videoRootPath: _videoRootController.text,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }
}

class _SchemeSelect extends StatelessWidget {
  const _SchemeSelect({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  static const _schemes = [
    OpenListAddress.httpScheme,
    OpenListAddress.httpsScheme,
  ];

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
    );
  }
}
