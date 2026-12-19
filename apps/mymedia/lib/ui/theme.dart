import 'package:material_ui/material_ui.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.text,
    required this.muted,
    required this.divider,
    required this.success,
    required this.danger,
    required this.fallbackGradients,
  });

  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  final Color text;
  final Color muted;
  final Color divider;
  final Color success;
  final Color danger;
  final List<List<Color>> fallbackGradients;

  static const dark = AppColors(
    background: Color(0xFF0D0E10),
    surface: Color(0xFF16171A),
    surfaceAlt: Color(0xFF1E2024),
    accent: Color(0xFFFF8A3C),
    accentSoft: Color(0xFFFFC59B),
    onAccent: Colors.black,
    text: Color(0xFFF3F4F6),
    muted: Color(0xFF8C9199),
    divider: Color(0xFF272A2F),
    success: Color(0xFF3DD68C),
    danger: Color(0xFFFF6363),
    fallbackGradients: [
      [Color(0xFF2A2D33), Color(0xFF555B66)],
      [Color(0xFF3A2A1E), Color(0xFF8A5A36)],
      [Color(0xFF1E2A38), Color(0xFF3F5B78)],
      [Color(0xFF2D2418), Color(0xFF6B5836)],
      [Color(0xFF2B1F2B), Color(0xFF5C405C)],
      [Color(0xFF1D2A24), Color(0xFF3F5E4C)],
    ],
  );

  static const light = AppColors(
    background: Color(0xFFF2F3F5),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF7F8FA),
    accent: Color(0xFFF97316),
    accentSoft: Color(0xFFFFD3B0),
    onAccent: Colors.white,
    text: Color(0xFF141518),
    muted: Color(0xFF737780),
    divider: Color(0xFFE4E6EA),
    success: Color(0xFF16A34A),
    danger: Color(0xFFDC2626),
    fallbackGradients: [
      [Color(0xFF2A2D33), Color(0xFF555B66)],
      [Color(0xFF3A2A1E), Color(0xFF8A5A36)],
      [Color(0xFF1E2A38), Color(0xFF3F5B78)],
      [Color(0xFF2D2418), Color(0xFF6B5836)],
      [Color(0xFF2B1F2B), Color(0xFF5C405C)],
      [Color(0xFF1D2A24), Color(0xFF3F5E4C)],
    ],
  );

  @override
  AppColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? accent,
    Color? accentSoft,
    Color? onAccent,
    Color? text,
    Color? muted,
    Color? divider,
    Color? success,
    Color? danger,
    List<List<Color>>? fallbackGradients,
  }) {
    return AppColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      onAccent: onAccent ?? this.onAccent,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      divider: divider ?? this.divider,
      success: success ?? this.success,
      danger: danger ?? this.danger,
      fallbackGradients: fallbackGradients ?? this.fallbackGradients,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      text: Color.lerp(text, other.text, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      success: Color.lerp(success, other.success, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      fallbackGradients: t < 0.5 ? fallbackGradients : other.fallbackGradients,
    );
  }
}

extension AppColorsContext on BuildContext {
  AppColors get appColors => Theme.of(this).extension<AppColors>()!;
}

class NoPageTransitionsBuilder extends PageTransitionsBuilder {
  const NoPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

class AppTheme {
  static ThemeData dark() => _build(Brightness.dark, AppColors.dark);

  static ThemeData light() => _build(Brightness.light, AppColors.light);

