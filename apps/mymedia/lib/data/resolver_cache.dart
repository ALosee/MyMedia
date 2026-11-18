import '../domain/media.dart';

class ResolverCache {
  ResolverCache({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Map<String, _ResolvedEntry> _entries = {};

  Future<StreamInfo> get(
    String key,
    Future<StreamInfo> Function() resolve,
  ) async {
    final now = _now();
    final existing = _entries[key];
    if (existing != null && existing.expiresAt.isAfter(now)) {
      return existing.value;
    }

    final value = await resolve();
    final ttl = value.expiresAt == null
        ? const Duration(minutes: 30)
        : value.expiresAt!.difference(now) - const Duration(minutes: 5);
    final safeTtl = ttl.isNegative ? const Duration(minutes: 1) : ttl;
    _entries[key] = _ResolvedEntry(value, now.add(safeTtl));
    return value;
  }

  void invalidate(String key) => _entries.remove(key);

  void clear() => _entries.clear();
}

class _ResolvedEntry {
  const _ResolvedEntry(this.value, this.expiresAt);

  final StreamInfo value;
  final DateTime expiresAt;
}
