// The old OpenList suite was replaced by WebDAV; these are the address and
// entry mapping tests for the new WebDAV client.
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/sources/webdav_client.dart';
import 'package:mymedia/domain/media.dart';

void main() {
  test('normalizes WebDAV base urls', () {
    expect(
      WebDavClient.normalizeBaseUrl('192.168.1.10:5244/dav/'),
      'http://192.168.1.10:5244/dav',
    );
    expect(
      WebDavClient.normalizeBaseUrl('https://pan.example.com/dav///'),
      'https://pan.example.com/dav',
    );
    expect(WebDavClient.normalizeBaseUrl('  '), '');
  });

  test('splits and rebuilds WebDAV addresses', () {
    final address = WebDavAddress.fromBaseUrl(
      'http://192.168.1.10:5006/dav/',
    );
    expect(address.scheme, 'http');
    expect(address.host, '192.168.1.10');
    expect(address.port, 5006);
    expect(address.path, '/dav');
    expect(address.toBaseUrl(), 'http://192.168.1.10:5006/dav');

    final https = WebDavAddress.fromBaseUrl('https://pan.example.com/dav');
    expect(https.scheme, 'https');
    expect(https.port, isNull);
    expect(https.path, '/dav');

    final root = WebDavAddress.fromBaseUrl('http://nas.local:8080');
    expect(root.path, '');
    expect(root.toBaseUrl(), 'http://nas.local:8080');
  });

  test('omits standard ports and normalizes the path prefix', () {
    final standard = WebDavAddress.fromFields(
      scheme: 'http',
      host: 'nas.local',
      port: '',
      path: 'dav/',
    );
    expect(standard.port, isNull);
    expect(standard.path, '/dav');
    expect(standard.toBaseUrl(), 'http://nas.local/dav');

    final typedDefault = WebDavAddress.fromFields(
      scheme: 'https',
      host: 'nas.local',
      port: '443',
      path: '/',
    );
    expect(typedDefault.port, isNull);
    expect(typedDefault.path, '');
    expect(typedDefault.toBaseUrl(), 'https://nas.local');

    final custom = WebDavAddress.fromFields(
      scheme: 'http',
      host: 'nas.local',
      port: '8080',
      path: '/webdav/',
    );
    expect(custom.port, 8080);
    expect(custom.path, '/webdav');
    expect(custom.toBaseUrl(), 'http://nas.local:8080/webdav');
  });

  test('compares endpoints case-insensitively', () {
    final a = WebDavAddress.fromBaseUrl('http://NAS.local:5006/dav');
    final b = WebDavAddress.fromFields(
      scheme: 'http',
      host: 'nas.local',
      port: '5006',
      path: '/dav/',
    );
    final c = WebDavAddress.fromFields(
      scheme: 'http',
      host: 'nas.local',
      port: '5006',
      path: '/other',
    );
    expect(a.sameEndpoint(b), isTrue);
    expect(a.sameEndpoint(c), isFalse);
  });

  test('builds encoded paths under the base prefix', () {
    final client = WebDavClient(
      baseUrl: 'http://nas.local:5006/dav',
      username: 'alice',
      password: 'secret',
    );
    addTearDown(client.close);

    expect(
      client.uriFor('/Music/Album A/song.flac').toString(),
      'http://nas.local:5006/dav/Music/Album%20A/song.flac',
    );
    expect(
      client.uriFor('/Music/Album A', directory: true).toString(),
      'http://nas.local:5006/dav/Music/Album%20A/',
    );
    expect(client.uriFor('/', directory: true).toString(), 'http://nas.local:5006/dav/');
    expect(
      client.uriFor('/', directory: true).pathSegments,
      ['dav', ''],
    );
    expect(client.authHeaders['Authorization'], startsWith('Basic '));
  });

  test('maps WebDAV entries to media items', () {
    final folder = WebDavEntry(name: 'Music', path: '/Music', isDir: true)
        .toMediaItem('acc');
    expect(folder.type, MediaType.folder);
    expect(folder.id, isNotEmpty);
    expect(folder.name, 'Music');
    expect(folder.path, '/Music');

    final audio = WebDavEntry(
      name: 'song.flac',
      path: '/Music/song.flac',
      isDir: false,
      size: 42,
    ).toMediaItem('acc');
    expect(audio.type, MediaType.audio);
    expect(audio.size, 42);

    final video = WebDavEntry(
      name: 'movie.mkv',
      path: '/Movies/movie.mkv',
      isDir: false,
    ).toMediaItem('acc');
    expect(video.type, MediaType.video);

    final other = WebDavEntry(
      name: 'cover.jpg',
      path: '/Music/cover.jpg',
      isDir: false,
    ).toMediaItem('acc');
    expect(other.type, MediaType.unknown);
  });
}
