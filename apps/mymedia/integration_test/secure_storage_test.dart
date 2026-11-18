import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mymedia/data/secure_token_store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('macOS legacy keychain writes and reads a token', (tester) async {
    final store = SecureTokenStore();
    const sourceId = 'mymedia-keychain-smoke-test';

    await store.saveToken(sourceId, 'token-value');
    expect(await store.readToken(sourceId), 'token-value');

    await store.deleteToken(sourceId);
    expect(await store.readToken(sourceId), isNull);
  });
}
