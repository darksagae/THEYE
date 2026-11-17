import 'brokers/deriv_broker.dart';
import 'main.dart' show startForex;
import 'trading/vault.dart';

/// Build with --target lib/main_demo.dart. No ReplayBroker, fabricated prices,
/// or seeded trades are included in this launch path.
Future<void> main() {
  BrokerVault.configureNamespace('forex_terminal_deriv_demo');
  return startForex(
    broker: DerivBroker(
      endpoint: 'wss://red.derivws.com/websockets/v3',
      demoOnly: true,
    ),
    productFolder: 'ForexTerminalDerivDemo',
    buildLabel: 'DEMO ONLY',
  );
}
