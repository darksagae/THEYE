import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/trading/vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'demo credentials cannot overwrite or delete production credentials',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      BrokerVault.configureNamespace('forex_terminal');
      await BrokerVault().save(
        const BrokerCredentials(appId: 'production', token: 'fake-production'),
      );
      BrokerVault.configureNamespace('forex_terminal_deriv_demo');
      expect(await BrokerVault().read(), isNull);
      await BrokerVault().save(
        const BrokerCredentials(appId: 'demo', token: 'fake-demo'),
      );
      expect((await BrokerVault().read())!.appId, 'demo');
      await BrokerVault().forget();
      BrokerVault.configureNamespace('forex_terminal');
      expect((await BrokerVault().read())!.token, 'fake-production');
    },
  );
  test(
    'PAT mode and selected account survive secure storage without changing legacy defaults',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      BrokerVault.configureNamespace('test_pat');
      final vault = BrokerVault();
      await vault.save(
        const BrokerCredentials(
          appId: '123',
          token: 'fake',
          usePat: true,
          demo: false,
          accountId: 'ROT123',
        ),
      );
      final saved = (await vault.read())!;
      expect(saved.usePat, isTrue);
      expect(saved.demo, isFalse);
      expect(saved.accountId, 'ROT123');
      await vault.forget();
      expect(await vault.read(), isNull);
    },
  );
}
