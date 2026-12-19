import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/player/player_controller.dart';
import '../features/settings/theme_controller.dart';
import '../ui/glass.dart';
import '../ui/theme.dart';
import '../ui/toast.dart';
import 'router.dart';

class MyMediaApp extends ConsumerWidget {
  const MyMediaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeMode =
        ref.watch(themeModeControllerProvider).value ?? ThemeMode.dark;
    final glassMode =
        ref.watch(glassModeControllerProvider).value ??
        LiquidGlassMode.standard;
    final hasMiniPlayer = ref.watch(
      playerControllerProvider.select((state) => state.currentTrack != null),
    );

    return GlassScope(
      mode: glassMode,
      child: MaterialApp.router(
        title: 'MyMedia',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        themeAnimationDuration: const Duration(milliseconds: 220),
        themeAnimationCurve: Curves.easeOutCubic,
        routerConfig: router,
        builder: (context, child) => ToastHost(
          hasMiniPlayer: hasMiniPlayer,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
