import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'glass.dart';
import 'theme.dart';

/// Width at which forms move from a bottom sheet to a right-side drawer.
const double adaptivePanelBreakpoint = 900;

/// Shows a modal panel: a bottom sheet on phones and a right-side drawer on
/// desktop. Forms like the source editor feel native in a side drawer instead
/// of a centered dialog, and match the queue / playlist drawers.
Future<T?> showAdaptivePanel<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
  bool enableDrag = true,
  double desktopWidth = 468,
  double? mobileHeight,
  Color? barrierColor,
}) {
  final media = MediaQuery.of(context);
  if (media.size.width >= adaptivePanelBreakpoint) {
    final panelWidth = math.min(desktopWidth, media.size.width * 0.46);
    const radius = BorderRadius.all(Radius.circular(24));
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: dismissible,
      barrierLabel: '关闭面板',
      barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.32),
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (context, animation, secondaryAnimation) {
        return SafeArea(
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
              child: SizedBox(
                key: const ValueKey('adaptive-panel-drawer'),
                width: panelWidth,
                height: double.infinity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 30,
                        offset: const Offset(-10, 0),
                      ),
                    ],
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: GlassBackground(
                      borderRadius: radius,
                      child: builder(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  }

  final available = math.max(0.0, media.size.height - media.viewInsets.bottom);
  final height = math.min(
    available,
    mobileHeight ?? math.min(700.0, math.max(320.0, available * 0.9)),
  );
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    isDismissible: dismissible,
    enableDrag: enableDrag,
    backgroundColor: Colors.transparent,
    barrierColor: barrierColor ?? Colors.black.withValues(alpha: 0.42),
    builder: (context) {
      return Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: SizedBox(
          key: const ValueKey('adaptive-panel-sheet'),
          height: height,
          child: Material(
            type: MaterialType.transparency,
            child: GlassBackground(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              child: builder(context),
            ),
          ),
        ),
      );
    },
  );
}

/// Shared header / body / footer layout for panels shown with
/// [showAdaptivePanel]. Renders the drag handle on mobile sheets and lets the
/// body fill the remaining height.
class AdaptivePanelShell extends StatelessWidget {
  const AdaptivePanelShell({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onClose,
    this.closeEnabled = true,
    required this.body,
    this.footer,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onClose;
  final bool closeEnabled;
  final Widget body;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final desktop = MediaQuery.sizeOf(context).width >= adaptivePanelBreakpoint;
    return SafeArea(
      top: false,
      bottom: true,
      child: Column(
        children: [
          if (!desktop) ...[
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colors.muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(height: 6),
          ],
          Padding(
            padding: EdgeInsets.fromLTRB(
              desktop ? 22 : 18,
              desktop ? 18 : 4,
              10,
              12,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 4)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: desktop ? 20 : 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: colors.text,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.35,
                            color: colors.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                ?trailing,
                if (onClose != null)
                  IconButton(
                    tooltip: '关闭',
                    onPressed: closeEnabled ? onClose : null,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.divider),
          Expanded(child: body),
          if (footer != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                desktop ? 22 : 18,
                4,
                desktop ? 22 : 18,
                desktop ? 18 : 12,
              ),
              child: footer,
            ),
        ],
      ),
    );
  }
}
