import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'navigation_dock.dart';
import 'theme.dart';

const double _toastHeight = 68;
const double _toastPeek = 10;
const int _maxToasts = 4;
const Duration _enterDuration = Duration(milliseconds: 260);
const Duration _exitDuration = Duration(milliseconds: 180);
const Duration _reflowDuration = Duration(milliseconds: 240);

final toastControllerProvider = Provider<ToastController>((ref) {
  final controller = ToastController();
  ref.onDispose(controller.dispose);
  return controller;
});

class ToastData {
  const ToastData({
    required this.id,
    required this.title,
    this.detail,
    this.actionLabel,
    this.onAction,
    this.duration = const Duration(seconds: 4),
  });

  final int id;
  final String title;
  final String? detail;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
}

class ToastController extends ChangeNotifier {
  final List<ToastData> _items = [];
  int _nextId = 1;

  List<ToastData> get items => List.unmodifiable(_items);

  ToastData show({
    required String title,
    String? detail,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    final data = ToastData(
      id: _nextId++,
      title: title,
      detail: detail,
      actionLabel: actionLabel,
      onAction: onAction,
      duration:
          duration ??
          (actionLabel != null
              ? const Duration(seconds: 5)
              : const Duration(seconds: 4)),
    );
    _items.add(data);
    while (_items.length > _maxToasts) {
      _items.removeAt(0);
    }
    notifyListeners();
    return data;
  }

  void remove(int id) {
    final before = _items.length;
    _items.removeWhere((item) => item.id == id);
    if (_items.length != before) notifyListeners();
  }

  void clear() {
    if (_items.isEmpty) return;
    _items.clear();
    notifyListeners();
  }
}

/// `context.showToast(...)` is the single entry point for user feedback
/// across the app.
extension ToastContext on BuildContext {
  ToastController get toastController =>
      ProviderScope.containerOf(this, listen: false).read(
        toastControllerProvider,
      );

  void showToast(
    String title, {
    String? detail,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    toastController.show(
      title: title,
      detail: detail,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );
  }
}

/// Renders toasts above the whole app: bottom-right corner on desktop, bottom
/// center on phones. Newer toasts sit in front, older ones fold behind them
/// in a compact stack and collapse smoothly as they expire.
class ToastHost extends ConsumerWidget {
  const ToastHost({super.key, required this.child, this.hasMiniPlayer = false});

  final Widget child;
  final bool hasMiniPlayer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(toastControllerProvider);
    final media = MediaQuery.of(context);
    final wide = media.size.width >= 900;
    final double bottom;
    if (wide) {
      bottom =
          24 + (hasMiniPlayer ? 78 : 0) + media.viewPadding.bottom;
    } else {
      bottom =
          AppNavigationDock.insetOf(context) +
          (hasMiniPlayer ? 76 : 0) +
          12;
    }
    final width = wide
        ? 372.0
        : math.min(media.size.width - 32, 420.0).clamp(200.0, 420.0);

    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          left: wide ? null : (media.size.width - width) / 2,
          right: wide ? 24 : null,
          bottom: bottom,
          width: width,
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final items = controller.items;
              if (items.isEmpty) return const SizedBox.shrink();
              return _ToastStack(
                items: items,
                onDismissed: controller.remove,
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ToastStack extends StatelessWidget {
  const _ToastStack({required this.items, required this.onDismissed});

  final List<ToastData> items;
  final ValueChanged<int> onDismissed;

  @override
  Widget build(BuildContext context) {
    final height = _toastHeight + _toastPeek * (items.length - 1);
    return SizedBox(
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var index = 0; index < items.length; index++)
            _buildItem(context, index),
        ],
      ),
    );
  }

