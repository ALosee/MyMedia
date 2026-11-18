import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/resolver_cache.dart';
import 'package:mymedia/domain/media.dart';

void main() {
  test('caches until the TTL and refreshes afterwards', () async {
    var now = DateTime(2026, 1, 1, 12);
    var calls = 0;
    final cache = ResolverCache(now: () => now);

    Future<StreamInfo> resolve() async {
      calls++;
      return StreamInfo(
        uri: Uri.parse('https://example.com/stream/$calls'),
        expiresAt: now.add(const Duration(minutes: 10)),
      );
    }

    final first = await cache.get('track', resolve);
    final second = await cache.get('track', resolve);
    expect(calls, 1);
    expect(second.uri, first.uri);

    now = now.add(const Duration(minutes: 6));
    final third = await cache.get('track', resolve);
    expect(calls, 2);
    expect(third.uri, isNot(first.uri));
  });

  test('invalidate forces a refresh', () async {
    var calls = 0;
    final cache = ResolverCache();

    Future<StreamInfo> resolve() async {
      calls++;
      return StreamInfo(uri: Uri.parse('https://example.com/$calls'));
    }

    await cache.get('a', resolve);
    await cache.get('a', resolve);
    expect(calls, 1);

    cache.invalidate('a');
    await cache.get('a', resolve);
    expect(calls, 2);
  });
}
