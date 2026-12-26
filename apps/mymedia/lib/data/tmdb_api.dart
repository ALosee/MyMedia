import 'package:dio/dio.dart';

/// Why a TMDB call failed, so the UI can pick the right sentence without
/// reading the technical message.
enum TmdbErrorKind { noKey, unauthorized, rateLimited, network, server }

class TmdbException implements Exception {
  TmdbException(this.message, {this.kind = TmdbErrorKind.server});

  final String message;
  final TmdbErrorKind kind;

  @override
  String toString() => message;
}

class TmdbMatch {
  const TmdbMatch({
    required this.id,
    required this.title,
    this.originalTitle,
    this.year,
    this.overview,
    this.posterPath,
    this.voteAverage,
  });

  final int id;
  final String title;
  final String? originalTitle;
  final int? year;
  final String? overview;
  final String? posterPath;
  final double? voteAverage;

  String? get posterUrl {
    final path = posterPath?.trim();
    if (path == null || path.isEmpty) return null;
    return 'https://image.tmdb.org/t/p/w500$path';
  }
}

/// Minimal TMDB client for video scraping.
///
/// Accepts both auth styles:
/// - v3 API key -> sent as the `api_key` query parameter;
/// - v4 Read Access Token (JWT) -> sent as a Bearer token.
class TmdbApi {
  TmdbApi({
    required String token,
    this.baseUrl = 'https://api.themoviedb.org/3',
    this.language = 'zh-CN',
    Dio? dio,
  }) : _token = _normalizeToken(token),
       _dio = dio ?? Dio() {
    _bearer = _token.startsWith('eyJ');
    _dio.options
      ..connectTimeout = const Duration(seconds: 10)
      ..receiveTimeout = const Duration(seconds: 20)
      ..headers['Accept'] = 'application/json';
  }

  final String baseUrl;
  final String language;
  final Dio _dio;
  final String _token;
  late final bool _bearer;

  Future<TmdbMatch?> searchMovie(String query, {int? year}) async {
    final matches = await searchMovies(query, year: year);
    return matches.isEmpty ? null : matches.first;
  }

  Future<TmdbMatch?> searchShow(String query, {int? year}) async {
    final matches = await searchShows(query, year: year);
    return matches.isEmpty ? null : matches.first;
  }

  /// All movie matches for [query], best match first. Used by the manual
  /// re-scrape picker where the user chooses the right film.
  Future<List<TmdbMatch>> searchMovies(String query, {int? year}) async {
    final body = await _get(
      'search/movie',
      queryParameters: {
        'query': query,
        'include_adult': 'false',
        if (year != null && year > 0) 'year': '$year',
      },
    );
    return _matches(
      body,
      titleKey: 'title',
      originalTitleKey: 'original_title',
      dateKey: 'release_date',
    );
  }

  /// All TV matches for [query], best match first.
  Future<List<TmdbMatch>> searchShows(String query, {int? year}) async {
    final body = await _get(
      'search/tv',
      queryParameters: {
        'query': query,
        if (year != null && year > 0) 'first_air_date_year': '$year',
      },
    );
    return _matches(
      body,
      titleKey: 'name',
      originalTitleKey: 'original_name',
      dateKey: 'first_air_date',
    );
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    required Map<String, dynamic> queryParameters,
  }) async {
    if (_token.isEmpty) {
      throw TmdbException('未配置 TMDB API Key', kind: TmdbErrorKind.noKey);
    }
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '$baseUrl/$path',
        queryParameters: {
          'language': language,
          if (!_bearer) 'api_key': _token,
          ...queryParameters,
        },
        options: Options(
          headers: _bearer ? {'Authorization': 'Bearer $_token'} : null,
        ),
      );
      return response.data ?? const {};
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401 || status == 403) {
        throw TmdbException(
          'TMDB 鉴权失败，请检查 API Key / Token',
          kind: TmdbErrorKind.unauthorized,
        );
      }
      if (status == 429) {
        throw TmdbException(
          'TMDB 请求过于频繁，请稍后再试',
          kind: TmdbErrorKind.rateLimited,
        );
      }
      throw TmdbException(
        status == null ? 'TMDB 网络请求失败' : 'TMDB 请求失败（HTTP $status）',
        kind: status == null ? TmdbErrorKind.network : TmdbErrorKind.server,
      );
    }
  }

  List<TmdbMatch> _matches(
    Map<String, dynamic> body, {
    required String titleKey,
    required String originalTitleKey,
    required String dateKey,
  }) {
    final results = body['results'];
    if (results is! List) return const [];
    final matches = <TmdbMatch>[];
    for (final entry in results) {
      if (entry is! Map) continue;
      final json = entry.map((key, value) => MapEntry(key.toString(), value));
      final id = _asInt(json['id']);
      final title = (json[titleKey] ?? json[originalTitleKey])
          ?.toString()
          .trim();
      if (id == null || title == null || title.isEmpty) continue;
      matches.add(
        TmdbMatch(
          id: id,
          title: title,
          originalTitle: json[originalTitleKey]?.toString(),
          year: _yearOf(json[dateKey]?.toString()),
          overview: json['overview']?.toString(),
          posterPath: json['poster_path']?.toString(),
          voteAverage: _asDouble(json['vote_average']),
        ),
      );
    }
    return matches;
  }

  static String _normalizeToken(String token) {
    return token.trim().replaceFirst(
      RegExp(r'^Bearer\s+', caseSensitive: false),
      '',
    );
  }

  static int? _yearOf(String? date) {
    if (date == null || date.length < 4) return null;
    return int.tryParse(date.substring(0, 4));
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  static double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  void close() => _dio.close(force: true);
}
