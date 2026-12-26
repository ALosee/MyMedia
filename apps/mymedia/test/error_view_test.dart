import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/core/app_error.dart';
import 'package:mymedia/data/source_exception.dart';
import 'package:mymedia/ui/error_view.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/toast.dart';

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(1000, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) => ToastHost(
          child: child ?? const SizedBox.shrink(),
        ),
        home: Scaffold(body: home),
      ),
    ),
  );
}

void main() {
  testWidgets('page-level error shows fixed copy and calls the action', (
    tester,
  ) async {
    var retries = 0;
    await _pump(
      tester,
      AppErrorView(
        error: TimeoutException('slow'),
        onRetry: () => retries++,
      ),
    );

    expect(find.text('连接超时'), findsOneWidget);
    expect(find.text('检查网络，确认设备在当前网络里，再试一次'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '重试'), findsOneWidget);
    expect(find.textContaining('TimeoutException'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, '重试'));
    expect(retries, 1);
  });

  testWidgets('technical detail stays behind the 详情 toggle', (tester) async {
    await _pump(
      tester,
      AppErrorView(
        error: SourceAuthException('登录被拒绝（HTTP 401）：Unauthorized'),
        onRetry: () {},
      ),
    );

    expect(find.text('账号或密码不对'), findsOneWidget);
    expect(find.text('去修改'), findsOneWidget);
    expect(find.textContaining('401'), findsNothing);

    await tester.tap(find.text('详情'));
    await tester.pump();
    expect(find.textContaining('401'), findsOneWidget);

    await tester.tap(find.text('收起详情'));
    await tester.pump();
    expect(find.textContaining('401'), findsNothing);
  });

  testWidgets('an unrecognised error falls back to the catch-all copy', (
    tester,
  ) async {
    await _pump(
      tester,
      AppErrorView(error: StateError('unexpected'), onRetry: () {}),
    );

    expect(find.text('出了点问题'), findsOneWidget);
    expect(find.textContaining('StateError'), findsNothing);
  });

  testWidgets('error toast carries the copy and offers the retry action', (
    tester,
  ) async {
    late BuildContext hostContext;
    var retries = 0;
    await _pump(
      tester,
      Builder(
        builder: (context) {
          hostContext = context;
          return const SizedBox.expand();
        },
      ),
    );

    hostContext.showErrorToast(
      SourceAuthException('登录被拒绝（HTTP 401）'),
      onAction: () => retries++,
    );
    await tester.pump();

    expect(find.text('账号或密码不对'), findsOneWidget);
    expect(find.text('去媒体源里更新这个源的登录信息'), findsOneWidget);
    expect(find.textContaining('401'), findsNothing);

    await tester.tap(find.text('去修改'));
    await tester.pump();
    expect(retries, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('showErrorToast logs the raw detail instead of showing it', (
    tester,
  ) async {
    late BuildContext hostContext;
    await _pump(
      tester,
      Builder(
        builder: (context) {
          hostContext = context;
          return const SizedBox.expand();
        },
      ),
    );

    final info = hostContext.showErrorToast(
      SourceException('WebDAV 服务器返回了空响应，请确认这是 WebDAV 地址'),
      onRetry: () {},
    );
    await tester.pump();

    expect(info.kind.name, 'unknown');
    expect(find.text('出了点问题'), findsOneWidget);
    expect(find.textContaining('WebDAV 服务器'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('showAppErrorToast renders a non-exception outcome', (
    tester,
  ) async {
    late BuildContext hostContext;
    var opened = 0;
    await _pump(
      tester,
      Builder(
        builder: (context) {
          hostContext = context;
          return const SizedBox.expand();
        },
      ),
    );

    hostContext.showAppErrorToast(
      AppErrorKind.tmdbNoResult,
      onAction: () => opened++,
    );
    await tester.pump();

    expect(find.text('没找到这部片的信息'), findsOneWidget);
    expect(find.text('可以换一个关键词手动搜索'), findsOneWidget);
    await tester.tap(find.text('重新刮削'));
    await tester.pump();
    expect(opened, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
