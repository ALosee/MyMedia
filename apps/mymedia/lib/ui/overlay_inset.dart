import 'package:material_ui/material_ui.dart';

/// The room the floating mini player and navigation dock take at the foot of
/// the shell. Pages add it to their scroll padding so the list can run under
/// the glass while its last row still clears it.
class AppOverlayInset extends InheritedWidget {
  const AppOverlayInset({
    super.key,
    required this.height,
    required super.child,
  });

  final double height;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppOverlayInset>()?.height ??
      0;

  @override
  bool updateShouldNotify(AppOverlayInset oldWidget) =>
      height != oldWidget.height;
}
