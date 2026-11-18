import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

enum LiquidGlassMode { none, standard, ultra }

/// The theme-wide liquid glass level. Like FlClash's theme setting, it changes
/// every floating surface together: the navigation dock, the mini player,
/// app-bar buttons, menus, sheets and dialogs. Content cards stay opaque so
/// album art and text remain readable.
class GlassScope extends InheritedWidget {
  const GlassScope({super.key, required this.mode, required super.child});

  final LiquidGlassMode mode;

  bool get enabled => mode != LiquidGlassMode.none;

  static LiquidGlassMode of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassScope>()?.mode ??
      LiquidGlassMode.none;

  static bool enabledOf(BuildContext context) =>
      of(context) != LiquidGlassMode.none;

  static double blurOf(BuildContext context) =>
      of(context) == LiquidGlassMode.ultra ? 28 : 18;

  static Color tintOf(BuildContext context) {
    final mode = of(context);
    final colors = context.appColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (mode) {
      LiquidGlassMode.none => colors.surface,
      LiquidGlassMode.standard => colors.surface.withValues(
        alpha: dark ? 0.68 : 0.76,
      ),
      LiquidGlassMode.ultra => colors.surface.withValues(
        alpha: dark ? 0.46 : 0.58,
      ),
    };
  }

  @override
  bool updateShouldNotify(GlassScope oldWidget) => mode != oldWidget.mode;
}

/// Frosted pane used by every glass surface. It paints the backdrop blur and
/// tint, and clips its child to the same rounded shape, so a dock, button,
/// sheet and menu all share one material.
class GlassBackground extends StatelessWidget {
  const GlassBackground({
    super.key,
    required this.borderRadius,
    this.child,
    this.color,
    this.blurFactor = 1,
  });

  final BorderRadius borderRadius;
  final Widget? child;
  final Color? color;
  final double blurFactor;

  @override
  Widget build(BuildContext context) {
    final mode = GlassScope.of(context);
    if (mode == LiquidGlassMode.none) {
      return ClipRRect(
        borderRadius: borderRadius,
        child: ColoredBox(
          color: color ?? context.appColors.surface,
          child: child,
        ),
      );
    }
    final tint = color ?? GlassScope.tintOf(context);
    final blur = GlassScope.blurOf(context) * blurFactor;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(child: ColoredBox(color: tint)),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(
                          alpha: mode == LiquidGlassMode.ultra
                              ? (dark ? 0.11 : 0.24)
                              : (dark ? 0.045 : 0.12),
                        ),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            child ?? const SizedBox.expand(),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: borderRadius,
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: dark
                            ? (mode == LiquidGlassMode.ultra ? 0.26 : 0.15)
                            : (mode == LiquidGlassMode.ultra ? 0.6 : 0.42),
                      ),
                      width: 0.8,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A dialog pane that follows the same glass setting as the rest of the
/// floating chrome. With glass off it is the ordinary solid surface.
class GlassDialog extends StatelessWidget {
  const GlassDialog({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.maxWidth = 440,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: GlassBackground(
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: colors.text,
                  ),
                ),
                const SizedBox(height: 14),
                child,
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      for (var index = 0; index < actions.length; index++) ...[
                        if (index > 0) const SizedBox(width: 8),
                        actions[index],
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
