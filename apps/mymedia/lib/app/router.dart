import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../domain/track.dart';
import '../features/home/home_screen.dart';
import '../features/library/album_detail_screen.dart';
import '../features/library/library_screen.dart';
import '../features/player/now_playing_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/sources/sources_screen.dart';
import '../features/video/video_p0_browse_screen.dart';
import '../features/video/video_p0_models.dart';
import '../features/video/video_p0_player_screen.dart';
import '../ui/widgets.dart';
import 'shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/home',
    routes: [
      ShellRoute(
        builder: (context, state, child) {
          return AppShell(location: state.uri.path, child: child);
        },
        routes: [
          GoRoute(
            path: '/home',
            pageBuilder: (context, state) =>
                NoTransitionPage(key: state.pageKey, child: const HomeScreen()),
          ),
          GoRoute(
            path: '/library',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const LibraryScreen(),
            ),
          ),
          GoRoute(
            path: '/sources',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const SourcesScreen(),
            ),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const SettingsScreen(),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/album',
        pageBuilder: (context, state) {
          final album = state.extra is Album ? state.extra! as Album : null;
          return CustomTransitionPage(
            key: state.pageKey,
            child: album == null
                ? const _MissingAlbumScreen()
                : AlbumDetailScreen(album: album),
            transitionDuration: const Duration(milliseconds: 200),
            reverseTransitionDuration: const Duration(milliseconds: 160),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
                  final curved = CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  );
                  return FadeTransition(opacity: curved, child: child);
                },
          );
        },
      ),
      GoRoute(
        path: '/now-playing',
        pageBuilder: (context, state) {
          return CustomTransitionPage(
            key: state.pageKey,
            child: const NowPlayingScreen(),
            transitionDuration: const Duration(milliseconds: 340),
            reverseTransitionDuration: const Duration(milliseconds: 300),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
                  final curved = CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  );
                  final mobile = MediaQuery.sizeOf(context).width < 900;
                  final slide = SlideTransition(
                    position: Tween<Offset>(
                      begin: mobile
                          ? const Offset(0, 1)
                          : const Offset(0, 0.03),
                      end: Offset.zero,
                    ).animate(curved),
                    child: child,
                  );
                  return mobile
                      ? slide
                      : FadeTransition(opacity: curved, child: slide);
                },
          );
        },
      ),
      GoRoute(
        path: '/video-p0',
        pageBuilder: (context, state) {
          final sourceId = state.uri.queryParameters['source'] ?? '';
          return NoTransitionPage(
            key: state.pageKey,
            child: VideoP0BrowseScreen(sourceId: sourceId),
          );
        },
        routes: [
          GoRoute(
            path: 'player',
            pageBuilder: (context, state) {
              final request = state.extra is VideoP0Request
                  ? state.extra! as VideoP0Request
                  : null;
              return CustomTransitionPage(
                key: state.pageKey,
                child: request == null
                    ? const _MissingVideoP0Screen()
                    : VideoP0PlayerScreen(request: request),
                transitionDuration: const Duration(milliseconds: 220),
                reverseTransitionDuration: const Duration(milliseconds: 180),
                transitionsBuilder:
                    (context, animation, secondaryAnimation, child) {
                      return FadeTransition(
                        opacity: CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                          reverseCurve: Curves.easeInCubic,
                        ),
                        child: child,
                      );
                    },
              );
            },
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) {
      return Scaffold(body: Center(child: Text('页面不存在：${state.uri}')));
    },
  );
});

class _MissingAlbumScreen extends StatelessWidget {
  const _MissingAlbumScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            PageTopBar(
              title: '专辑',
              onBack: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/library');
                }
              },
            ),
            const Expanded(child: Center(child: Text('专辑信息不可用'))),
          ],
        ),
      ),
    );
  }
}

class _MissingVideoP0Screen extends StatelessWidget {
  const _MissingVideoP0Screen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            PageTopBar(
              title: '视频 P0',
              onBack: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/sources');
                }
              },
            ),
            const Expanded(child: Center(child: Text('视频信息不可用，请重新从目录打开'))),
          ],
        ),
      ),
    );
  }
}
