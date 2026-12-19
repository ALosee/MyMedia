import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Borderless neutral button for secondary drawer / form actions such as
/// “取消”. Standard Material button without the spring press.
ButtonStyle formSecondaryButtonStyle(
  BuildContext context, {
  bool dense = false,
  bool expand = false,
}) {
  final colors = context.appColors;
  return FilledButton.styleFrom(
    backgroundColor: colors.surfaceAlt,
    foregroundColor: colors.text,
    disabledBackgroundColor: colors.surfaceAlt.withValues(alpha: 0.55),
    disabledForegroundColor: colors.muted,
    minimumSize: Size(expand ? double.infinity : 0, dense ? 40 : 44),
    padding: EdgeInsets.symmetric(
      horizontal: dense ? 12 : 16,
      vertical: dense ? 8 : 12,
    ),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(dense ? 10 : 12),
    ),
    textStyle: TextStyle(
      fontSize: dense ? 12.5 : 13,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// Accent-filled primary button for drawer / form submit actions.
ButtonStyle formPrimaryButtonStyle(
  BuildContext context, {
  bool dense = false,
  bool expand = false,
}) {
  final colors = context.appColors;
  return FilledButton.styleFrom(
    backgroundColor: colors.accent,
    foregroundColor: colors.onAccent,
    disabledBackgroundColor: colors.accent.withValues(alpha: 0.40),
    disabledForegroundColor: colors.onAccent.withValues(alpha: 0.60),
    minimumSize: Size(expand ? double.infinity : 0, dense ? 40 : 44),
    padding: EdgeInsets.symmetric(
      horizontal: dense ? 12 : 16,
      vertical: dense ? 8 : 12,
    ),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(dense ? 10 : 12),
    ),
    textStyle: TextStyle(
      fontSize: dense ? 12.5 : 13,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// Soft accent-tinted button for helper actions inside forms (browse, list
/// shares, scan all). Borderless so it never nests with field or section
/// borders.
ButtonStyle formSoftButtonStyle(
  BuildContext context, {
  bool dense = true,
  bool expand = false,
}) {
  final colors = context.appColors;
  return FilledButton.styleFrom(
    backgroundColor: colors.accent.withValues(alpha: 0.14),
    foregroundColor: colors.accent,
    disabledBackgroundColor: colors.accent.withValues(alpha: 0.06),
    disabledForegroundColor: colors.accent.withValues(alpha: 0.45),
    minimumSize: Size(expand ? double.infinity : 0, dense ? 40 : 44),
    padding: EdgeInsets.symmetric(
      horizontal: dense ? 12 : 16,
      vertical: dense ? 8 : 12,
    ),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(dense ? 10 : 12),
    ),
    textStyle: TextStyle(
      fontSize: dense ? 12.5 : 13,
      fontWeight: FontWeight.w600,
    ),
  );
}
