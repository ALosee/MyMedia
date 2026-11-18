import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/glass.dart';
import '../../ui/theme.dart';
import 'source_controller.dart';

class AddOpenListDialog extends StatelessWidget {
  const AddOpenListDialog({super.key});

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
                        '添加 OpenList',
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
                  const Expanded(child: AddOpenListForm(sheet: false)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AddOpenListSheet extends StatelessWidget {
  const AddOpenListSheet({super.key});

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
                        '添加 OpenList',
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
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, 8),
                    child: AddOpenListForm(sheet: true),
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

class AddOpenListForm extends ConsumerStatefulWidget {
  const AddOpenListForm({super.key, required this.sheet});

  final bool sheet;

  @override
  ConsumerState<AddOpenListForm> createState() => _AddOpenListFormState();
}

class _AddOpenListFormState extends ConsumerState<AddOpenListForm> {
  final _formKey = GlobalKey<FormState>();
  final _labelController = TextEditingController(text: '我的 OpenList');
  final _baseUrlController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _otpController = TextEditingController();
  final _rootController = TextEditingController(text: '/');

  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _labelController.dispose();
    _baseUrlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _otpController.dispose();
    _rootController.dispose();
    super.dispose();
  }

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
                  TextFormField(
                    controller: _baseUrlController,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'OpenList 地址',
                      hintText: 'http://192.168.1.10:5244',
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return '请输入 OpenList 地址';
                      }
                      final normalized = value.trim().startsWith('http')
                          ? value.trim()
                          : 'http://${value.trim()}';
                      final uri = Uri.tryParse(normalized);
                      if (uri == null || uri.host.isEmpty) {
                        return '地址格式不正确';
                      }
                      return null;
                    },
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
                    decoration: const InputDecoration(labelText: '密码'),
                    validator: (value) =>
                        value == null || value.isEmpty ? '请输入密码' : null,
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
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: '音乐根目录',
                      hintText: '/Music',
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
                    '账号密码只用于换取 token；token 存在系统钥匙串，不写入数据库。',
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
        : const Text('连接并保存');
  }

  void _cancel() => Navigator.of(context).pop();

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await ref
          .read(sourceControllerProvider.notifier)
          .addOpenList(
            label: _labelController.text,
            baseUrl: _baseUrlController.text,
            username: _usernameController.text,
            password: _passwordController.text,
            otp: _otpController.text,
            rootPath: _rootController.text,
          );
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
