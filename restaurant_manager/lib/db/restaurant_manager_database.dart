import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// Restaurant Management's database. Core tables come from [PosCoreSchema].
class RestaurantDatabase {
  RestaurantDatabase._();
  static final RestaurantDatabase instance = RestaurantDatabase._();

  static const productSalt = 'restaurant_manager';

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
      debugDatabasePath ?? await TheyeStorage.databaseFile('restaurant.db'),
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: _create,
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  }

  Future<void> _create(Database d, int version) async {
    await PosCoreSchema.create(d, productSalt: productSalt);

    await d.execute('''
      CREATE TABLE tables_(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        label TEXT NOT NULL UNIQUE,
        seats INTEGER NOT NULL DEFAULT 2)
    ''');

    await d.execute('''
      CREATE TABLE menu_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'general',
        price REAL NOT NULL,
        available INTEGER NOT NULL DEFAULT 1)
    ''');

    await d.execute('''
      CREATE TABLE orders(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ticket_no TEXT NOT NULL UNIQUE,
        table_id INTEGER REFERENCES tables_(id),
        kind TEXT NOT NULL CHECK(kind IN ('dine_in','takeaway','delivery')),
        status TEXT NOT NULL CHECK(status IN ('open','sent','ready','served','paid','void')),
        opened_at TEXT NOT NULL,
        closed_at TEXT,
        operator TEXT NOT NULL)
    ''');

    await d.execute('''
      CREATE TABLE order_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id INTEGER NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
        menu_item_id INTEGER NOT NULL REFERENCES menu_items(id),
        name TEXT NOT NULL,        -- copied, so a later menu edit cannot rewrite history
        unit_price REAL NOT NULL,  -- ditto for the price
        quantity REAL NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        state TEXT NOT NULL CHECK(state IN ('pending','cooking','done')))
    ''');

    await d.execute('''
      CREATE TABLE order_payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id INTEGER NOT NULL REFERENCES orders(id),
        amount REAL NOT NULL,
        method TEXT NOT NULL CHECK(method IN ('cash','mobile','bank')),
        at TEXT NOT NULL)
    ''');

    await d.execute('CREATE INDEX idx_order_items_order ON order_items(order_id)');
    await d.execute('CREATE INDEX idx_orders_status ON orders(status)');
  }

  /// How an order kind should read on screen.
  ///
  /// The stored values are snake_case identifiers ('dine_in'), which were
  /// leaking straight onto the order terminal and every kitchen ticket. Staff
  /// should never be shown a database enum.
  static String kindLabel(String kind) => switch (kind) {
    'dine_in' => 'Dine in',
    'takeaway' => 'Takeaway',
    'delivery' => 'Delivery',
    _ => kind,
  };

  /// How an order's status should read on screen.
  ///
  /// Same reason as [kindLabel]: the order terminal was printing the raw
  /// column value into a chip, so a waiter glancing at the list saw 'sent'
  /// rather than being told the food is waiting at the pass.
  static String statusLabel(String status) => switch (status) {
    'open' => 'Building',
    'sent' => 'With kitchen',
    'ready' => 'Ready to collect',
    'served' => 'At the table',
    'paid' => 'Paid',
    'void' => 'Voided',
    _ => status,
  };

  Future<String> _nextTicketNo() async {
    final d = await db;
    final t = DateTime.now();
    final stamp =
        '${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}';
    final rows = await d.rawQuery(
      'SELECT COUNT(*) AS n FROM orders WHERE ticket_no LIKE ?',
      ['T-$stamp-%'],
    );
    final n = ((rows.first['n'] ?? 0) as int) + 1;
    return 'T-$stamp-${n.toString().padLeft(4, '0')}';
  }

  Future<int> addTable(String label, {int seats = 2}) async {
    if (label.trim().isEmpty) throw ArgumentError('Table needs a label');
    return (await db).insert('tables_', {
      'label': label.trim(),
      'seats': seats,
    });
  }

  Future<List<Map<String, Object?>>> tables() async =>
      (await db).query('tables_', orderBy: 'label');

  Future<int> addMenuItem(String name, double price, {String category = 'general'}) async {
    if (name.trim().isEmpty) throw ArgumentError('Menu item needs a name');
    if (price < 0) throw ArgumentError('Price cannot be negative');
    return (await db).insert('menu_items', {
      'name': name.trim(),
      'category': category,
      'price': price,
      'available': 1,
    });
  }

  Future<List<Map<String, Object?>>> menu({bool availableOnly = true}) async =>
      (await db).query(
        'menu_items',
        where: availableOnly ? 'available = 1' : null,
        orderBy: 'category, name',
      );

  /// "86" an item — the kitchen's word for having run out of it.
  ///
  /// The column has existed since the first schema with nothing able to set
  /// it, which meant the only way to stop selling the fish was to delete it
  /// from the menu and retype it in the morning — taking its price and its
  /// history with it.
  ///
  /// Only affects what can be *ordered from now on*. Lines already on a ticket
  /// keep their copied name and price, so 86'ing something mid-service never
  /// changes a bill that is already open.
  Future<void> setMenuItemAvailable(int menuItemId, bool available) async {
    await (await db).update(
      'menu_items',
      {'available': available ? 1 : 0},
      where: 'id = ?',
      whereArgs: [menuItemId],
    );
  }

  Future<({int orderId, String ticketNo})> openOrder({
    int? tableId,
    String kind = 'dine_in',
    required String operator,
  }) async {
    final d = await db;
    final ticketNo = await _nextTicketNo();
    final id = await d.insert('orders', {
      'ticket_no': ticketNo,
      'table_id': tableId,
      'kind': kind,
      'status': 'open',
      'opened_at': DateTime.now().toIso8601String(),
      'operator': operator,
    });
    return (orderId: id, ticketNo: ticketNo);
  }

  /// Adds a line. Name and price are **copied onto the line**, not referenced.
  /// Editing the menu tomorrow must not silently rewrite what a customer was
  /// charged today.
  Future<int> addLine({
    required int orderId,
    required int menuItemId,
    double quantity = 1,
    String note = '',
  }) async {
    if (quantity <= 0) throw ArgumentError('Quantity must be more than zero');
    final d = await db;

    final order = await d.query(
      'orders',
      where: 'id = ?',
      whereArgs: [orderId],
      limit: 1,
    );
    if (order.isEmpty) throw ArgumentError('No such order');
    if (order.first['status'] == 'paid') {
      throw ArgumentError('That order is already paid');
    }

    final item = await d.query(
      'menu_items',
      where: 'id = ?',
      whereArgs: [menuItemId],
      limit: 1,
    );
    if (item.isEmpty) throw ArgumentError('No such menu item');

    return d.insert('order_items', {
      'order_id': orderId,
      'menu_item_id': menuItemId,
      'name': item.first['name'],
      'unit_price': item.first['price'],
      'quantity': quantity,
      'note': note.trim(),
      'state': 'pending',
    });
  }

  Future<double> orderTotal(int orderId) async {
    final rows = await (await db).rawQuery(
      'SELECT COALESCE(SUM(unit_price * quantity), 0) AS t '
      'FROM order_items WHERE order_id = ?',
      [orderId],
    );
    return ((rows.first['t'] ?? 0) as num).toDouble();
  }

  /// Sends the order to the kitchen. This is the moment the ticket becomes the
  /// kitchen's problem rather than the waiter's.
  Future<void> sendToKitchen(int orderId) async {
    final d = await db;
    final lines = await d.query(
      'order_items',
      where: 'order_id = ?',
      whereArgs: [orderId],
    );
    if (lines.isEmpty) {
      throw ArgumentError('Nothing on that ticket to send');
    }
    await d.update(
      'order_items',
      {'state': 'cooking'},
      where: 'order_id = ? AND state = ?',
      whereArgs: [orderId, 'pending'],
    );
    await d.update(
      'orders',
      {'status': 'sent'},
      where: 'id = ?',
      whereArgs: [orderId],
    );
  }

  Future<void> setLineState(int lineId, String state) async {
    final d = await db;
    await d.update(
      'order_items',
      {'state': state},
      where: 'id = ?',
      whereArgs: [lineId],
    );

    // When every line is done the whole ticket is ready. Deriving this rather
    // than making the kitchen press a second button is one less thing to
    // forget during a rush.
    final line = await d.query(
      'order_items',
      where: 'id = ?',
      whereArgs: [lineId],
      limit: 1,
    );
    if (line.isEmpty) return;
    final orderId = line.first['order_id'] as int;
    final pending = await d.rawQuery(
      "SELECT COUNT(*) AS n FROM order_items WHERE order_id = ? AND state != 'done'",
      [orderId],
    );
    if (((pending.first['n'] ?? 0) as int) == 0) {
      await d.update(
        'orders',
        {'status': 'ready'},
        where: 'id = ? AND status = ?',
        whereArgs: [orderId, 'sent'],
      );
    }
  }

  /// The waiter has collected the plate and taken it to the table.
  ///
  /// This is the step that clears a finished ticket off the kitchen display.
  /// Without it a ready ticket sits at the pass until the customer eventually
  /// pays, so by mid-service the screen the kitchen reads is mostly food that
  /// already went out.
  ///
  /// Only a ticket the kitchen has actually finished can be served: marking
  /// food delivered before it is cooked is a mistake worth refusing rather
  /// than recording.
  Future<void> markServed(int orderId) async {
    final d = await db;
    final changed = await d.update(
      'orders',
      {'status': 'served'},
      where: 'id = ? AND status = ?',
      whereArgs: [orderId, 'ready'],
    );
    if (changed == 0) {
      throw ArgumentError('That ticket is not ready to go out yet');
    }
  }

  /// The kitchen display's whole world: tickets sent but not yet served.
  Future<List<Map<String, Object?>>> kitchenQueue() async {
    final d = await db;
    return d.rawQuery('''
      SELECT o.id, o.ticket_no, o.kind, o.status, o.opened_at,
             t.label AS table_label
      FROM orders o
      LEFT JOIN tables_ t ON t.id = o.table_id
      WHERE o.status IN ('sent','ready')
      ORDER BY o.opened_at
    ''');
  }

  Future<List<Map<String, Object?>>> linesOf(int orderId) async =>
      (await db).query(
        'order_items',
        where: 'order_id = ?',
        whereArgs: [orderId],
        orderBy: 'id',
      );

  Future<List<Map<String, Object?>>> openOrders() async {
    final d = await db;
    return d.rawQuery('''
      SELECT o.id, o.ticket_no, o.kind, o.status, t.label AS table_label,
             (SELECT COALESCE(SUM(unit_price * quantity), 0)
                FROM order_items i WHERE i.order_id = o.id) AS total
      FROM orders o
      LEFT JOIN tables_ t ON t.id = o.table_id
      WHERE o.status != 'paid' AND o.status != 'void'
      ORDER BY o.opened_at
    ''');
  }

  /// Every payment taken against this ticket, so a printed bill can show how
  /// a split was actually paid rather than one lump.
  Future<List<Map<String, Object?>>> paymentsOf(int orderId) async =>
      (await db).query(
        'order_payments',
        where: 'order_id = ?',
        whereArgs: [orderId],
        orderBy: 'id',
      );

  /// Money already taken against this ticket.
  Future<double> amountPaid(int orderId) async {
    final rows = await (await db).rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS p FROM order_payments '
      'WHERE order_id = ?',
      [orderId],
    );
    return ((rows.first['p'] ?? 0) as num).toDouble();
  }

  Future<double> amountOutstanding(int orderId) async =>
      await orderTotal(orderId) - await amountPaid(orderId);

  /// Anything within half a cent of zero is zero.
  ///
  /// Money is stored as REAL here, matching the rest of the suite, so a bill
  /// split three ways leaves a fraction behind that no amount of correct
  /// arithmetic removes. Without this a table would be left owing 0.0000001
  /// and the ticket would never close.
  static const settlementEpsilon = 0.005;

  /// Splitting a bill evenly, with the rounding remainder on the last share.
  ///
  /// A pure function because this is where an even split actually goes wrong:
  /// 100 divided three ways is 33.33 three times, which is 99.99, and the
  /// missing cent has to land somewhere deliberate rather than in a rounding
  /// mode nobody chose.
  static List<double> evenShares(double total, int ways) {
    if (ways < 1) throw ArgumentError('Cannot split fewer than one way');
    final share = (total / ways * 100).floorToDouble() / 100;
    final shares = List<double>.filled(ways, share);
    final remainder = total - share * ways;
    shares[ways - 1] = ((share + remainder) * 100).roundToDouble() / 100;
    return shares;
  }

  /// Takes money against a ticket and posts it to the books in one step.
  ///
  /// [amount] defaults to whatever is still outstanding, so the ordinary case —
  /// one person settling the whole bill — is unchanged. Passing a smaller
  /// amount is how a bill gets split by cover: several payments, possibly by
  /// different methods, and the ticket closes when they add up.
  ///
  /// Every payment posts its own journal, so the books show what was actually
  /// taken and by what method rather than one lump at the end.
  Future<double> settle({
    required int orderId,
    required String method,
    required String operator,
    double? amount,
  }) async {
    final d = await db;

    final order = await d.query(
      'orders',
      where: 'id = ?',
      whereArgs: [orderId],
      limit: 1,
    );
    if (order.isEmpty) throw ArgumentError('No such order');
    if (order.first['status'] == 'paid') {
      throw ArgumentError('That order is already paid');
    }

    final outstanding = await amountOutstanding(orderId);
    if (outstanding <= settlementEpsilon) {
      throw ArgumentError('Nothing to settle on that ticket');
    }

    final taking = amount ?? outstanding;
    if (taking <= 0) throw ArgumentError('Amount must be more than zero');
    if (taking > outstanding + settlementEpsilon) {
      // Overpayment is a tip or a mistake, and this till knows how to book
      // neither. Refusing is better than quietly crediting sales with money
      // the customer did not spend on food.
      throw ArgumentError(
        'That is more than the ${outstanding.toStringAsFixed(2)} outstanding',
      );
    }

    await d.insert('order_payments', {
      'order_id': orderId,
      'amount': taking,
      'method': method,
      'at': DateTime.now().toIso8601String(),
    });

    final stillOwed = outstanding - taking;
    final closed = stillOwed <= settlementEpsilon;
    if (closed) {
      await d.update(
        'orders',
        {'status': 'paid', 'closed_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [orderId],
      );
    }

    await Ledger.post(
      type: 'sale',
      ref: order.first['ticket_no'] as String,
      memo: 'Restaurant order',
      operator: operator,
      lines: [
        {
          'account': Ledger.channelAccount(method),
          'debit': taking,
          'credit': 0.0,
        },
        {'account': Ledger.salesRevenue, 'debit': 0.0, 'credit': taking},
      ],
    );

    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: closed ? 'order-settled' : 'order-part-settled',
      details: '${order.first['ticket_no']}, $taking',
    );

    return taking;
  }

  // ------------------------------------------------------- split and merge

  /// Moves [lineIds] onto a new ticket at the same table.
  ///
  /// The most-cited gap in a full-service till, and one with no workaround: a
  /// bill that cannot be split has to be settled on paper, which is the whole
  /// point of the till gone.
  ///
  /// Moving the lines rather than apportioning the total is what makes this
  /// safe. `order_items` already copies each item's name and price at the
  /// moment of ordering, so a line carries its own money and can move between
  /// tickets without anything being recalculated — and each resulting ticket
  /// settles through the ordinary [settle] path with no special case.
  ///
  /// Returns the new ticket.
  Future<({int orderId, String ticketNo})> splitOrder({
    required int orderId,
    required List<int> lineIds,
    required String operator,
  }) async {
    if (lineIds.isEmpty) throw ArgumentError('Pick the lines to move first');
    final d = await db;

    final order = await d.query(
      'orders',
      where: 'id = ?',
      whereArgs: [orderId],
      limit: 1,
    );
    if (order.isEmpty) throw ArgumentError('No such order');
    if (order.first['status'] == 'paid') {
      throw ArgumentError('That order is already paid');
    }
    if (await amountPaid(orderId) > 0) {
      // Splitting after money has been taken would leave that payment sitting
      // against whichever half kept the original ticket number, which is not a
      // decision the software should make on a manager's behalf.
      throw ArgumentError('Settle or void the part payment before splitting');
    }

    final lines = await linesOf(orderId);
    final ids = lines.map((l) => l['id'] as int).toSet();
    if (!lineIds.every(ids.contains)) {
      throw ArgumentError('Those lines are not all on this ticket');
    }
    if (lineIds.toSet().length == ids.length) {
      throw ArgumentError('Leave at least one item on the original ticket');
    }

    final fresh = await openOrder(
      tableId: order.first['table_id'] as int?,
      kind: order.first['kind'] as String,
      operator: operator,
    );

    for (final id in lineIds) {
      await d.update(
        'order_items',
        {'order_id': fresh.orderId},
        where: 'id = ?',
        whereArgs: [id],
      );
    }

    // The new ticket inherits where the original had got to. Splitting a bill
    // after the food has gone to the kitchen must not send it a second time.
    await d.update(
      'orders',
      {'status': order.first['status']},
      where: 'id = ?',
      whereArgs: [fresh.orderId],
    );

    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: 'order-split',
      details:
          '${order.first['ticket_no']} -> ${fresh.ticketNo}, '
          '${lineIds.length} lines',
    );

    return fresh;
  }

  /// Pours [fromOrderId] into [intoOrderId] and voids the empty one.
  ///
  /// Two tables pushed together, or a party that arrived in shifts. Voided
  /// rather than deleted so the ticket number is still explicable afterwards
  /// and the audit trail has something to point at.
  Future<void> mergeOrders({
    required int intoOrderId,
    required int fromOrderId,
    required String operator,
  }) async {
    if (intoOrderId == fromOrderId) {
      throw ArgumentError('Pick two different tickets');
    }
    final d = await db;

    final orders = await d.query(
      'orders',
      where: 'id IN (?, ?)',
      whereArgs: [intoOrderId, fromOrderId],
    );
    if (orders.length != 2) throw ArgumentError('No such order');
    if (orders.any((o) => o['status'] == 'paid')) {
      throw ArgumentError('A paid ticket cannot be merged');
    }
    if (await amountPaid(fromOrderId) > 0 ||
        await amountPaid(intoOrderId) > 0) {
      throw ArgumentError('Settle or void the part payment before merging');
    }

    await d.update(
      'order_items',
      {'order_id': intoOrderId},
      where: 'order_id = ?',
      whereArgs: [fromOrderId],
    );
    await d.update(
      'orders',
      {'status': 'void', 'closed_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [fromOrderId],
    );

    final from = orders.firstWhere((o) => o['id'] == fromOrderId);
    final into = orders.firstWhere((o) => o['id'] == intoOrderId);
    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: 'order-merged',
      details: '${from['ticket_no']} into ${into['ticket_no']}',
    );
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
