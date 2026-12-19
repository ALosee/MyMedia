// WebDAV error mapping tests (replacing the old OpenList error tests).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/sources/webdav_client.dart';
import 'package:mymedia/data/source_exception.dart';

void main() {
  Future<HttpServer> serve(
    int status,
    String body, {
    ContentType? contentType,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await request.drain<void>();
      final response = request.response;
      response.statusCode = status;
      response.headers.contentType =
          contentType ?? ContentType('application', 'xml', charset: 'utf-8');
      response.write(body);
      await response.close();
    });
    return server;
  }

  Future<void> expectListError(
    HttpServer server,
    void Function(SourceException error) verify,
  ) async {
    final client = WebDavClient(
      baseUrl: 'http://127.0.0.1:${server.port}/dav',
      username: 'admin',
      password: 'wrong-password',
    );
    try {
      await client.list('/');
      fail('expected list to throw');
    } on SourceException catch (error) {
      verify(error);
    } finally {
      client.close();
      await server.close(force: true);
    }
  }

  test('maps 401 to an auth error with a login hint', () async {
    final server = await serve(401, '');
    await expectListError(server, (error) {
      expect(error, isA<SourceAuthException>());
      expect(error.statusCode, 401);
      expect(error.message, contains('HTTP 401'));
      expect(error.message, contains('用户名'));
    });
  });

  test('maps 403 to an auth error', () async {
    final server = await serve(403, 'Forbidden');
    await expectListError(server, (error) {
      expect(error, isA<SourceAuthException>());
      expect(error.message, contains('Forbidden'));
    });
  });

  test('maps 404 to an address and prefix hint', () async {
    final server = await serve(404, 'Not Found');
    await expectListError(server, (error) {
      expect(error, isA<SourceException>());
      expect(error, isNot(isA<SourceAuthException>()));
      expect(error.statusCode, 404);
      expect(error.message, contains('路径前缀'));
    });
  });

  test('explains a server without WebDAV PROPFIND', () async {
    final server = await serve(405, 'Method Not Allowed');
    await expectListError(server, (error) {
      expect(error.statusCode, 405);
      expect(error.message, contains('PROPFIND'));
      expect(error.message, contains('WebDAV'));
    });
  });

  test('maps 5xx to a server error', () async {
    final server = await serve(502, 'Bad Gateway');
    await expectListError(server, (error) {
      expect(error.statusCode, 502);
      expect(error.message, contains('WebDAV 服务器错误'));
      expect(error.message, contains('HTTP 502'));
    });
  });

  test('flags an HTML page returned with 207', () async {
    final server = await serve(
      207,
      '<!DOCTYPE html><html><body>login</body></html>',
      contentType: ContentType.html,
    );
    await expectListError(server, (error) {
      expect(error.message, contains('HTML'));
    });
  });

  test('flags malformed XML', () async {
    final server = await serve(207, '<multistatus><response>');
    await expectListError(server, (error) {
      expect(error.message, contains('无法解析'));
    });
  });

  test('reports a refused connection without leaking Dio types', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close(force: true);

    final client = WebDavClient(
      baseUrl: 'http://127.0.0.1:$port/dav',
      username: 'admin',
      password: 'secret',
    );
    try {
      await client.list('/');
      fail('expected list to throw');
    } on SourceException catch (error) {
      expect(error.message, contains('无法连接'));
      expect(error.message, isNot(contains('DioException')));
    } finally {
      client.close();
    }
  });
}
