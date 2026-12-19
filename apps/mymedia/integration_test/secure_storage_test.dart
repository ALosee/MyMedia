import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mymedia/data/secure_token_store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('macOS legacy keychain writes and reads a secret', (tester) async {
    final store = SecureTokenStore();
    const sourceId = 'mymedia-keychain-smoke-test';

    await store.saveSecret(sourceId, 'secret-value');
    expect(await store.readSecret(sourceId), 'secret-value');

    await store.deleteSecret(sourceId);
    expect(await store.readSecret(sourceId), isNull);
  });
}
