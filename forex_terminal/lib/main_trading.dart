import 'brokers/deriv_broker.dart';
import 'main.dart' show startForex;
import 'trading/vault.dart';

/// Demo and real accounts, selected only by the authenticated broker account.
/// Live orders remain subject to Risk; automatic live orders need extra
/// explicit confirmation and broker-verified practice history.
Future<void> main() {
  BrokerVault.configureNamespace('forex_terminal_trading_test');
  return startForex(
    broker: DerivBroker(endpoint: 'wss://red.derivws.com/websockets/v3'),
    productFolder: 'ForexTerminalTradingTest',
    buildLabel: 'TEST BUILD',
  );
}
