import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/openlist_api.dart';

void main() {
  late HttpServer server;
  late OpenListApi api;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await request.drain<void>();
      final response = request.response;
      response.headers.contentType = ContentType.json;
      final auth = request.headers.value(HttpHeaders.authorizationHeader);

      switch (request.uri.path) {
        case '/api/auth/login':
          response.write(
            jsonEncode({
              'code': 200,
              'data': {'token': 'test-token'},
            }),
          );
          break;
        case '/api/fs/list':
          if (auth == 'Bearer test-token') {
            response.write(
              jsonEncode({
                'code': 200,
                'data': {
                  'content': [
                    {'name': 'Music', 'is_dir': true},
                    {
                      'name': 'song.flac',
                      'is_dir': false,
                      'size': 123,
                      'modified': '2026-01-01 10:00:00',
                    },
                  ],
                },
              }),
            );
          } else {
            response.statusCode = HttpStatus.unauthorized;
            response.write(
              jsonEncode({'code': 401, 'message': 'invalid token'}),
            );
          }
          break;
        case '/api/fs/get':
          response.write(
            jsonEncode({
              'code': 200,
              'data': {'raw_url': '/d/song.flac?sign=abc', 'size': 123},
            }),
          );
          break;
        default:
          response.statusCode = HttpStatus.notFound;
          response.write(jsonEncode({'code': 404}));
      }

      await response.close();
    });

    api = OpenListApi(baseUrl: 'http://127.0.0.1:${server.port}');
  });

  tearDown(() async {
    api.close();
    await server.close(force: true);
  });

  test(
    'logs in, falls back to Bearer auth, lists and resolves a file',
    () async {
      final token = await api.login('user', 'password');
      expect(token, 'test-token');

      final entries = await api.list('/');
      expect(entries.length, 2);
      expect(entries.first.isDir, isTrue);
      expect(entries.last.name, 'song.flac');
      expect(entries.last.size, 123);
      expect(api.authorizationValue, 'Bearer test-token');

      final info = await api.getFile('/Music/song.flac');
      expect(
        info.uri.toString(),
        'http://127.0.0.1:${server.port}/d/song.flac?sign=abc',
      );
      expect(info.size, 123);
      expect(info.expiresAt, isNotNull);
    },
  );
}
