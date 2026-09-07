import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

import '../brokers/broker.dart';

/// Forex Terminal's database. Core tables come from [PosCoreSchema].
///
/// One thing is deliberately absent: **the broker token**. `TheyeStorage`
/// puts this file in a visible folder on purpose so an owner can back it up,
/// and `CloudSync` mirrors tables to the company portal. A token in here
/// would be readable by anyone with the machine and again by anyone with the
/// portal. It lives in the OS keychain instead; see `lib/trading/vault.dart`.
/// What is stored here is the account id, the broker's name and whether it is
/// a practice account -- enough to show which account is attached, useless to
/// anyone who steals the file.
class ForexDatabase {
  ForexDatabase._();
  static final ForexDatabase instance = ForexDatabase._();

  static const productSalt = 'forex_terminal';

  /// Bumped whenever a table changes. Every bump needs a step in [_upgrade]
  /// *and* the same DDL in [_create] -- a desk that upgrades and one
  /// installed fresh must end up with identical schemas.
  static const schemaVersion = 1;

  Database? _db;
  static String? debugDatabasePath;

  static void initialiseFactory() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  Future<Database> get db async {
    final existing = _db;
    if (existing != null) return existing;
    initialiseFactory();
    return _db = await databaseFactory.openDatabase(
      debugDatabasePath ?? await TheyeStorage.databaseFile('forex.db'),
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onCreate: _create,
        onUpgrade: _upgrade,
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  }

  /// Drop the handle so the next [db] opens fresh.
  ///
  /// For tests, which point [debugDatabasePath] somewhere new between cases;
  /// without this the singleton would keep serving the first database it ever
  /// opened and every case after the first would see the one before it.
  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  Future<void> _create(Database d, int version) async {
    await PosCoreSchema.create(d, productSalt: productSalt);

    // What the broker offers. Refreshed on connect; kept so the watchlist
    // has names to show before the socket is up.
    await d.execute('''
      CREATE TABLE instruments(
        symbol TEXT PRIMARY KEY,
        display_name TEXT NOT NULL,
        market TEXT NOT NULL DEFAULT 'unknown',
        pip_size REAL,
        digits INTEGER,
        watched INTEGER NOT NULL DEFAULT 0)
    ''');

    // Cached bars. The chart is the one screen that must still draw with the
    // line down, and this is what lets it: the last thing seen, rather than
    // an empty panel and an apology.
    await d.execute('''
      CREATE TABLE candles(
        symbol TEXT NOT NULL,
        granularity INTEGER NOT NULL,
        at INTEGER NOT NULL,
        open REAL NOT NULL,
        high REAL NOT NULL,
        low REAL NOT NULL,
        close REAL NOT NULL,
        PRIMARY KEY (symbol, granularity, at))
    ''');

    // Every attempt, not every fill. A refused order is the row that matters
    // when somebody asks why the money did not move, so refusals are written
    // here with their reason exactly as fills are.
    await d.execute('''
      CREATE TABLE orders(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ref TEXT NOT NULL UNIQUE,
        symbol TEXT NOT NULL,
        side TEXT NOT NULL,
        size REAL NOT NULL,
        stop_loss REAL,
        take_profit REAL,
        status TEXT NOT NULL,
        broker_order_id TEXT,
        fill_price REAL,
        error TEXT,
        is_demo INTEGER NOT NULL,
        operator TEXT NOT NULL,
        sent_at TEXT NOT NULL,
        settled_at TEXT)
    ''');

    // What is open, as last reported. Mirrored from the broker rather than
    // authored here: the broker is the record, this is the copy.
    await d.execute('''
      CREATE TABLE positions(
        broker_id TEXT PRIMARY KEY,
        symbol TEXT NOT NULL,
        side TEXT NOT NULL,
        size REAL NOT NULL,
        entry REAL NOT NULL,
        current REAL,
        profit REAL,
        opened_at TEXT NOT NULL)
    ''');

    // Closed. This is the journal, and the only table the books are posted
    // from -- an open position is an opinion, a closed one is money.
    await d.execute('''
      CREATE TABLE trades(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        broker_id TEXT NOT NULL,
        symbol TEXT NOT NULL,
        side TEXT NOT NULL,
        size REAL NOT NULL,
        entry REAL NOT NULL,
        exit REAL NOT NULL,
        gross REAL NOT NULL,
        commission REAL NOT NULL DEFAULT 0,
        swap REAL NOT NULL DEFAULT 0,
        net REAL NOT NULL,
        currency TEXT NOT NULL DEFAULT 'USD',
        is_demo INTEGER NOT NULL,
        opened_at TEXT NOT NULL,
        closed_at TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '')
    ''');

    await d.execute('''
      CREATE TABLE account_snapshots(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id TEXT NOT NULL,
        currency TEXT NOT NULL,
        balance REAL NOT NULL,
        equity REAL,
        margin REAL,
        free_margin REAL,
        is_demo INTEGER NOT NULL,
        at TEXT NOT NULL)
    ''');

    // Which account is attached. Never the token -- see the class note.
    await d.execute('''
      CREATE TABLE broker_accounts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        broker TEXT NOT NULL,
        account_id TEXT NOT NULL,
        label TEXT NOT NULL DEFAULT '',
        is_demo INTEGER NOT NULL,
        last_seen_at TEXT,
        UNIQUE(broker, account_id))
    ''');

    await _createRiskLimits(d);

    await d.execute('CREATE INDEX idx_trades_closed ON trades(closed_at)');
    await d.execute('CREATE INDEX idx_orders_sent ON orders(sent_at)');
    await d.execute(
      'CREATE INDEX idx_candles_span ON candles(symbol, granularity, at)',
    );
  }

  /// A single row, id 1. There is one desk per installation, so limits are a
  /// setting rather than a table of them.
  static Future<void> _createRiskLimits(Database d) async {
    await d.execute('''
      CREATE TABLE risk_limits(
        id INTEGER PRIMARY KEY CHECK (id = 1),
        max_position_size REAL NOT NULL,
        max_open_positions INTEGER NOT NULL,
        daily_loss_cap REAL NOT NULL,
        live_armed INTEGER NOT NULL DEFAULT 0)
    ''');

    // Defaults that refuse rather than permit. A desk that has never been
    // configured should stop a large order, not wave it through: somebody
    // who has not set a limit has not decided they want none.
    await d.execute(
      'INSERT INTO risk_limits(id, max_position_size, max_open_positions, '
      'daily_loss_cap, live_armed) VALUES (1, 10, 5, 100, 0)',
    );
  }

  Future<void> _upgrade(Database d, int from, int to) async {
    // Nothing yet. The ladder starts at the first schema change after
    // release; each step calls the same static helper [_create] uses.
  }

  // ------------------------------------------------------------- instruments

  Future<void> saveInstruments(List<InstrumentInfo> list) async {
    final d = await db;
    final batch = d.batch();
    for (final i in list) {
      batch.insert(
        'instruments',
        i.toRow(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  /// Everything the broker offers, watched or not.
  ///
  /// The watchlist screen needs both: the watched set is what it shows, and
  /// the full offering is what it lets you search to add to it. Before this
  /// existed the screen had no way to know an account offered anything beyond
  /// the five pairs compiled into it.
  Future<List<InstrumentInfo>> allInstruments() async {
    final d = await db;
    final rows = await d.query('instruments', orderBy: 'symbol');
    return rows.map(InstrumentInfo.fromRow).toList();
  }

  Future<List<InstrumentInfo>> watchlist() async {
    final d = await db;
    final rows = await d.query(
      'instruments',
      where: 'watched = 1',
      orderBy: 'display_name',
    );
    return rows.map(InstrumentInfo.fromRow).toList();
  }

  Future<void> watch(String symbol, {bool watched = true}) async {
    final d = await db;
    await d.update(
      'instruments',
      {'watched': watched ? 1 : 0},
      where: 'symbol = ?',
      whereArgs: [symbol],
    );
  }

  // ----------------------------------------------------------------- candles

  Future<void> cacheCandles(
    String symbol,
    Granularity g,
    List<Candle> candles,
  ) async {
    final d = await db;
    final batch = d.batch();
    for (final c in candles) {
      batch.insert(
        'candles',
        c.toRow(symbol, g.seconds),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<Candle>> cachedCandles(
    String symbol,
    Granularity g, {
    int limit = 200,
  }) async {
    final d = await db;
    final rows = await d.query(
      'candles',
      where: 'symbol = ? AND granularity = ?',
      whereArgs: [symbol, g.seconds],
      orderBy: 'at DESC',
      limit: limit,
    );
    return rows.reversed.map(Candle.fromRow).toList();
  }

  // ------------------------------------------------------------------ orders

  /// Files the attempt before it is sent, so an order that never comes back
  /// still left a row saying it went out.
  Future<void> recordAttempt({
    required String ref,
    required OrderRequest request,
    required bool isDemo,
    required String operator,
  }) async {
    final d = await db;
    await d.insert('orders', {
      'ref': ref,
      'symbol': request.symbol,
      'side': request.side.label,
      'size': request.size,
      'stop_loss': request.stopLoss,
      'take_profit': request.takeProfit,
      'status': 'sent',
      'is_demo': isDemo ? 1 : 0,
      'operator': operator,
      'sent_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> settleAttempt(String ref, OrderAck ack) async {
    final d = await db;
    await d.update(
      'orders',
      {
        'status': ack.accepted ? 'filled' : 'refused',
        'broker_order_id': ack.brokerOrderId,
        'fill_price': ack.price,
        'error': ack.error,
        'settled_at': DateTime.now().toIso8601String(),
      },
      where: 'ref = ?',
      whereArgs: [ref],
    );
  }

  Future<List<Map<String, Object?>>> recentOrders({int limit = 100}) async =>
      (await db).query('orders', orderBy: 'sent_at DESC', limit: limit);

  // --------------------------------------------------------------- positions

  Future<void> replacePositions(List<Position> open) async {
    final d = await db;
    await d.transaction((t) async {
      await t.delete('positions');
      for (final p in open) {
        await t.insert('positions', {
          'broker_id': p.brokerId,
          'symbol': p.symbol,
          'side': p.side.label,
          'size': p.size,
          'entry': p.entry,
          'current': p.current,
          'profit': p.profit,
          'opened_at': p.openedAt.toIso8601String(),
        });
      }
    });
  }

  /// Take one position out of the mirror, because it has just been closed.
  ///
  /// The desk deletes the row itself rather than waiting for the broker to
  /// publish a shorter list. The open-position limit is counted from this
  /// table, so a close that left the row behind would keep a gone position
  /// blocking the next order for as long as the broker took to say otherwise.
  Future<void> forgetPosition(String brokerId) async {
    final d = await db;
    await d.delete('positions', where: 'broker_id = ?', whereArgs: [brokerId]);
  }

  /// What the mirror currently holds.
  ///
  /// The Positions screen reads this on open rather than waiting for the
  /// broker to publish. Without it the screen said "Nothing open" over a
  /// table with rows in it, because a broadcast stream has nothing to replay
  /// to a listener that arrives after the event -- which is every listener,
  /// on every tab switch.
  Future<List<Position>> openPositions() async {
    final d = await db;
    final rows = await d.query('positions', orderBy: 'opened_at DESC');
    return [
      for (final r in rows)
        Position(
          brokerId: r['broker_id'] as String,
          symbol: r['symbol'] as String,
          side: (r['side'] as String) == Side.sell.label ? Side.sell : Side.buy,
          size: (r['size'] as num).toDouble(),
          entry: (r['entry'] as num).toDouble(),
          current: (r['current'] as num?)?.toDouble(),
          profit: (r['profit'] as num?)?.toDouble(),
          openedAt: DateTime.parse(r['opened_at'] as String),
        ),
    ];
  }

  Future<int> openPositionCount() async {
    final d = await db;
    final r = await d.rawQuery('SELECT COUNT(*) AS n FROM positions');
    return (r.first['n'] as int?) ?? 0;
  }

  // ------------------------------------------------------------------ trades

  Future<List<Map<String, Object?>>> journal({int limit = 200}) async =>
      (await db).query('trades', orderBy: 'closed_at DESC', limit: limit);

  /// File a closed trade and put it in the books.
  ///
  /// The estate's pattern, in the database method rather than the screen:
  /// domain row, then [Ledger.post], then [PosCoreSchema.audit]. Doing it
  /// here is what makes the shared Books screen work with no code of its own
  /// — the trial balance reads journal lines, and it does not care that these
  /// ones came from a trade rather than a sale.
  ///
  /// **Only demo trades stay out of the books.** Practice money is not money,
  /// and posting it would put a number in the owner's profit and loss that no
  /// bank statement will ever agree with.
  Future<int> recordTrade({
    required String brokerId,
    required String symbol,
    required Side side,
    required double size,
    required double entry,
    required double exit,
    required double net,
    required bool isDemo,
    required DateTime openedAt,
    required String operator,
    double commission = 0,
    double swap = 0,
    String currency = 'USD',
    String note = '',
  }) async {
    final d = await db;
    final closedAt = DateTime.now();
    final gross = net + commission + swap;

    final id = await d.insert('trades', {
      'broker_id': brokerId,
      'symbol': symbol,
      'side': side.label,
      'size': size,
      'entry': entry,
      'exit': exit,
      'gross': gross,
      'commission': commission,
      'swap': swap,
      'net': net,
      'currency': currency,
      'is_demo': isDemo ? 1 : 0,
      'opened_at': openedAt.toIso8601String(),
      'closed_at': closedAt.toIso8601String(),
      'note': note,
    });

    if (!isDemo) {
      // A win is money arriving; a loss is money spent. Both are one pair of
      // legs, and the pair is chosen by the sign rather than by two different
      // code paths, so a zero cannot fall between them.
      final lines = net >= 0
          ? [
              {'account': Ledger.cash, 'debit': net, 'credit': 0.0},
              {'account': Ledger.salesRevenue, 'debit': 0.0, 'credit': net},
            ]
          : [
              {
                'account': Ledger.operatingExpense,
                'debit': -net,
                'credit': 0.0,
              },
              {'account': Ledger.cash, 'debit': 0.0, 'credit': -net},
            ];

      // Costs are their own legs rather than being netted into the result,
      // so a desk that is profitable before commission and unprofitable
      // after it can see which of the two it is.
      if (commission + swap > 0) {
        lines.addAll([
          {
            'account': Ledger.operatingExpense,
            'debit': commission + swap,
            'credit': 0.0,
          },
          {'account': Ledger.cash, 'debit': 0.0, 'credit': commission + swap},
        ]);
      }

      await Ledger.post(
        type: 'trade',
        ref: brokerId,
        memo: '${side.label} $size $symbol',
        operator: operator,
        lines: lines,
      );
    }

    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: 'trade-closed',
      details:
          '$brokerId ${side.label} $size $symbol '
          'in $entry out $exit net ${net.toStringAsFixed(2)}'
          '${isDemo ? ' (practice, not posted)' : ''}',
    );
    return id;
  }

  /// Everything realised since midnight, which is what the daily loss cap is
  /// measured against. Demo trades are excluded: a practice loss must not
  /// stop a live order, and a practice win must not permit one.
  Future<double> realisedToday({bool demo = false}) async {
    final d = await db;
    final since = DateTime.now();
    final midnight = DateTime(
      since.year,
      since.month,
      since.day,
    ).toIso8601String();
    final r = await d.rawQuery(
      'SELECT COALESCE(SUM(net), 0) AS net FROM trades '
      'WHERE closed_at >= ? AND is_demo = ?',
      [midnight, demo ? 1 : 0],
    );
    return ((r.first['net'] as num?) ?? 0).toDouble();
  }

  // -------------------------------------------------------------------- risk

  Future<RiskLimits> limits() async {
    final d = await db;
    final r = await d.query('risk_limits', where: 'id = 1');
    if (r.isEmpty) return const RiskLimits();
    final row = r.first;
    return RiskLimits(
      maxPositionSize: (row['max_position_size'] as num).toDouble(),
      maxOpenPositions: row['max_open_positions'] as int,
      dailyLossCap: (row['daily_loss_cap'] as num).toDouble(),
      liveArmed: (row['live_armed'] as int) == 1,
    );
  }

  Future<void> saveLimits(RiskLimits l, {required String operator}) async {
    final d = await db;
    await d.update('risk_limits', {
      'max_position_size': l.maxPositionSize,
      'max_open_positions': l.maxOpenPositions,
      'daily_loss_cap': l.dailyLossCap,
      'live_armed': l.liveArmed ? 1 : 0,
    }, where: 'id = 1');
    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: 'risk-limits-changed',
      details:
          'size ${l.maxPositionSize}, open ${l.maxOpenPositions}, '
          'cap ${l.dailyLossCap}, live ${l.liveArmed}',
    );
  }

  // -------------------------------------------------------------- the broker

  Future<void> rememberAccount(String broker, AccountSnapshot a) async {
    final d = await db;
    await d.insert('broker_accounts', {
      'broker': broker,
      'account_id': a.accountId,
      'is_demo': a.isDemo ? 1 : 0,
      'last_seen_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await d.insert('account_snapshots', {
      'account_id': a.accountId,
      'currency': a.currency,
      'balance': a.balance,
      'equity': a.equity,
      'margin': a.margin,
      'free_margin': a.freeMargin,
      'is_demo': a.isDemo ? 1 : 0,
      'at': DateTime.now().toIso8601String(),
    });
  }

  Future<Map<String, Object?>?> lastAccount() async {
    final d = await db;
    final r = await d.query('account_snapshots', orderBy: 'at DESC', limit: 1);
    return r.isEmpty ? null : r.first;
  }
}

/// What the desk will not do, whatever the screen asks for.
class RiskLimits {
  const RiskLimits({
    this.maxPositionSize = 10,
    this.maxOpenPositions = 5,
    this.dailyLossCap = 100,
    this.liveArmed = false,
  });

  final double maxPositionSize;
  final int maxOpenPositions;

  /// A positive number. Trading stops for the day once realised losses reach
  /// it -- stored positive and compared against a negative sum, because a
  /// limit that could be entered as a negative is a limit somebody will one
  /// day enter as a positive and disable.
  final double dailyLossCap;

  /// Whether live trading has been deliberately armed. False is the state
  /// every installation starts in and returns to on a fresh setup.
  final bool liveArmed;

  RiskLimits copyWith({
    double? maxPositionSize,
    int? maxOpenPositions,
    double? dailyLossCap,
    bool? liveArmed,
  }) => RiskLimits(
    maxPositionSize: maxPositionSize ?? this.maxPositionSize,
    maxOpenPositions: maxOpenPositions ?? this.maxOpenPositions,
    dailyLossCap: dailyLossCap ?? this.dailyLossCap,
    liveArmed: liveArmed ?? this.liveArmed,
  );
}
