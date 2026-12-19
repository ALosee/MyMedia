// WebDAV protocol tests against a local mock server (replacing the old
// OpenList network tests).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/sources/webdav_client.dart';
import 'package:mymedia/data/sources/webdav_source.dart';
import 'package:mymedia/domain/media.dart';

String _multistatus(List<String> responses) {
  return '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
${responses.join('\n')}
</D:multistatus>''';
}

String _collectionResponse(String href) {
  final segments = href.split('/').where((s) => s.isNotEmpty).toList();
  final name = segments.isEmpty ? '' : Uri.decodeComponent(segments.last);
  return '''  <D:response>
    <D:href>$href</D:href>
    <D:propstat>
      <D:prop>
        <D:displayname>$name</D:displayname>
        <D:resourcetype><D:collection/></D:resourcetype>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>''';
}

String _fileResponse(
  String href, {
  required int size,
  String? modified,
  String? contentType,
}) {
  return '''  <D:response>
    <D:href>$href</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype/>
        <D:getcontentlength>$size</D:getcontentlength>
        ${modified == null ? '' : '<D:getlastmodified>$modified</D:getlastmodified>'}
        ${contentType == null ? '' : '<D:getcontenttype>$contentType</D:getcontenttype>'}
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>''';
}

void main() {
  late HttpServer server;
  late WebDavClient client;
  late WebDavSource source;
  final requests = <String>[];
  final authHeaders = <String?>[];
  final depths = <String?>[];

  String basicAuth(String user, String password) {
    return 'Basic ${base64Encode(utf8.encode('$user:$password'))}';
  }

  setUp(() async {
    requests.clear();
    authHeaders.clear();
    depths.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = '/${request.uri.pathSegments.join('/')}';
      requests.add('${request.method} $path');
      authHeaders.add(request.headers.value(HttpHeaders.authorizationHeader));
      depths.add(request.headers.value('depth'));
      final response = request.response;

      if (request.method == 'PROPFIND') {
        await request.drain<void>();
        if (request.headers.value(HttpHeaders.authorizationHeader) !=
            basicAuth('alice', 'secret')) {
          response.statusCode = HttpStatus.unauthorized;
          response.headers.set(HttpHeaders.wwwAuthenticateHeader, 'Basic realm="dav"');
          await response.close();
          return;
        }
        if (path == '/dav/Redirect/') {
          response.statusCode = HttpStatus.movedPermanently;
          response.headers.set(HttpHeaders.locationHeader, '/dav/Real/');
          await response.close();
          return;
        }
        response.statusCode = 207;
        response.headers.contentType = ContentType('application', 'xml', charset: 'utf-8');
        switch (path) {
          case '/dav/':
            response.write(
              _multistatus([
                _collectionResponse('/dav/'),
                _collectionResponse('/dav/Music/'),
                _collectionResponse('/dav/Album%20A/'),
                _fileResponse('/dav/readme.txt', size: 12),
              ]),
            );
          case '/dav/Music/':
            response.write(
              _multistatus([
                _collectionResponse('/dav/Music/'),
                _fileResponse(
                  '/dav/Music/song.flac',
                  size: 123,
                  modified: 'Wed, 01 Jan 2026 10:00:00 GMT',
                  contentType: 'audio/flac',
                ),
                _collectionResponse('/dav/Music/Album%20A/'),
                _fileResponse('/dav/Music/cover.jpg', size: 9),
              ]),
            );
          case '/dav/Music/Album A/':
            response.write(
              _multistatus([
                _collectionResponse('/dav/Music/Album%20A/'),
                _fileResponse('/dav/Music/Album%20A/01%20-%20Track.mp3', size: 321),
              ]),
            );
          case '/dav/Real/':
            response.write(
              _multistatus([
                _collectionResponse('/dav/Real/'),
                _fileResponse('/dav/Real/video.mp4', size: 77),
              ]),
            );
          default:
            response.statusCode = HttpStatus.notFound;
        }
        await response.close();
        return;
      }

      if (request.method == 'GET') {
        if (path == '/dav/Music/song.lrc') {
          if (request.headers.value(HttpHeaders.authorizationHeader) !=
              basicAuth('alice', 'secret')) {
            response.statusCode = HttpStatus.unauthorized;
          } else {
            response.write('[00:00.00]Hello');
          }
        } else if (path == '/dav/Redirect/') {
          response.statusCode = HttpStatus.movedPermanently;
          response.headers.set(HttpHeaders.locationHeader, '/dav/Redirect/');
        } else {
          response.statusCode = HttpStatus.notFound;
        }
        await response.close();
        return;
      }

      response.statusCode = HttpStatus.methodNotAllowed;
      await response.close();
    });

    client = WebDavClient(
      baseUrl: 'http://127.0.0.1:${server.port}/dav',
      username: 'alice',
      password: 'secret',
    );
    source = WebDavSource(accountId: 'acc', client: client);
  });

  tearDown(() async {
    await source.dispose();
    await server.close(force: true);
  });

  test('lists a directory with PROPFIND depth 1 and skips itself', () async {
    final entries = await client.list('/Music');
    expect(requests.last, 'PROPFIND /dav/Music/');
    expect(depths.last, '1');
    expect(authHeaders.last, basicAuth('alice', 'secret'));

    expect(entries.map((e) => e.path), [
      '/Music/Album A',
      '/Music/cover.jpg',
      '/Music/song.flac',
    ]);
    final album = entries.first;
    expect(album.isDir, isTrue);
    expect(album.name, 'Album A');

    final song = entries.firstWhere((entry) => entry.name == 'song.flac');
    expect(song.isDir, isFalse);
    expect(song.size, 123);
    expect(song.modified?.toUtc(), DateTime.utc(2026, 1, 1, 10));
    expect(song.mimeType, 'audio/flac');
  });

  test('lists root and percent-encodes folder names with spaces', () async {
    final root = await client.list('/');
    expect(requests.last, 'PROPFIND /dav/');
    expect(root.map((entry) => entry.name), ['Album A', 'Music', 'readme.txt']);

    final album = await client.list('/Music/Album A');
    expect(requests.last, 'PROPFIND /dav/Music/Album A/');
    expect(album.single.path, '/Music/Album A/01 - Track.mp3');
    expect(album.single.size, 321);
  });

  test('follows a redirect that adds the trailing slash', () async {
    final entries = await client.list('/Redirect');
    expect(requests, ['PROPFIND /dav/Redirect/', 'PROPFIND /dav/Real/']);
    expect(entries.single.path, '/Real/video.mp4');
  });

  test('source lists media items, resolves headers and reads text', () async {
    final items = await source.list('/Music');
    final types = {for (final item in items) item.name: item.type};
    expect(types['Album A'], MediaType.folder);
    expect(types['song.flac'], MediaType.audio);
    expect(types['cover.jpg'], MediaType.unknown);
    expect(items.first.accountId, 'acc');

    final song = items.firstWhere((item) => item.name == 'song.flac');
    final stream = await source.resolve(song);
    expect(
      stream.uri.toString(),
      'http://127.0.0.1:${server.port}/dav/Music/song.flac',
    );
    expect(stream.headers['Authorization'], basicAuth('alice', 'secret'));
    expect(stream.supportsRange, isTrue);
    expect(stream.expiresAt, isNull);

    final lyrics = MediaItem(
      id: 'lyrics',
      accountId: 'acc',
      path: '/Music/song.lrc',
      name: 'song.lrc',
      type: MediaType.unknown,
    );
    expect(await source.readText(lyrics), '[00:00.00]Hello');
  });

  test('search filters the current directory', () async {
    final results = await source.search('SONG', path: '/Music');
    expect(results.map((item) => item.name), ['song.flac']);
  });
}