  Widget _buildItem(BuildContext context, int index) {
    final item = items[index];
    final rank = items.length - 1 - index;
    final scale = math.max(0.82, 1 - 0.055 * rank);
    final bottom = _toastHeight * (1 - scale) + _toastPeek * rank;
    final opacity = math.max(0.55, 1 - 0.16 * rank);
    return AnimatedPositioned(
      key: ValueKey('toast-position-${item.id}'),
      duration: _reflowDuration,
      curve: Curves.easeOutCubic,
      left: 0,
      right: 0,
      bottom: bottom,
      child: AnimatedScale(
        duration: _reflowDuration,
        curve: Curves.easeOutCubic,
        scale: scale,
        alignment: Alignment.bottomCenter,
        child: AnimatedOpacity(
          duration: _reflowDuration,
          curve: Curves.easeOutCubic,
          opacity: opacity,
          child: _ToastCard(
            key: ValueKey('toast-card-${item.id}'),
            data: item,
            isFront: rank == 0,
            onDismissed: () => onDismissed(item.id),
          ),
        ),
      ),
    );
  }
}

class _ToastCard extends StatefulWidget {
  const _ToastCard({
    super.key,
    required this.data,
    required this.isFront,
    required this.onDismissed,
  });

  final ToastData data;
  final bool isFront;
  final VoidCallback onDismissed;

  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: _enterDuration,
  )..forward();
  Timer? _timer;
  DateTime? _deadline;
  Duration _remaining = Duration.zero;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _remaining = widget.data.duration;
    _schedule(_remaining);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _animation.dispose();
    super.dispose();
  }

  void _schedule(Duration duration) {
    _timer?.cancel();
    if (duration <= Duration.zero) {
      _timer = Timer(Duration.zero, _dismiss);
      return;
    }
    _deadline = DateTime.now().add(duration);
    _timer = Timer(duration, _dismiss);
  }

  void _pause() {
    if (_dismissing) return;
    _timer?.cancel();
    _timer = null;
    final deadline = _deadline;
    if (deadline != null) {
      final left = deadline.difference(DateTime.now());
      _remaining = left.isNegative ? Duration.zero : left;
    }
  }

  void _resume() {
    if (_dismissing || _timer != null) return;
    if (_remaining <= Duration.zero) {
      _dismiss();
    } else {
      _schedule(_remaining);
    }
  }

  void _dismiss() {
    if (_dismissing) return;
    _dismissing = true;
    _timer?.cancel();
    _timer = null;
    _animation
        .animateBack(
          0,
          duration: _exitDuration,
          curve: Curves.easeInCubic,
        )
        .whenComplete(() {
          if (mounted) widget.onDismissed();
        });
  }

  void _handleAction() {
    final action = widget.data.onAction;
    _dismiss();
    action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final data = widget.data;
    final detail = data.detail?.trim();
    final hasDetail = detail != null && detail.isNotEmpty;
    final curved = CurvedAnimation(
      parent: _animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    final card = MouseRegion(
      onEnter: (_) => _pause(),
      onExit: (_) => _resume(),
      child: SizedBox(
        height: _toastHeight,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            boxShadow: widget.isFront
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: dark ? 0.34 : 0.14,
                      ),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ]
                : null,
          ),
          child: Material(
            color: colors.surfaceAlt,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: colors.text.withValues(alpha: dark ? 0.08 : 0.06),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          data.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                            color: colors.text,
                          ),
                        ),
                        if (hasDetail) ...[
                          const SizedBox(height: 2),
                          Text(
                            detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.25,
                              color: colors.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (data.actionLabel != null) ...[
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: _handleAction,
                      style: TextButton.styleFrom(
                        foregroundColor: colors.accent,
                        backgroundColor: colors.accent.withValues(alpha: 0.14),
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Text(data.actionLabel!),
                    ),
                  ],
                  const SizedBox(width: 2),
                  Semantics(
                    button: true,
                    label: '关闭',
                    child: IconButton(
                      key: ValueKey('toast-close-${data.id}'),
                      onPressed: _dismiss,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 32,
                      ),
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      color: colors.muted,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.3),
          end: Offset.zero,
        ).animate(curved),
        child: ScaleTransition(
          scale: Tween(begin: 0.96, end: 1.0).animate(curved),
          child: card,
        ),
      ),
    );
  }
}
