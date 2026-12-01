import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/openlist_api.dart';
import 'package:mymedia/domain/media.dart';

void main() {
  test('normalizes base urls', () {
    expect(
      OpenListApi.normalizeBaseUrl('192.168.1.10:5244/'),
      'http://192.168.1.10:5244',
    );
    expect(
      OpenListApi.normalizeBaseUrl('https://pan.example.com/'),
      'https://pan.example.com',
    );
  });

  test('resolves relative raw urls against the OpenList base url', () {
    final uri = OpenListApi.resolveUri(
      'http://192.168.1.10:5244',
      '/d/Music/song.flac?sign=abc',
    );
    expect(
      uri.toString(),
      'http://192.168.1.10:5244/d/Music/song.flac?sign=abc',
    );
  });

  test('splits and rebuilds OpenList addresses', () {
    final address = OpenListAddress.fromBaseUrl('http://192.168.1.10:5244/');
    expect(address.scheme, 'http');
    expect(address.host, '192.168.1.10');
    expect(address.port, 5244);
    expect(address.portText, '5244');
    expect(address.toBaseUrl(), 'http://192.168.1.10:5244');

    final https = OpenListAddress.fromBaseUrl('https://pan.example.com');
    expect(https.scheme, 'https');
    expect(https.host, 'pan.example.com');
    expect(https.port, 443);
    expect(https.toBaseUrl(), 'https://pan.example.com');
  });

  test('fills the OpenList default port only when the field is empty', () {
    final lan = OpenListAddress.fromFields(
      scheme: 'http',
      host: ' 192.168.1.10 ',
      port: '',
    );
    expect(lan.port, OpenListAddress.defaultOpenListPort);
    expect(lan.toBaseUrl(), 'http://192.168.1.10:5244');

    final proxied = OpenListAddress.fromFields(
      scheme: 'https',
      host: 'pan.example.com',
      port: '',
    );
    expect(proxied.port, isNull);
    expect(proxied.toBaseUrl(), 'https://pan.example.com');

    final custom = OpenListAddress.fromFields(
      scheme: 'https',
      host: 'pan.example.com',
      port: '8443',
    );
    expect(custom.toBaseUrl(), 'https://pan.example.com:8443');
  });

  test('compares endpoints without caring about host case', () {
    final a = OpenListAddress.fromBaseUrl('http://NAS.local:5244');
    final b = OpenListAddress.fromFields(
      scheme: 'http',
      host: 'nas.local',
      port: '5244',
    );
    expect(a.sameEndpoint(b), isTrue);
    expect(
      a.sameEndpoint(
        OpenListAddress.fromFields(
          scheme: 'http',
          host: 'nas.local',
          port: '5254',
        ),
      ),
      isFalse,
    );
  });

  test('maps OpenList entries to media items', () {
    final entry = OpenListEntry.fromJson({
      'name': '01 - 夜航.flac',
      'is_dir': false,
      'size': '12345',
      'modified': '2026-01-01 10:00:00',
    });
    final item = entry.toMediaItem('acc', '/Music/Midnight Cinema');

    expect(item.path, '/Music/Midnight Cinema/01 - 夜航.flac');
    expect(item.type, MediaType.audio);
    expect(item.size, 12345);
    expect(item.mtime, DateTime(2026, 1, 1, 10));
  });

  test('maps directories, audio and video extensions', () {
    final folder = OpenListEntry.fromJson({
      'name': 'Midnight Cinema',
      'is_dir': 1,
    });
    final video = OpenListEntry.fromJson({
      'name': 'Film.2026.2160p.HEVC.mkv',
      'is_dir': false,
      'size': '9876543210',
    });
    final text = OpenListEntry.fromJson({'name': 'cover.jpg', 'is_dir': false});

    expect(folder.toMediaItem('acc', '/Music').type, MediaType.folder);
    expect(video.toMediaItem('acc', '/Movies').type, MediaType.video);
    expect(video.toMediaItem('acc', '/Movies').size, 9876543210);
    expect(text.toMediaItem('acc', '/Music').type, MediaType.unknown);
  });
}
