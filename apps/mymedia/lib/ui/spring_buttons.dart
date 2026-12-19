import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'glass.dart';
import 'spring_press.dart';
import 'theme.dart';

/// A glass pill button in the same style as the playlist shortcut in page
/// headers: frosted [GlassBackground] capsule, accent icon and plain text.
class SpringGlassButton extends StatelessWidget {
  const SpringGlassButton({
    super.key,
    required this.label,
    this.icon,
    this.tooltip,
    this.onPressed,
    this.height = 38,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
    this.iconSize = 19,
    this.fontSize = 12.5,
  });

  final String label;
  final IconData? icon;
  final String? tooltip;
  final VoidCallback? onPressed;
  final double height;
  final EdgeInsets padding;
  final double iconSize;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final enabled = onPressed != null;
    final textStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      color: enabled ? colors.text : colors.muted,
    );
    final painter = TextPainter(
      text: TextSpan(text: label, style: textStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final leading = icon == null ? 0.0 : iconSize + 6;
    final side = math.max(height, padding.horizontal + painter.width + leading);

    final content = GlassBackground(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: height,
        child: Padding(
          padding: padding,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: iconSize,
                  color: enabled ? colors.accent : colors.muted,
                ),
                const SizedBox(width: 6),
              ],
              Text(label, style: textStyle),
            ],
          ),
        ),
      ),
    );

    return Tooltip(
      message: tooltip ?? label,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        onTap: enabled ? onPressed : null,
        child: ExcludeSemantics(
          child: SpringPress(
            side: side,
            enabled: enabled,
            onTap: enabled ? onPressed : null,
            child: content,
          ),
        ),
      ),
    );
  }
}

/// Icon-only action with the same spring press. Replaces Material
/// [IconButton] where the control is part of the primary flow.
class SpringIconButton extends StatelessWidget {
  const SpringIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.size = 36,
    this.iconSize = 20,
    this.color,
    this.backgroundColor,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final Color? color;
  final Color? backgroundColor;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final enabled = onPressed != null;
    final foreground = enabled
        ? (color ?? (active ? colors.accent : colors.text))
        : colors.muted.withValues(alpha: 0.45);
    final background =
        backgroundColor ??
        (active ? colors.accent.withValues(alpha: 0.12) : Colors.transparent);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        onTap: enabled ? onPressed : null,
        child: ExcludeSemantics(
          child: SpringPress(
            side: size,
            enabled: enabled,
            onTap: enabled ? onPressed : null,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: iconSize, color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}
