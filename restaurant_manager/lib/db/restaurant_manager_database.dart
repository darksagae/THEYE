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

  /// Settles the bill and posts it to the books in one step.
  Future<double> settle({
    required int orderId,
    required String method,
    required String operator,
  }) async {
    final d = await db;
    final total = await orderTotal(orderId);
    if (total <= 0) throw ArgumentError('Nothing to settle on that ticket');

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

    await d.insert('order_payments', {
      'order_id': orderId,
      'amount': total,
      'method': method,
      'at': DateTime.now().toIso8601String(),
    });
    await d.update(
      'orders',
      {'status': 'paid', 'closed_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [orderId],
    );

    await Ledger.post(
      type: 'sale',
      ref: order.first['ticket_no'] as String,
      memo: 'Restaurant order',
      operator: operator,
      lines: [
        {'account': Ledger.channelAccount(method), 'debit': total, 'credit': 0.0},
        {'account': Ledger.salesRevenue, 'debit': 0.0, 'credit': total},
      ],
    );

    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: 'order-settled',
      details: '${order.first['ticket_no']}, $total',
    );

    return total;
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
