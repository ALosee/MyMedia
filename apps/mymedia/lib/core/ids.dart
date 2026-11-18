import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Stable, deterministic id for a media entry.
String stableMediaId(String accountId, String path) {
  return sha1.convert(utf8.encode('$accountId::$path')).toString();
}

String newLocalId(String prefix) {
  return '$prefix-${DateTime.now().microsecondsSinceEpoch}';
}
