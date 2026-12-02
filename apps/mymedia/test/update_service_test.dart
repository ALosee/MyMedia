import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/update_service.dart';

void main() {
  group('normalizeVersion', () {
    test('strips tag prefix and build metadata', () {
      expect(normalizeVersion('v0.2.0'), '0.2.0');
      expect(normalizeVersion('V1.4.2+7'), '1.4.2');
      expect(normalizeVersion('0.3.0-beta.1'), '0.3.0');
      expect(normalizeVersion('  0.1.1  '), '0.1.1');
    });
  });

  group('isNewerVersion', () {
    test('compares numeric segments', () {
      expect(isNewerVersion('0.2.0', '0.1.0'), isTrue);
      expect(isNewerVersion('0.1.1', '0.1.0'), isTrue);
      expect(isNewerVersion('1.0.0', '0.9.9'), isTrue);
      expect(isNewerVersion('0.1.0', '0.1.0'), isFalse);
      expect(isNewerVersion('0.1.0', '0.2.0'), isFalse);
      expect(isNewerVersion('0.1', '0.1.0'), isFalse);
      expect(isNewerVersion('0.1.0.1', '0.1.0'), isTrue);
    });

    test('accepts v-prefixed tags', () {
      expect(isNewerVersion('v0.2.0', '0.1.9'), isTrue);
      expect(isNewerVersion('v0.1.0', '0.1.0'), isFalse);
    });
  });

  group('pickAsset', () {
    final assets = [
      UpdateAsset(
        name: 'MyMedia-0.2.0-android-arm64-v8a.apk',
        url: _placeholder,
      ),
      UpdateAsset(
        name: 'MyMedia-0.2.0-android-universal.apk',
        url: _placeholder,
      ),
      UpdateAsset(name: 'MyMedia-0.2.0-macos.dmg', url: _placeholder),
      UpdateAsset(name: 'MyMedia-0.2.0-windows-setup.exe', url: _placeholder),
      UpdateAsset(name: 'MyMedia-0.2.0-linux-x86_64.tar.gz', url: _placeholder),
    ];

    test('prefers the universal Android APK', () {
      final asset = pickAsset(assets, UpdatePlatform.android);
      expect(asset?.name, 'MyMedia-0.2.0-android-universal.apk');
    });

    test('matches desktop installers', () {
      expect(
        pickAsset(assets, UpdatePlatform.macos)?.name,
        'MyMedia-0.2.0-macos.dmg',
      );
      expect(
        pickAsset(assets, UpdatePlatform.windows)?.name,
        'MyMedia-0.2.0-windows-setup.exe',
      );
      expect(
        pickAsset(assets, UpdatePlatform.linux)?.name,
        'MyMedia-0.2.0-linux-x86_64.tar.gz',
      );
    });

    test('returns null when no asset matches', () {
      expect(pickAsset(const [], UpdatePlatform.android), isNull);
      expect(pickAsset(assets, UpdatePlatform.unsupported), isNull);
    });
  });
}

final _placeholder = Uri.parse('https://example.com/download');
