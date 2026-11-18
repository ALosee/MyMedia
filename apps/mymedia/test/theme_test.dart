import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/ui/theme.dart';

void main() {
  test('disables ink splashes and page transitions', () {
    final theme = AppTheme.dark();

    expect(theme.splashFactory, NoSplash.splashFactory);
    expect(theme.splashColor, Colors.transparent);
    expect(theme.highlightColor, Colors.transparent);

    for (final platform in TargetPlatform.values) {
      expect(
        theme.pageTransitionsTheme.builders[platform],
        isA<NoPageTransitionsBuilder>(),
      );
    }
  });
}
