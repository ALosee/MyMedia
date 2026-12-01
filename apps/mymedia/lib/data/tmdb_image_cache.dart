import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Downloads TMDB posters into the app support directory so the library can
/// render them offline and without auth headers.
class TmdbImageCache {
  TmdbImageCache({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  Future<String?> download(String? url, int tmdbId) async {
    if (url == null || url.isEmpty || tmdbId <= 0) return null;

    final directory = await getApplicationSupportDirectory();
    final posters = Directory(p.join(directory.path, 'video_posters'));
    if (!await posters.exists()) {
      await posters.create(recursive: true);
    }

    final file = File(p.join(posters.path, 'tmdb_$tmdbId.jpg'));
    if (await file.exists() && await file.length() > 1024) {
      return file.path;
    }

    try {
      final response = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 25),
        ),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) return null;
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  void close() => _dio.close(force: true);
}
