import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/toast.dart';

Future<BuildContext> _pumpHost(
  WidgetTester tester, {
  bool wide = true,
  bool hasMiniPlayer = false,
}) async {
  if (wide) {
    tester.view.physicalSize = const Size(1200, 800);
  } else {
    tester.view.physicalSize = const Size(400, 800);
  }
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  late BuildContext hostContext;
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) => ToastHost(
          hasMiniPlayer: hasMiniPlayer,
          child: child ?? const SizedBox.shrink(),
        ),
        home: Builder(
          builder: (context) {
            hostContext = context;
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    ),
  );
  return hostContext;
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  testWidgets('toast appears in the desktop corner and auto-dismisses', (
    tester,
  ) async {
    final context = await _pumpHost(tester);
    final controller = context.toastController;
    controller.show(
      title: '已加入队列',
      detail: '下一首：夜航',
      duration: const Duration(milliseconds: 600),
    );
    await tester.pump();
    expect(find.text('已加入队列'), findsOneWidget);
    expect(find.text('下一首：夜航'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 300));
    final card = tester.getRect(
      find.byKey(const ValueKey('toast-card-1')),
    );
    expect(card.right, closeTo(1200 - 24, 1));
    expect(card.bottom, closeTo(800 - 24, 1));

    // The timer fires at 600ms; the exit animation takes ~180ms.
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump();
    expect(find.text('已加入队列'), findsNothing);

    await _unmount(tester);
  });

  testWidgets('action toast auto-dismisses without being clicked', (
    tester,
  ) async {
    final context = await _pumpHost(tester);
    var actionCalls = 0;
    context.showToast(
      '扫描完成',
      detail: '音频 6 首 · 视频 1 个 · 未配置 TMDB',
      actionLabel: '配置 TMDB',
      onAction: () => actionCalls++,
      duration: const Duration(milliseconds: 500),
    );
    await tester.pump();
    expect(find.text('配置 TMDB'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump();
    expect(find.text('扫描完成'), findsNothing);
    expect(actionCalls, 0);

    await _unmount(tester);
  });

  testWidgets('action button and close button dismiss the toast', (
    tester,
  ) async {
    final context = await _pumpHost(tester);
    var actionCalls = 0;
    context.showToast(
      '扫描完成',
      actionLabel: '配置 TMDB',
      onAction: () => actionCalls++,
      duration: const Duration(seconds: 10),
    );
    await tester.pump();
    await tester.tap(find.text('配置 TMDB'));
    await tester.pump();
    expect(actionCalls, 1);
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump();
    expect(find.text('扫描完成'), findsNothing);

    context.showToast('已加入队列', duration: const Duration(seconds: 10));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump();
    expect(find.text('已加入队列'), findsNothing);

    await _unmount(tester);
  });

  testWidgets('multiple toasts stack and fold behind the newest one', (
    tester,
  ) async {
    final context = await _pumpHost(tester);
    context.showToast(
      '第一条',
      duration: const Duration(seconds: 10),
    );
    await tester.pump();
    context.showToast(
      '第二条',
      duration: const Duration(seconds: 10),
    );
    await tester.pump();
    context.showToast(
      '第三条',
      duration: const Duration(seconds: 10),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('第一条'), findsOneWidget);
    expect(find.text('第二条'), findsOneWidget);
    expect(find.text('第三条'), findsOneWidget);

    final firstY = tester.getCenter(find.text('第一条')).dy;
    final secondY = tester.getCenter(find.text('第二条')).dy;
    final thirdY = tester.getCenter(find.text('第三条')).dy;
    expect(firstY, lessThan(secondY));
    expect(secondY, lessThan(thirdY));

    // Dismiss the front toast; the older ones remain and move forward.
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 280));
    await tester.pump();
    expect(find.text('第三条'), findsNothing);
    expect(find.text('第二条'), findsOneWidget);
    expect(find.text('第一条'), findsOneWidget);

    // More than four toasts keep only the newest four.
    for (var i = 0; i < 4; i++) {
      context.showToast('批量 $i', duration: const Duration(seconds: 10));
    }
    await tester.pump();
    expect(find.text('第一条'), findsNothing);
    expect(find.text('第二条'), findsNothing);
    expect(find.text('批量 0'), findsOneWidget);
    expect(find.text('批量 3'), findsOneWidget);
    expect(context.toastController.items, hasLength(4));

    await _unmount(tester);
  });

  testWidgets('toast sits above the floating nav area on phones', (
    tester,
  ) async {
    final context = await _pumpHost(tester, wide: false);
    context.showToast('已保存', duration: const Duration(seconds: 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final card = tester.getRect(find.byKey(const ValueKey('toast-card-1')));
    expect(card.left, closeTo(16, 1));
    expect(card.right, closeTo(400 - 16, 1));
    // Clears the bottom nav dock (8 + 62 + 21) plus a 12px gap.
    expect(card.bottom, closeTo(800 - 103, 1));

    await _unmount(tester);
  });
}
