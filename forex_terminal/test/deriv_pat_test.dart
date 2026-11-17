import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/brokers/deriv_broker.dart';
import 'package:forex_terminal/brokers/deriv_pat.dart';
import 'support/fake_deriv.dart';

void main() {
  const credentials = BrokerCredentials(
    appId: '123',
    token: 'fake-private-token',
    usePat: true,
  );
  Map<String, dynamic> account(String id, String type) => {
    'account_id': id,
    'account_type': type,
    'status': 'active',
    'currency': 'USD',
    'balance': 1000,
  };
  late List<Map<String, dynamic>> accounts;
  late List<String> paths;
  late String mode;
  Future<Map<String, dynamic>> rest(
    String method,
    Uri uri,
    Map<String, String> headers,
  ) async {
    expect(headers['Authorization'], 'Bearer fake-private-token');
    expect(headers['Deriv-App-ID'], '123');
    expect(uri.scheme, 'https');
    expect(uri.host, 'api.derivws.com');
    paths.add('$method ${uri.path}');
    if (method == 'GET') return {'data': accounts};
    return {
      'data': {
        'url':
            'wss://api.derivws.com/trading/v1/options/ws/$mode?otp=fake-once',
      },
    };
  }

  setUp(() {
    accounts = [account('DOT1', 'demo'), account('ROT1', 'real')];
    paths = [];
    mode = 'demo';
  });
  test(
    'selects demo by default and passes PAT headers over REST only',
    () async {
      final s = await DerivPatSession.open(credentials, request: rest);
      expect(s.account.accountId, 'DOT1');
      expect(s.account.isDemo, isTrue);
      expect(paths, [
        'GET /trading/v1/options/accounts',
        'POST /trading/v1/options/accounts/DOT1/otp',
      ]);
      expect(s.url.queryParameters.keys, ['otp']);
    },
  );
  test('real mode is explicit and selected from broker metadata', () async {
    mode = 'real';
    final s = await DerivPatSession.open(
      const BrokerCredentials(
        appId: '123',
        token: 'fake-private-token',
        usePat: true,
        demo: false,
      ),
      request: rest,
    );
    expect(s.account.accountId, 'ROT1');
    expect(s.account.isDemo, isFalse);
  });
  test('never substitutes a real account for a missing demo', () async {
    accounts.removeAt(0);
    await expectLater(
      DerivPatSession.open(credentials, request: rest),
      throwsA(isA<BrokerException>()),
    );
    expect(paths, hasLength(1));
  });
  test('multiple matching accounts require an exact account ID', () async {
    accounts.add(account('DOT2', 'demo'));
    await expectLater(
      DerivPatSession.open(credentials, request: rest),
      throwsA(isA<BrokerException>()),
    );
    final s = await DerivPatSession.open(
      const BrokerCredentials(
        appId: '123',
        token: 'fake-private-token',
        usePat: true,
        accountId: 'DOT2',
      ),
      request: rest,
    );
    expect(s.account.accountId, 'DOT2');
  });
  test('rejects OTP URL for a different mode or destination', () async {
    mode = 'real';
    await expectLater(
      DerivPatSession.open(credentials, request: rest),
      throwsA(isA<BrokerException>()),
    );
    for (final url in [
      'wss://attacker.invalid/trading/v1/options/ws/demo?otp=x',
      'https://api.derivws.com/trading/v1/options/ws/demo?otp=x',
      'wss://api.derivws.com/trading/v1/options/ws/demo',
    ]) {
      await expectLater(
        DerivPatSession.open(
          credentials,
          request: (m, u, h) async => m == 'GET'
              ? {'data': accounts}
              : {
                  'data': {'url': url},
                },
        ),
        throwsA(isA<BrokerException>()),
      );
    }
  });
  test('suspended accounts and incomplete metadata cannot connect', () async {
    for (final bad in [
      {'status': 'disabled'},
      {'balance': 'NaN'},
      {'account_type': 'unknown'},
      {'currency': ''},
    ]) {
      accounts = [
        {...account('DOT1', 'demo'), ...bad},
      ];
      await expectLater(
        DerivPatSession.open(credentials, request: rest),
        throwsA(isA<BrokerException>()),
      );
    }
  });
  test(
    'OTP websocket connects without a legacy authorize and parses current schema',
    () async {
      final api = FakeDeriv()..currentApi = true;
      final requests = <Map<String, Object?>>[];
      api.onRequest = requests.add;
      Uri? connected;
      final broker = DerivBroker(
        restCall: rest,
        connectTo: (uri) {
          connected = uri;
          return api.socket();
        },
        sweepInterval: const Duration(hours: 1),
      );
      try {
        final a = await broker.connect(credentials);
        expect(a.accountId, 'DOT1');
        expect(a.isDemo, isTrue);
        expect(a.balance, 1000);
        expect(connected!.path, endsWith('/demo'));
        expect(requests.any((r) => r.containsKey('authorize')), isFalse);
        final symbols = await broker.instruments();
        expect(symbols.single.symbol, 'frxEURUSD');
        expect(symbols.single.displayName, 'EUR/USD');
        expect(symbols.single.pipSize, .0001);
        const request = OrderRequest(
          symbol: 'frxEURUSD',
          side: Side.buy,
          size: 1,
        );
        final q = await broker.quote(request);
        expect(q.payout, 1.9);
        expect(requests.last['underlying_symbol'], 'frxEURUSD');
        expect(requests.last.containsKey('symbol'), isFalse);
        final ack = await broker.place(request);
        expect(ack.accepted, isTrue, reason: ack.error);
        final positions = await broker.refreshPositions();
        expect(positions.single.size, 1);
        expect(positions.single.symbol, 'frxEURUSD');
        final settled = broker.settlements().first;
        api.expire(int.parse(ack.positionId!), won: true);
        await broker.sweep();
        final result = await settled;
        expect(result.realised, closeTo(.9, 1e-9));
        expect(result.symbol, 'frxEURUSD');
      } finally {
        await broker.disconnect();
      }
    },
  );
  test(
    'demo-only distribution rejects real PAT selection before REST',
    () async {
      final broker = DerivBroker(demoOnly: true, restCall: rest);
      await expectLater(
        broker.connect(
          const BrokerCredentials(
            appId: '123',
            token: 'fake-private-token',
            usePat: true,
            demo: false,
          ),
        ),
        throwsA(isA<BrokerException>()),
      );
      expect(paths, isEmpty);
      expect(broker.isConnected, isFalse);
    },
  );
}
