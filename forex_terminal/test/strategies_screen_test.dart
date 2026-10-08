import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/brokers/replay_broker.dart';
import 'package:forex_terminal/db/forex_terminal_database.dart';
import 'package:forex_terminal/screens/strategies_screen.dart';
import 'package:forex_terminal/strategies/catalog.dart';
import 'package:forex_terminal/strategies/runner.dart';
import 'package:forex_terminal/strategies/stake_rule.dart';
import 'package:forex_terminal/trading/desk.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// The Strategies tab, driven as a person would: pick one, read what it is
/// and where the limits stop it, start it, stop it.
void main() {
  setUpAll(() {
    ForexDatabase.initialiseFactory();
    Ledger.configure(
      database: () => ForexDatabase.instance.db,
      vatRate: () => 0,
    );
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('every tested strategy is listed, and the Wil Bot starts only '
      'after it has been priced and confirmed', (tester) async {
    // Fonts are not bundled in tests; a missing one is not what this checks.
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      final s = d.exceptionAsString();
      if (!s.contains('google_fonts') && !s.contains('allowRuntimeFetching')) {
        onError?.call(d);
      }
    };
    addTearDown(() => FlutterError.onError = onError);
    // About what the tab gets in the app's own 1280 x 820 window, once the
    // sidebar has its share.
    tester.view.physicalSize = const Size(1040, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final broker = _HeldBroker();
    late TradingDesk desk;
    await tester.runAsync(() async {
      ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
      await ForexDatabase.instance.close();
      Session.instance
        ..staffId = 1
        ..username = 'trader'
        ..role = 'manager';
      desk = TradingDesk(broker: broker);
      TradingDesk.use(desk);
      await desk.connect(const BrokerCredentials(appId: 'test', token: 'x'));
    });
    final runner = StrategyRunner(desk: desk);

    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump();
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StrategiesScreen(runner: runner)),
      ),
    );
    await settle();

    for (final s in strategyCatalog) {
      expect(find.text(s.name), findsWidgets, reason: s.name);
    }

    // The uploaded bot is first: what its testing found, and where the
    // default limits stop its ladder.
    expect(find.textContaining('No edge.'), findsWidgets);
    expect(
      find.text('Refused: the pause after 3 losses in a row'),
      findsOneWidget,
    );
    expect(
      find.textContaining('it stops after 3 losses in a row'),
      findsOneWidget,
    );

    // Start asks first, with the payout and the rate that breaks even.
    await tester.tap(find.text('Start'));
    await settle();
    expect(find.text('Start Wil Bot'), findsOneWidget);
    expect(find.text('Must win to break even'), findsOneWidget);
    expect(find.text('51.3%'), findsOneWidget);
    expect(broker.orders, isEmpty);

    await tester.tap(find.text('Start on the practice account'));
    await settle();
    expect(runner.isRunning, isTrue);
    expect(broker.orders, hasLength(1));
    expect(broker.orders.single.size, 0.35);
    expect(broker.orders.single.strategy, 'wil-bot');
    expect(find.text('This session'), findsOneWidget);

    // Stop waits for the contract in flight, then counts it.
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(runner.state, RunState.stopping);
    await tester.runAsync(() async => broker.release(won: true));
    await settle();
    expect(runner.isIdle, isTrue);
    expect(runner.stats!.wins, 1);
    expect(find.textContaining('Ended: Stopped by hand.'), findsOneWidget);

    // Another strategy, with its own figures.
    await tester.tap(find.text('RSI14 20/80 reversal').first);
    await settle();
    expect(find.textContaining('The best rule of round 2'), findsWidgets);
    expect(find.text('Start'), findsOneWidget);

    await tester.runAsync(() => desk.disconnect());
    await tester.pumpWidget(const SizedBox());
    runner.dispose();
  });

  testWidgets('every strategy\'s page fits the smallest window', (
    tester,
  ) async {
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      final s = d.exceptionAsString();
      if (!s.contains('google_fonts') && !s.contains('allowRuntimeFetching')) {
        onError?.call(d);
      }
    };
    addTearDown(() => FlutterError.onError = onError);
    // The app's smallest window is 1024 x 680, and the sidebar takes 280.
    tester.view.physicalSize = const Size(744, 680);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late TradingDesk desk;
    await tester.runAsync(() async {
      ForexDatabase.debugDatabasePath = inMemoryDatabasePath;
      await ForexDatabase.instance.close();
      desk = TradingDesk(broker: _HeldBroker());
      TradingDesk.use(desk);
      await desk.connect(const BrokerCredentials(appId: 'test', token: 'x'));
    });
    final runner = StrategyRunner(desk: desk);
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StrategiesScreen(runner: runner)),
      ),
    );
    await settle();
    // An overflow anywhere on a page fails the test through FlutterError.
    final list = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    for (final s in strategyCatalog) {
      final tile = find.byKey(ValueKey('strategy-${s.id}'));
      await tester.scrollUntilVisible(tile, 80, scrollable: list);
      await tester.tap(tile);
      await settle();
      expect(find.textContaining(s.verdict.substring(0, 20)), findsWidgets);
    }

    await tester.runAsync(() => desk.disconnect());
    await tester.pumpWidget(const SizedBox());
    runner.dispose();
  });
}

/// Prices at 1.95x, and holds every contract open until [release].
class _HeldBroker extends ReplayBroker {
  final orders = <OrderRequest>[];
  final _held = <String, OrderRequest>{};
  final _ended = StreamController<Settlement>.broadcast();
  final _positions = StreamController<List<Position>>.broadcast();

  @override
  bool get sizeIsStake => true;

  @override
  Stream<Settlement> settlements() => _ended.stream;

  @override
  Stream<List<Position>> positions() => _positions.stream;

  @override
  Future<Quote> quote(OrderRequest request) async => Quote(
    stake: request.size,
    currency: 'USD',
    payout: cents(request.size * 1.95),
    description: 'Rise, ${request.duration?.label ?? '5 minutes'}',
  );

  @override
  Future<OrderAck> place(OrderRequest request) async {
    orders.add(request);
    final id = 'H${orders.length}';
    _held[id] = request;
    _positions.add([
      for (final e in _held.entries)
        Position(
          brokerId: e.key,
          symbol: e.value.symbol,
          side: e.value.side,
          size: e.value.size,
          entry: e.value.size,
          openedAt: DateTime.now(),
        ),
    ]);
    return OrderAck.filled(
      brokerOrderId: id,
      positionId: id,
      price: request.size,
    );
  }

  void release({required bool won}) {
    final open = Map.of(_held);
    _held.clear();
    _positions.add(const []);
    final now = DateTime.now();
    open.forEach((id, r) {
      final back = won ? cents(r.size * 1.95) : 0.0;
      _ended.add(
        Settlement(
          brokerId: id,
          symbol: r.symbol,
          side: r.side,
          size: r.size,
          entry: r.size,
          exit: back,
          realised: cents(back - r.size),
          openedAt: now,
          closedAt: now,
        ),
      );
    });
  }
}
