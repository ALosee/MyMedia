import 'package:audio_service/audio_service.dart' as service;
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/domain/playback.dart';
import 'package:mymedia/playback/media_session.dart';

void main() {
  test('media notification exposes previous, play/pause and next', () {
    final handler = MediaSessionHandler()
      ..startTrack(
        const PlaybackMetadata(id: 'track-1', title: '夜航', artist: 'Mymedia'),
      )
      ..updateDuration(const Duration(seconds: 10))
      ..updatePlayback(
        const AudioEngineState(
          processingState: AudioProcessingState.ready,
          playing: true,
          position: Duration(seconds: 3),
        ),
      );

    final state = handler.playbackState.value;
    expect(
      state.controls.map((control) => control.action),
      [service.MediaAction.skipToPrevious, service.MediaAction.pause, service.MediaAction.skipToNext],
    );
    expect(state.androidCompactActionIndices, [0, 1, 2]);
    expect(state.playing, isTrue);
    expect(state.updatePosition, const Duration(seconds: 3));

    expect(handler.mediaItem.value?.title, '夜航');
    expect(handler.mediaItem.value?.duration, const Duration(seconds: 10));

    handler.updatePlayback(
      const AudioEngineState(
        processingState: AudioProcessingState.ready,
        playing: false,
      ),
    );
    expect(
      handler.playbackState.value.controls[1].action,
      service.MediaAction.play,
    );
  });

  test('media session forwards system commands to the player', () async {
    final handler = MediaSessionHandler();
    final target = _RecordingTarget();
    handler.target = target;
    handler.startTrack(
      const PlaybackMetadata(id: 'track-1', title: '夜航'),
    );

    await handler.play();
    await handler.pause();
    await handler.skipToNext();
    await handler.skipToPrevious();
    await handler.seek(const Duration(seconds: 5));

    expect(target.calls, [
      'play',
      'pause',
      'next',
      'previous',
      'seek:5000',
    ]);
  });

  test('stopping removes the notification but keeps the item', () async {
    final handler = MediaSessionHandler()
      ..startTrack(const PlaybackMetadata(id: 'track-1', title: '夜航'))
      ..updatePlayback(
        const AudioEngineState(
          processingState: AudioProcessingState.ready,
          playing: true,
        ),
      );

    await handler.stop();

    expect(
      handler.playbackState.value.processingState,
      service.AudioProcessingState.idle,
    );
    expect(handler.mediaItem.value?.title, '夜航');
  });
}

class _RecordingTarget implements MediaCommandTarget {
  final calls = <String>[];

  @override
  Future<void> mediaPlay() async => calls.add('play');

  @override
  Future<void> mediaPause() async => calls.add('pause');

  @override
  Future<void> mediaNext() async => calls.add('next');

  @override
  Future<void> mediaPrevious() async => calls.add('previous');

  @override
  Future<void> mediaSeek(Duration position) async =>
      calls.add('seek:${position.inMilliseconds}');

  @override
  Future<void> mediaStop() async => calls.add('stop');
}
