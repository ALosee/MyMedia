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

  test('maps directories and audio extensions', () {
    final folder = OpenListEntry.fromJson({
      'name': 'Midnight Cinema',
      'is_dir': 1,
    });
    final text = OpenListEntry.fromJson({'name': 'cover.jpg', 'is_dir': false});

    expect(folder.toMediaItem('acc', '/Music').type, MediaType.folder);
    expect(text.toMediaItem('acc', '/Music').type, MediaType.unknown);
  });
}