  static ThemeData _build(Brightness brightness, AppColors colors) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: colors.accent,
          brightness: brightness,
        ).copyWith(
          primary: colors.accent,
          onPrimary: colors.onAccent,
          primaryContainer: colors.accent.withValues(alpha: 0.14),
          onPrimaryContainer: colors.accent,
          secondary: colors.accent,
          onSecondary: colors.onAccent,
          surface: colors.surface,
          onSurface: colors.text,
          onSurfaceVariant: colors.muted,
          surfaceContainerHighest: colors.surfaceAlt,
          outline: colors.divider,
          outlineVariant: colors.divider,
          surfaceTint: Colors.transparent,
          error: colors.danger,
        );

    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    final textTheme = base.textTheme.copyWith(
      displaySmall: base.textTheme.displaySmall?.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.7,
        height: 1.14,
        color: colors.text,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.15,
        color: colors.text,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: colors.text,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: colors.text,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: colors.text,
      ),
      titleSmall: base.textTheme.titleSmall?.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: colors.text,
      ),
      bodyLarge: base.textTheme.bodyLarge?.copyWith(
        fontSize: 14,
        height: 1.45,
        color: colors.text,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(
        fontSize: 13,
        height: 1.45,
        color: colors.text,
      ),
      bodySmall: base.textTheme.bodySmall?.copyWith(
        fontSize: 12,
        height: 1.4,
        color: colors.muted,
      ),
      labelLarge: base.textTheme.labelLarge?.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      labelMedium: base.textTheme.labelMedium?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
      labelSmall: base.textTheme.labelSmall?.copyWith(
        fontSize: 11,
        letterSpacing: 0.2,
        fontWeight: FontWeight.w500,
        color: colors.muted,
      ),
    );

    final noTransitions = PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const NoPageTransitionsBuilder(),
      },
    );

    return base.copyWith(
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: colors.surfaceAlt.withValues(alpha: 0.65),
      pageTransitionsTheme: noTransitions,
      extensions: [colors],
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      iconTheme: IconThemeData(color: colors.text, size: 20),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: colors.text,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: colors.text,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.divider,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: colors.text,
        ),
        contentTextStyle: TextStyle(
          fontSize: 13,
          height: 1.5,
          color: colors.muted,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: colors.surface,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: TextStyle(fontSize: 13, color: colors.text),
        mouseCursor: WidgetStateMouseCursor.clickable,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.surfaceAlt,
        selectedColor: colors.accent.withValues(alpha: 0.14),
        side: BorderSide.none,
        labelStyle: TextStyle(fontSize: 12, color: colors.text),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: colors.accent,
        inactiveTrackColor: colors.surfaceAlt,
        thumbColor: colors.accent,
        overlayColor: colors.accent.withValues(alpha: 0.10),
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.surfaceAlt,
        contentTextStyle: TextStyle(fontSize: 13, color: colors.text),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceAlt,
        hintStyle: TextStyle(fontSize: 13, color: colors.muted),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.divider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.divider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.accent),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStatePropertyAll(colors.accent),
          foregroundColor: WidgetStatePropertyAll(colors.onAccent),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          mouseCursor: WidgetStateMouseCursor.clickable,
          splashFactory: NoSplash.splashFactory,
          elevation: const WidgetStatePropertyAll(0),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(colors.accent),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          mouseCursor: WidgetStateMouseCursor.clickable,
          splashFactory: NoSplash.splashFactory,
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(colors.text),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          mouseCursor: WidgetStateMouseCursor.clickable,
          splashFactory: NoSplash.splashFactory,
          side: WidgetStatePropertyAll(BorderSide(color: colors.divider)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(colors.text),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          mouseCursor: WidgetStateMouseCursor.clickable,
          splashFactory: NoSplash.splashFactory,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colors.muted,
        textColor: colors.text,
        mouseCursor: WidgetStateMouseCursor.clickable,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        minLeadingWidth: 36,
        titleTextStyle: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: colors.text,
        ),
        subtitleTextStyle: TextStyle(fontSize: 12, color: colors.muted),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colors.divider),
        ),
        textStyle: TextStyle(fontSize: 11, color: colors.text),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.accent,
        linearTrackColor: colors.surfaceAlt,
        circularTrackColor: colors.surfaceAlt,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(6),
        radius: const Radius.circular(99),
        thumbColor: WidgetStatePropertyAll(colors.muted.withValues(alpha: 0.4)),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.accent,
        selectionColor: colors.accent.withValues(alpha: 0.24),
        selectionHandleColor: colors.accent,
      ),
    );
  }
}
