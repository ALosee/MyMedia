import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/openlist_api.dart';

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
          contentType ?? ContentType('application', 'json', charset: 'utf-8');
      response.write(body);
      await response.close();
    });
    return server;
  }

  Future<void> expectLoginError(
    HttpServer server,
    void Function(OpenListException error) verify,
  ) async {
    final api = OpenListApi(baseUrl: 'http://127.0.0.1:${server.port}');
    try {
      await api.login('admin', 'wrong-password');
      fail('expected login to throw');
    } on OpenListException catch (error) {
      verify(error);
    } finally {
      api.close();
      await server.close(force: true);
    }
  }

  test('uses the JSON message from an OpenList error response', () async {
    final server = await serve(
      400,
      jsonEncode({'code': 400, 'message': 'password is incorrect'}),
    );
    await expectLoginError(server, (error) {
      expect(error.message, 'password is incorrect');
      expect(error.statusCode, 400);
    });
  });

  test('recovers the JSON message when the reply is served as text', () async {
    final server = await serve(
      400,
      jsonEncode({'code': 400, 'message': '2FA code is required'}),
      contentType: ContentType.text,
    );
    await expectLoginError(server, (error) {
      expect(error.message, '2FA code is required');
    });
  });

  test('explains an empty HTTP 400 instead of showing Dio text', () async {
    final server = await serve(400, '');
    await expectLoginError(server, (error) {
      expect(error.message, contains('HTTP 400'));
      expect(error.message, contains('用户名'));
      expect(error.message, isNot(contains('RequestOptions')));
    });
  });

  test('flags a webpage returned with HTTP 400', () async {
    final server = await serve(
      400,
      '<html><body><h1>400 Bad Request</h1></body></html>',
      contentType: ContentType.html,
    );
    await expectLoginError(server, (error) {
      expect(error.message, contains('HTTP 400'));
      expect(error.message, contains('HTML 网页'));
    });
  });

  test('maps an HTML 404 to a path/port hint', () async {
    final server = await serve(
      404,
      '<html><body>not found</body></html>',
      contentType: ContentType.html,
    );
    await expectLoginError(server, (error) {
      expect(error.statusCode, 404);
      expect(error.message, contains('端口'));
    });
  });

  test('keeps 401 responses as auth errors', () async {
    final server = await serve(
      401,
      jsonEncode({'code': 401, 'message': 'invalid token'}),
    );
    await expectLoginError(server, (error) {
      expect(error, isA<SourceAuthException>());
      expect(error.message, 'invalid token');
    });
  });
}
