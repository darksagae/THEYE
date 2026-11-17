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
}
