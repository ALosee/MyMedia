import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/core/app_error.dart';
import 'package:mymedia/data/source_exception.dart';
import 'package:mymedia/data/tmdb_api.dart';

void main() {
  group('fixed copy table (docs/design/v0.3.0-ui-spec.md §2.2)', () {
    const expected = {
      AppErrorKind.timeout: ('连接超时', '检查网络，确认设备在当前网络里，再试一次', '重试'),
      AppErrorKind.auth: ('账号或密码不对', '去媒体源里更新这个源的登录信息', '去修改'),
      AppErrorKind.notFound: ('找不到这个地址', '确认 WebDAV 地址或共享名是否变了', '编辑媒体源'),
      AppErrorKind.localMissing: ('目录不见了', '可能是外接盘被拔掉，或文件夹被移动了', '重新选择'),
      AppErrorKind.emptySource: ('这个源里没有找到内容', '确认目录路径指向的是要扫描的文件夹', '编辑媒体源'),
      AppErrorKind.interrupted: ('扫描中断了', '已经扫到的内容都保留着，重新扫描不会丢', '继续扫描'),
      AppErrorKind.badFile: ('无法读取这个文件', '文件可能损坏或格式不支持', '跳过'),
      AppErrorKind.tmdbNoResult: ('没找到这部片的信息', '可以换一个关键词手动搜索', '重新刮削'),
      AppErrorKind.tmdbNoKey: (
        '还没设置 TMDB Key',
        '在 设置 → 视频 里填一个 Key 才能刮削',
        '去设置',
      ),
      AppErrorKind.playbackAudio: ('这首歌播不了', '文件可能已不在源里，或者格式不支持', '重试'),
      AppErrorKind.playbackVideo: ('这部片播不了', '文件可能已不在源里，或者格式不支持', '重试'),
      AppErrorKind.playbackOffline: ('网络断了', '检查网络后继续播放', '重试'),
      AppErrorKind.unknown: ('出了点问题', '先重试一次；还不行就把日志发给开发者', '重试'),
    };

    test('every kind has the designer copy', () {
      expect(appErrorCopies.keys.toSet(), expected.keys.toSet());
      for (final entry in expected.entries) {
        final copy = appErrorCopy(entry.key);
        expect(copy.title, entry.value.$1, reason: entry.key.name);
        expect(copy.message, entry.value.$2, reason: entry.key.name);
        expect(copy.actionLabel, entry.value.$3, reason: entry.key.name);
        expect(copy.kind, entry.key);
      }
    });

    test('copy carries no technical words', () {
      const banned = [
        'Exception',
        'Socket',
        'HTTP',
        'null',
        'Dio',
        '错误：',
        '失败：',
      ];
      for (final copy in appErrorCopies.values) {
        for (final bannedWord in banned) {
          expect(copy.title.contains(bannedWord), isFalse);
          expect(copy.message.contains(bannedWord), isFalse);
        }
        // The designer's own copy tops out at 15 characters ("还没设置 TMDB Key").
        expect(copy.title.length, lessThanOrEqualTo(16));
        expect(copy.message.length, lessThanOrEqualTo(32));
      }
    });
  });

  group('classification', () {
    test('maps thrown source exceptions to their kind', () {
      expect(
        classifyAppError(SourceAuthException('登录被拒绝（HTTP 401）')),
        AppErrorKind.auth,
      );
      expect(
        classifyAppError(
          SourceException('找不到 WebDAV 路径（HTTP 404）', statusCode: 404),
        ),
        AppErrorKind.notFound,
      );
      expect(
        classifyAppError(SourceException('访问被禁止', statusCode: 403)),
        AppErrorKind.auth,
      );
      expect(
        classifyAppError(SourceException('连接 WebDAV 超时，请检查地址和网络')),
        AppErrorKind.timeout,
      );
      expect(
        classifyAppError(SourceException('无法连接 WebDAV 服务器，请检查地址、端口和网络')),
        AppErrorKind.timeout,
      );
      expect(
        classifyAppError(SourceException('本地目录不存在：/Volumes/disk/Music')),
        AppErrorKind.localMissing,
      );
      expect(
        classifyAppError(SourceException('找不到 SMB 共享或路径，请检查共享名和目录（x）')),
        AppErrorKind.notFound,
      );
      expect(
        classifyAppError(
          SourceException('无法连接到 SMB 服务器，请检查主机地址、网络和 445 端口（x）'),
        ),
        AppErrorKind.timeout,
      );
      expect(
        classifyAppError(SourceAuthException('没有保存 WebDAV 密码，请重新编辑并保存该媒体源')),
        AppErrorKind.auth,
      );
    });

    test('maps network, file and TMDB errors', () {
      expect(classifyAppError(TimeoutException('slow')), AppErrorKind.timeout);
      expect(
        classifyAppError(const SocketException('Failed host lookup')),
        AppErrorKind.timeout,
      );
      expect(
        classifyAppError(const FormatException('bad file')),
        AppErrorKind.badFile,
      );
      expect(
        classifyAppError(
          TmdbException('未配置 TMDB API Key', kind: TmdbErrorKind.noKey),
        ),
        AppErrorKind.tmdbNoKey,
      );
      expect(
        classifyAppError(
          TmdbException('TMDB 鉴权失败', kind: TmdbErrorKind.unauthorized),
        ),
        AppErrorKind.tmdbNoKey,
      );
      expect(
        classifyAppError(
          TmdbException('TMDB 网络请求失败', kind: TmdbErrorKind.network),
        ),
        AppErrorKind.timeout,
      );
      expect(classifyAppError(StateError('boom')), AppErrorKind.unknown);
      expect(classifyAppError(null), AppErrorKind.unknown);
    });

    test('unknown failures fall back to the caller context', () {
      final scan = describeAppError(
        StateError('boom'),
        fallback: AppErrorKind.interrupted,
      );
      expect(scan.kind, AppErrorKind.interrupted);
      expect(scan.title, '扫描中断了');
      expect(scan.detail, contains('boom'));

      // Recognised failures keep their own copy even when a fallback is set.
      final timeout = describeAppError(
        TimeoutException('slow'),
        fallback: AppErrorKind.interrupted,
      );
      expect(timeout.kind, AppErrorKind.timeout);
    });

    test('playback titles name what failed, the explanation says why', () {
      // Before playback got going, a network failure keeps the「播不了」title
      // and uses the network explanation.
      final offlineBeforePlay = describePlaybackError(
        const SocketException('Failed host lookup'),
        video: false,
      );
      expect(offlineBeforePlay.kind, AppErrorKind.playbackAudio);
      expect(offlineBeforePlay.title, '这首歌播不了');
      expect(offlineBeforePlay.message, '检查网络，确认设备在当前网络里，再试一次');
      expect(offlineBeforePlay.action, AppErrorAction.retry);
      expect(offlineBeforePlay.detail, contains('Failed host lookup'));

      // Other failures name the file / format as the cause.
      final broken = describePlaybackError(
        StateError('broken stream'),
        video: false,
      );
      expect(broken.kind, AppErrorKind.playbackAudio);
      expect(broken.title, '这首歌播不了');
      expect(broken.message, '文件可能已不在源里，或者格式不支持');
      expect(broken.actionLabel, '重试');
      expect(broken.detail, contains('broken stream'));

      final video = describePlaybackError(
        StateError('broken stream'),
        video: true,
      );
      expect(video.kind, AppErrorKind.playbackVideo);
      expect(video.title, '这部片播不了');
      expect(video.message, '文件可能已不在源里，或者格式不支持');
      expect(video.action, AppErrorAction.retry);

      // Playback that was already running and got cut by the network is
      // its own row:「网络断了」.
      final droppedAudio = describePlaybackError(
        const SocketException('Connection reset'),
        video: false,
        midPlayback: true,
      );
      expect(droppedAudio.kind, AppErrorKind.playbackOffline);
      expect(droppedAudio.title, '网络断了');
      expect(droppedAudio.message, '检查网络后继续播放');
      expect(droppedAudio.actionLabel, '重试');

      final droppedVideo = describePlaybackError(
        const SocketException('Connection reset'),
        video: true,
        midPlayback: true,
      );
      expect(droppedVideo.kind, AppErrorKind.playbackOffline);
      expect(droppedVideo.title, '网络断了');

      // A non-network error after playback started still names the media.
      final brokenMidPlayback = describePlaybackError(
        StateError('decoder died'),
        video: true,
        midPlayback: true,
      );
      expect(brokenMidPlayback.kind, AppErrorKind.playbackVideo);
      expect(brokenMidPlayback.title, '这部片播不了');
    });

    test('raw technical text stays in detail only', () {
      final info = describeAppError(
        SourceAuthException('登录被拒绝（HTTP 401）：Unauthorized'),
        sourceId: 'src-1',
      );
      expect(info.title, '账号或密码不对');
      expect(info.title.contains('HTTP'), isFalse);
      expect(info.message.contains('401'), isFalse);
      expect(info.detail, contains('401'));
      expect(info.sourceId, 'src-1');
      expect(info.actionLabel, '去修改');
    });
  });
}
