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
      UpdateAsset(name: 'MyMedia-0.2.0-android-arm64.apk', url: _placeholder),
      UpdateAsset(name: 'MyMedia-0.2.0-android-armv7.apk', url: _placeholder),
      UpdateAsset(name: 'MyMedia-0.2.0-android-x86_64.apk', url: _placeholder),
      UpdateAsset(name: 'MyMedia-0.2.0-macos-universal.dmg', url: _placeholder),
      UpdateAsset(
        name: 'MyMedia-0.2.0-windows-x64-setup.exe',
        url: _placeholder,
      ),
      UpdateAsset(name: 'MyMedia-0.2.0-linux-x86_64.tar.gz', url: _placeholder),
    ];

    test('picks the Android APK matching the running ABI', () {
      expect(
        pickAsset(assets, UpdatePlatform.android, androidAbi: 'arm64')?.name,
        'MyMedia-0.2.0-android-arm64.apk',
      );
      expect(
        pickAsset(assets, UpdatePlatform.android, androidAbi: 'armv7')?.name,
        'MyMedia-0.2.0-android-armv7.apk',
      );
      expect(
        pickAsset(assets, UpdatePlatform.android, androidAbi: 'x86_64')?.name,
        'MyMedia-0.2.0-android-x86_64.apk',
      );
    });

    test('does not fall back to another ABI', () {
      expect(
        pickAsset(assets, UpdatePlatform.android, androidAbi: 'x86'),
        isNull,
      );
      expect(
        pickAsset(assets, UpdatePlatform.android, androidAbi: 'arm64-v8a'),
        isNull,
      );
    });

    test('matches desktop installers', () {
      expect(
        pickAsset(assets, UpdatePlatform.macos)?.name,
        'MyMedia-0.2.0-macos-universal.dmg',
      );
      expect(
        pickAsset(assets, UpdatePlatform.windows)?.name,
        'MyMedia-0.2.0-windows-x64-setup.exe',
      );
      expect(
        pickAsset(assets, UpdatePlatform.linux)?.name,
        'MyMedia-0.2.0-linux-x86_64.tar.gz',
      );
    });

    test('returns null when no asset matches', () {
      expect(pickAsset(const [], UpdatePlatform.android), isNull);
      expect(pickAsset(assets, UpdatePlatform.android), isNull);
      expect(pickAsset(assets, UpdatePlatform.unsupported), isNull);
    });
  });
}

final _placeholder = Uri.parse('https://example.com/download');
