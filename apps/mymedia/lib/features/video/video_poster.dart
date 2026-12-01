import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../ui/theme.dart';

/// Local cached poster (TMDB) with the library's gradient placeholder as a
/// safe fallback.
class VideoPoster extends StatelessWidget {
  const VideoPoster({
    super.key,
    required this.path,
    required this.icon,
    required this.width,
    required this.height,
    required this.radius,
  });

  final String? path;
  final IconData icon;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final placeholder = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.accent.withValues(alpha: 0.26), colors.surfaceAlt],
        ),
      ),
      child: Icon(icon, size: 20, color: colors.accent),
    );

    final value = path?.trim();
    if (value == null || value.isEmpty) return placeholder;

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.file(
        File(value),
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }
}
