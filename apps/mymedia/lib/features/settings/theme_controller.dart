import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../ui/glass.dart';

final themeModeControllerProvider =
    AsyncNotifierProvider<ThemeModeController, ThemeMode>(
      ThemeModeController.new,
    );

class ThemeModeController extends AsyncNotifier<ThemeMode> {
  @override
  Future<ThemeMode> build() async {
    final stored = await ref.watch(databaseProvider).getSetting('themeMode');
    return switch (stored) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
  }

  Future<void> setMode(ThemeMode mode) async {
    state = AsyncData(mode);
    await ref.read(databaseProvider).setSetting('themeMode', mode.name);
  }
}

final glassModeControllerProvider =
    AsyncNotifierProvider<GlassModeController, LiquidGlassMode>(
      GlassModeController.new,
    );

class GlassModeController extends AsyncNotifier<LiquidGlassMode> {
  @override
  Future<LiquidGlassMode> build() async {
    final stored = await ref.watch(databaseProvider).getSetting('liquidGlass');
    return switch (stored) {
      'none' => LiquidGlassMode.none,
      'ultra' => LiquidGlassMode.ultra,
      _ => LiquidGlassMode.standard,
    };
  }

  Future<void> setMode(LiquidGlassMode mode) async {
    state = AsyncData(mode);
    await ref.read(databaseProvider).setSetting('liquidGlass', mode.name);
  }
}
