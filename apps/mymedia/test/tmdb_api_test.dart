import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/tmdb_api.dart';

void main() {
  late HttpServer server;
  late String baseUrl;
  String? lastAuth;
  String? lastApiKey;
  String? lastLanguage;
  String? lastYear;

  setUp(() async {
    lastAuth = null;
    lastApiKey = null;
    lastLanguage = null;
    lastYear = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}/3';
    server.listen((request) async {
      await request.drain<void>();
      final response = request.response;
      response.headers.contentType = ContentType.json;
      final path = request.uri.path;
      lastAuth = request.headers.value(HttpHeaders.authorizationHeader);
      lastApiKey = request.uri.queryParameters['api_key'];
      lastLanguage = request.uri.queryParameters['language'];
      lastYear = request.uri.queryParameters['year'];

      if (path.endsWith('/search/movie')) {
        if (request.uri.queryParameters['query'] != 'Inception') {
          response.statusCode = HttpStatus.badRequest;
          response.write(jsonEncode({'status_message': 'bad query'}));
        } else if (request.headers.value(HttpHeaders.authorizationHeader) ==
                null &&
            request.uri.queryParameters['api_key'] == null) {
          response.statusCode = HttpStatus.unauthorized;
          response.write(jsonEncode({'status_message': 'auth required'}));
        } else {
          response.write(
            jsonEncode({
              'results': [
                {
                  'id': 27205,
                  'title': '盗梦空间',
                  'original_title': 'Inception',
                  'release_date': '2010-07-15',
                  'overview': '梦境窃贼的故事',
                  'poster_path': '/inception.jpg',
                  'vote_average': 8.4,
                },
              ],
            }),
          );
        }
      } else if (path.endsWith('/search/tv')) {
        response.write(
          jsonEncode({
            'results': [
              {
                'id': 1396,
                'name': '绝命毒师',
                'original_name': 'Breaking Bad',
                'first_air_date': '2008-01-20',
                'overview': '化学老师的故事',
                'poster_path': '/bb.jpg',
                'vote_average': 8.9,
              },
            ],
          }),
        );
      } else {
        response.statusCode = HttpStatus.notFound;
        response.write(jsonEncode({'status_message': 'not found'}));
      }

      await response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  test('searches movies with a v3 API key', () async {
    final api = TmdbApi(token: 'abc123', baseUrl: baseUrl);
    addTearDown(api.close);

    final match = await api.searchMovie('Inception', year: 2010);

    expect(match, isNotNull);
    expect(match!.id, 27205);
    expect(match.title, '盗梦空间');
    expect(match.originalTitle, 'Inception');
    expect(match.year, 2010);
    expect(match.overview, '梦境窃贼的故事');
    expect(match.posterUrl, 'https://image.tmdb.org/t/p/w500/inception.jpg');
    expect(lastApiKey, 'abc123');
    expect(lastAuth, isNull);
    expect(lastLanguage, 'zh-CN');
    expect(lastYear, '2010');
  });

  test('searches shows with a v4 Bearer token', () async {
    const token = 'eyJhbGciOiJIUzI1NiJ9.payload.signature';
    final api = TmdbApi(token: token, baseUrl: baseUrl);
    addTearDown(api.close);

    final match = await api.searchShow('Breaking Bad');

    expect(match, isNotNull);
    expect(match!.id, 1396);
    expect(match.title, '绝命毒师');
    expect(match.year, 2008);
    expect(match.posterPath, '/bb.jpg');
    expect(lastAuth, 'Bearer $token');
    expect(lastApiKey, isNull);
    expect(lastLanguage, 'zh-CN');
  });

  test('maps an auth failure to a friendly TMDB error', () async {
    final api = TmdbApi(token: '', baseUrl: baseUrl);
    addTearDown(api.close);

    expect(
      () => api.searchMovie('Inception'),
      throwsA(
        isA<TmdbException>().having(
          (error) => error.message,
          'message',
          contains('未配置'),
        ),
      ),
    );
  });
}
