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
        version: 6,
        onCreate: _create,
        onUpgrade: _upgrade,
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

    await d.execute(
      'CREATE INDEX idx_order_items_order ON order_items(order_id)',
    );
    await d.execute('CREATE INDEX idx_orders_status ON orders(status)');

    await _createDelivery(d);
    await _createDepartments(d);
    await _createRooms(d);
    await _createFolios(d);
    await _createPictures(d);
  }

  /// The four kinds of place this product runs, and what each one is called
  /// where the trade differs from the software.
  ///
  /// A hotel and a lodge are the same machinery -- rooms let by the night --
  /// and are separate kinds because they are separate businesses to the person
  /// running them, and because a house with both needs its takings told apart.
  static const departmentKinds = <String, String>{
    'hotel': 'Hotel',
    'lodge': 'Lodge',
    'bar': 'Bar',
    'restaurant': 'Restaurant',
  };

  static String departmentKindLabel(String kind) =>
      departmentKinds[kind] ?? kind;

  /// Departments, and what belongs to one.
  ///
  /// The shape of the problem: these businesses arrive in every combination.
  /// A bar with lodges and no kitchen, a hotel with both, a restaurant on its
  /// own. So the product does not have a mode -- it has departments, and the
  /// owner ticks the ones they have.
  ///
  /// Separation is the default because mixing is the expensive mistake: a bar
  /// whose stock and takings are muddled with the kitchen's cannot tell which
  /// half is losing money. Houses that genuinely run one counter for
  /// everything can turn `allow_mixed_tickets` on.
  static Future<void> _createDepartments(Database d) async {
    await d.execute('''
      CREATE TABLE departments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL CHECK(kind IN ('hotel','lodge','bar','restaurant')),
        name TEXT NOT NULL,
        active INTEGER NOT NULL DEFAULT 1)
    ''');

    // Nullable, and null means "sold everywhere". A house that ticks only one
    // department should never have to answer a question about which one a
    // dish belongs to.
    await d.execute('ALTER TABLE menu_items ADD COLUMN department_id INTEGER');
    await d.execute('ALTER TABLE orders ADD COLUMN department_id INTEGER');

    await d.execute('''
      CREATE TABLE house_settings(
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL)
    ''');
  }

  /// The delivery half, kept apart from [_create] so the migration and a fresh
  /// install run the same statements. Two copies of a schema drift, and the
  /// one that drifts is always the migration, because only new installs get
  /// exercised in development.
  static Future<void> _createDelivery(Database d) async {
    await d.execute('''
      CREATE TABLE delivery_agents(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        active INTEGER NOT NULL DEFAULT 1)
    ''');

    // On `orders` rather than a table of their own: a delivery has exactly one
    // address and one fee, and a joined table would allow an order to have two
    // of either.
    //
    // The fee is a column and not a menu item on purpose. As a line it would
    // land in food sales, so every report of what the kitchen sold would be
    // overstated by the delivery takings.
    await d.execute(
      "ALTER TABLE orders ADD COLUMN delivery_fee REAL NOT NULL DEFAULT 0",
    );
    await d.execute(
      "ALTER TABLE orders ADD COLUMN delivery_address TEXT NOT NULL DEFAULT ''",
    );
    await d.execute(
      "ALTER TABLE orders ADD COLUMN customer_phone TEXT NOT NULL DEFAULT ''",
    );
    // No REFERENCES clause: SQLite cannot add a column with a foreign key to
    // an existing table, and the migration and the fresh install have to run
    // the same statement or they produce different schemas.
    await d.execute('ALTER TABLE orders ADD COLUMN delivery_agent_id INTEGER');
  }

  /// Rooms, and who is in them.
  ///
  /// What makes a lodge a lodge rather than a restaurant with beds: a room is
  /// sold by the night, to one party at a time, and the whole business turns
  /// on never selling the same night twice.
  static Future<void> _createRooms(Database d) async {
    await d.execute('''
      CREATE TABLE rooms(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        department_id INTEGER NOT NULL REFERENCES departments(id),
        number TEXT NOT NULL,
        room_type TEXT NOT NULL DEFAULT 'standard',
        rate_per_night REAL NOT NULL,
        sleeps INTEGER NOT NULL DEFAULT 2,
        active INTEGER NOT NULL DEFAULT 1)
    ''');

    // Unique per department, not globally. A hotel and a lodge under one owner
    // both having a room 1 is normal, and a global constraint would force one
    // of them to rename its rooms to suit the database.
    await d.execute(
      'CREATE UNIQUE INDEX idx_rooms_number ON rooms(department_id, number)',
    );

    // Dates are stored as plain yyyy-MM-dd. A stay is nights, not instants:
    // storing a timestamp would make "checked in at 14:00, out at 10:00" look
    // like less than a night and invite arithmetic nobody wants on a bill.
    await d.execute('''
      CREATE TABLE reservations(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        room_id INTEGER NOT NULL REFERENCES rooms(id),
        guest_name TEXT NOT NULL,
        guest_phone TEXT NOT NULL DEFAULT '',
        check_in TEXT NOT NULL,
        check_out TEXT NOT NULL,
        rate_per_night REAL NOT NULL,
        status TEXT NOT NULL
          CHECK(status IN ('booked','checked_in','checked_out','cancelled')),
        created_at TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '')
    ''');
    await d.execute(
      'CREATE INDEX idx_reservations_room ON reservations(room_id, check_in)',
    );
  }

  /// The folio: one bill for a stay, whatever the guest signed for.
  ///
  /// This is the case a hotel with a bar and a restaurant actually runs. The
  /// guest does not pay at the counter; they say "put it on room 4" and settle
  /// once, on the way out.
  ///
  /// It does not weaken the department rule. A bar ticket charged to a room is
  /// still a bar ticket -- its items, its takings and its stock stay the bar's.
  /// Only the *settlement* moves. That is why this is a column on the order
  /// rather than a licence to mix items on one.
  static Future<void> _createFolios(Database d) async {
    await d.execute('ALTER TABLE orders ADD COLUMN reservation_id INTEGER');
    await d.execute('''
      CREATE TABLE reservation_payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        reservation_id INTEGER NOT NULL REFERENCES reservations(id),
        amount REAL NOT NULL,
        method TEXT NOT NULL CHECK(method IN ('cash','mobile','bank')),
        at TEXT NOT NULL,
        operator TEXT NOT NULL DEFAULT '')
    ''');
  }

  /// An optional picture of a dish.
  ///
  /// Nullable and never required. A menu of items with no pictures has to keep
  /// working exactly as it does now, and a dish without one shows its initials
  /// rather than a bundled placeholder -- the same rule the school's student
  /// photographs follow, and the reason PhotoStore is shared.
  static Future<void> _createPictures(Database d) async {
    await d.execute('ALTER TABLE menu_items ADD COLUMN image_path TEXT');
  }

  /// Version 1 shipped `kind IN ('dine_in','takeaway','delivery')` and no way
  /// to set it, and nowhere to put an address, a fee or who is carrying it.
  static Future<void> _upgrade(Database d, int from, int to) async {
    if (from < 2) await _createDelivery(d);
    if (from < 3) await _createDepartments(d);
    if (from < 4) await _createRooms(d);
    if (from < 5) await _createFolios(d);
    if (from < 6) await _createPictures(d);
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

  Future<int> addMenuItem(
    String name,
    double price, {
    String category = 'general',
    int? departmentId,
  }) async {
    if (name.trim().isEmpty) throw ArgumentError('Menu item needs a name');
    if (price < 0) throw ArgumentError('Price cannot be negative');
    return (await db).insert('menu_items', {
      'name': name.trim(),
      'category': category,
      'price': price,
      'available': 1,
      'department_id': departmentId,
    });
  }

  /// What can be sold, optionally narrowed to one department.
  ///
  /// An item with no department is sold everywhere, so a house that ticked
  /// only one department never has to answer which one a dish belongs to, and
  /// a bar that also sells crisps can leave them unassigned.
  Future<List<Map<String, Object?>>> menu({
    bool availableOnly = true,
    int? departmentId,
  }) async {
    final clauses = <String>[
      if (availableOnly) 'available = 1',
      if (departmentId != null) '(department_id IS NULL OR department_id = ?)',
    ];
    return (await db).query(
      'menu_items',
      where: clauses.isEmpty ? null : clauses.join(' AND '),
      whereArgs: departmentId == null ? null : [departmentId],
      orderBy: 'category, name',
    );
  }

  // ----------------------------------------------------------- departments

  Future<List<Map<String, Object?>>> departments({
    bool activeOnly = true,
  }) async => (await db).query(
    'departments',
    where: activeOnly ? 'active = 1' : null,
    orderBy: 'kind, name',
  );

  Future<int> addDepartment({required String kind, String name = ''}) async {
    if (!departmentKinds.containsKey(kind)) {
      throw ArgumentError('Not a kind of department this product runs: $kind');
    }
    return (await db).insert('departments', {
      'kind': kind,
      // Named after its kind unless the house calls it something else. A
      // hotel with two bars needs "Poolside" and "Terrace"; one with a single
      // bar should not be made to invent a name for it.
      'name': name.trim().isEmpty ? departmentKindLabel(kind) : name.trim(),
      'active': 1,
    });
  }

  /// Whether one ticket may carry items from more than one department.
  ///
  /// Off by default, because a bar whose stock and takings are muddled with
  /// the kitchen's cannot tell which half is losing money -- and that is
  /// invisible until somebody tries to work out why the month was bad. Houses
  /// that really do run one counter for everything can turn it on.
  Future<bool> allowMixedTickets() async =>
      await _setting('allow_mixed_tickets') == 'yes';

  Future<void> setAllowMixedTickets(bool allow) =>
      _setSetting('allow_mixed_tickets', allow ? 'yes' : 'no');

  /// How big a dish's picture shows on the Order Terminal's picture grid.
  ///
  /// A machine setting, not a company one -- like the desktop's own theme,
  /// two tills in one kitchen might reasonably differ. Most houses run one
  /// department and a menu of a few dozen dishes at most, so there is little
  /// cost to showing them large; a house running a long, mixed menu can pick
  /// Compact to fit more of it on screen at once. `comfortable` is the
  /// default -- unchanged from the grid's original fixed size.
  static const tileSizes = <String, String>{
    'compact': 'Compact',
    'comfortable': 'Comfortable',
    'large': 'Large',
  };

  Future<String> menuTileSize() async =>
      await _setting('menu_tile_size') ?? 'comfortable';

  Future<void> setMenuTileSize(String size) {
    if (!tileSizes.containsKey(size)) {
      throw ArgumentError('Not a tile size this product offers: $size');
    }
    return _setSetting('menu_tile_size', size);
  }

  /// Whether the owner has been through the department question yet.
  Future<bool> departmentsChosen() async =>
      await _setting('departments_chosen') == 'yes';

  /// Records which departments the house runs. Replaces any earlier answer.
  Future<void> chooseDepartments(List<String> kinds) async {
    if (kinds.isEmpty) {
      throw ArgumentError('A house has to run at least one department');
    }
    final d = await db;
    await d.transaction((txn) async {
      // Deactivated rather than deleted: a department that has taken money
      // still owns those tickets, and deleting it would orphan them.
      await txn.update('departments', {'active': 0});
      for (final kind in kinds) {
        if (!departmentKinds.containsKey(kind)) {
          throw ArgumentError('Not a kind of department: $kind');
        }
        final existing = await txn.query(
          'departments',
          where: 'kind = ?',
          whereArgs: [kind],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('departments', {
            'kind': kind,
            'name': departmentKindLabel(kind),
            'active': 1,
          });
        } else {
          await txn.update(
            'departments',
            {'active': 1},
            where: 'id = ?',
            whereArgs: [existing.first['id']],
          );
        }
      }
      await txn.insert('house_settings', {
        'key': 'departments_chosen',
        'value': 'yes',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  /// Department names by id, for an error message that names them.
  ///
  /// "That item belongs to another department" tells a waiter nothing they can
  /// act on; "Nile Special belongs to the Bar and this ticket is the
  /// Restaurant" tells them to open a bar ticket.
  Future<Map<int, String>> _departmentNames(List<int> ids) async {
    if (ids.isEmpty) return const {};
    final rows = await (await db).query(
      'departments',
      columns: ['id', 'name'],
      where: 'id IN (${List.filled(ids.length, '?').join(',')})',
      whereArgs: ids,
    );
    return {for (final r in rows) r['id'] as int: r['name'] as String};
  }

  // ---------------------------------------------------- rooms and the night

  /// Departments that let rooms, which is what a room may belong to.
  static const lettingKinds = {'hotel', 'lodge'};

  Future<List<Map<String, Object?>>> rooms({
    int? departmentId,
    bool activeOnly = true,
  }) async {
    final clauses = <String>[
      if (activeOnly) 'r.active = 1',
      if (departmentId != null) 'r.department_id = ?',
    ];
    return (await db).rawQuery('''
      SELECT r.*, d.name AS department_name, d.kind AS department_kind
      FROM rooms r JOIN departments d ON d.id = r.department_id
      ${clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}'}
      ORDER BY d.name, r.number
    ''', departmentId == null ? null : [departmentId]);
  }

  Future<int> addRoom({
    required int departmentId,
    required String number,
    required double ratePerNight,
    String roomType = 'standard',
    int sleeps = 2,
  }) async {
    if (number.trim().isEmpty) throw ArgumentError('A room needs a number');
    if (ratePerNight < 0) throw ArgumentError('A rate cannot be negative');

    // A room in the restaurant or the bar is nonsense, and the mistake is easy
    // to make on a screen listing every department.
    final dept = await (await db).query(
      'departments',
      columns: ['kind'],
      where: 'id = ?',
      whereArgs: [departmentId],
      limit: 1,
    );
    if (dept.isEmpty) throw ArgumentError('No such department');
    if (!lettingKinds.contains(dept.first['kind'])) {
      throw ArgumentError(
        'Only a hotel or a lodge lets rooms, and that department is a '
        '${departmentKindLabel('${dept.first['kind']}')}.',
      );
    }

    return (await db).insert('rooms', {
      'department_id': departmentId,
      'number': number.trim(),
      'room_type': roomType.trim().isEmpty ? 'standard' : roomType.trim(),
      'rate_per_night': ratePerNight,
      'sleeps': sleeps,
      'active': 1,
    });
  }

  /// Nights between two dates, which is what a stay is charged in.
  ///
  /// Arriving on the 3rd and leaving on the 5th is two nights, not three days
  /// and not one. Getting this wrong overcharges or undercharges every single
  /// stay, so it is a pure function with its own test rather than arithmetic
  /// inlined into a screen.
  static int nightsBetween(String checkIn, String checkOut) {
    final a = DateTime.parse(checkIn);
    final b = DateTime.parse(checkOut);
    return b.difference(a).inDays;
  }

  /// Reservations that would clash with a stay in this room.
  ///
  /// Two stays overlap when each starts before the other ends. The boundary
  /// case is the one that matters and the one naive checks get wrong: a guest
  /// leaving on the 5th and another arriving on the 5th do **not** clash, and
  /// refusing that booking loses a night's takings on every changeover day.
  ///
  /// Cancelled reservations hold nothing.
  Future<List<Map<String, Object?>>> clashingReservations({
    required int roomId,
    required String checkIn,
    required String checkOut,
    int? ignoreReservationId,
  }) async => (await db).query(
    'reservations',
    where:
        'room_id = ? AND status != ? AND check_in < ? AND check_out > ?'
        '${ignoreReservationId == null ? '' : ' AND id != ?'}',
    whereArgs: [
      roomId,
      'cancelled',
      checkOut,
      checkIn,
      if (ignoreReservationId != null) ignoreReservationId,
    ],
    orderBy: 'check_in',
  );

  /// Books a room, or refuses and says who already has it.
  Future<int> reserve({
    required int roomId,
    required String guestName,
    required String checkIn,
    required String checkOut,
    String guestPhone = '',
    String note = '',
    double? ratePerNight,
  }) async {
    if (guestName.trim().isEmpty) {
      throw ArgumentError('A reservation needs a guest name');
    }
    if (nightsBetween(checkIn, checkOut) < 1) {
      throw ArgumentError(
        'Check-out has to be at least one night after check-in.',
      );
    }

    final room = await (await db).query(
      'rooms',
      where: 'id = ?',
      whereArgs: [roomId],
      limit: 1,
    );
    if (room.isEmpty) throw ArgumentError('No such room');

    final clash = await clashingReservations(
      roomId: roomId,
      checkIn: checkIn,
      checkOut: checkOut,
    );
    if (clash.isNotEmpty) {
      final first = clash.first;
      throw ArgumentError(
        'Room ${room.first['number']} is already taken by '
        '${first['guest_name']} from ${first['check_in']} to '
        '${first['check_out']}.',
      );
    }

    // The rate is copied onto the reservation, not referenced, for the same
    // reason an order line copies its price: putting the rates up in March
    // must not silently rewrite what a guest was quoted in February.
    return (await db).insert('reservations', {
      'room_id': roomId,
      'guest_name': guestName.trim(),
      'guest_phone': guestPhone.trim(),
      'check_in': checkIn,
      'check_out': checkOut,
      'rate_per_night':
          ratePerNight ??
          ((room.first['rate_per_night'] ?? 0) as num).toDouble(),
      'status': 'booked',
      'created_at': DateTime.now().toIso8601String(),
      'note': note.trim(),
    });
  }

  /// What a stay comes to: nights at the rate that was agreed.
  Future<double> reservationTotal(int reservationId) async {
    final rows = await (await db).query(
      'reservations',
      where: 'id = ?',
      whereArgs: [reservationId],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    final r = rows.first;
    return nightsBetween('${r['check_in']}', '${r['check_out']}') *
        ((r['rate_per_night'] ?? 0) as num).toDouble();
  }

  Future<void> setReservationStatus(int reservationId, String status) async {
    const allowed = {'booked', 'checked_in', 'checked_out', 'cancelled'};
    if (!allowed.contains(status)) {
      throw ArgumentError('Not a reservation status: $status');
    }
    await (await db).update(
      'reservations',
      {'status': status},
      where: 'id = ?',
      whereArgs: [reservationId],
    );
  }

  Future<List<Map<String, Object?>>> reservations({
    int? departmentId,
    bool currentOnly = true,
  }) async {
    final clauses = <String>[
      if (currentOnly) "v.status IN ('booked','checked_in')",
      if (departmentId != null) 'r.department_id = ?',
    ];
    return (await db).rawQuery('''
      SELECT v.*, r.number AS room_number, r.department_id,
             d.name AS department_name
      FROM reservations v
      JOIN rooms r ON r.id = v.room_id
      JOIN departments d ON d.id = r.department_id
      ${clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')}'}
      ORDER BY v.check_in, r.number
    ''', departmentId == null ? null : [departmentId]);
  }

  /// Rooms with nobody in them across a range, for "what can I sell tonight".
  Future<List<Map<String, Object?>>> freeRooms({
    required String checkIn,
    required String checkOut,
    int? departmentId,
  }) async {
    final all = await rooms(departmentId: departmentId);
    final free = <Map<String, Object?>>[];
    for (final room in all) {
      final clash = await clashingReservations(
        roomId: room['id'] as int,
        checkIn: checkIn,
        checkOut: checkOut,
      );
      if (clash.isEmpty) free.add(room);
    }
    return free;
  }

  // ------------------------------------------------------------- the folio

  /// Signs a ticket to a room instead of settling it at the counter.
  ///
  /// Refuses a stay that has ended, because a charge on a checked-out folio is
  /// money nobody will ever collect -- the guest has gone and the bill is
  /// closed. Refuses a ticket already paid for the opposite reason: it would
  /// be billed to the room a second time.
  Future<void> chargeToRoom({
    required int orderId,
    required int reservationId,
  }) async {
    final d = await db;

    final stay = await d.query(
      'reservations',
      columns: ['status', 'guest_name'],
      where: 'id = ?',
      whereArgs: [reservationId],
      limit: 1,
    );
    if (stay.isEmpty) throw ArgumentError('No such reservation');
    if (!const ['booked', 'checked_in'].contains(stay.first['status'])) {
      throw ArgumentError(
        '${stay.first['guest_name']} has already checked out, so nothing more '
        'can be charged to that stay.',
      );
    }

    final order = await d.query(
      'orders',
      columns: ['status'],
      where: 'id = ?',
      whereArgs: [orderId],
      limit: 1,
    );
    if (order.isEmpty) throw ArgumentError('No such order');
    if (order.first['status'] == 'paid') {
      throw ArgumentError('That ticket is already paid for.');
    }

    await d.update(
      'orders',
      {'reservation_id': reservationId},
      where: 'id = ?',
      whereArgs: [orderId],
    );
  }

  /// Every ticket signed to a stay.
  Future<List<Map<String, Object?>>> folioCharges(int reservationId) async =>
      (await db).rawQuery(
        '''
        SELECT o.id, o.ticket_no, o.kind, o.status, o.opened_at,
               d.name AS department_name,
               (SELECT COALESCE(SUM(unit_price * quantity), 0)
                  FROM order_items i WHERE i.order_id = o.id)
                 + o.delivery_fee AS total
        FROM orders o
        LEFT JOIN departments d ON d.id = o.department_id
        WHERE o.reservation_id = ? AND o.status != 'void'
        ORDER BY o.opened_at
      ''',
        [reservationId],
      );

  /// The whole bill for a stay: the nights, plus everything signed for.
  Future<double> folioTotal(int reservationId) async {
    var total = await reservationTotal(reservationId);
    for (final charge in await folioCharges(reservationId)) {
      total += ((charge['total'] ?? 0) as num).toDouble();
    }
    return total;
  }

  /// What has been paid against a stay.
  ///
  /// Counts money taken on the signed tickets as well as money taken at the
  /// desk. A guest who paid for one bar round in cash on the night should not
  /// be asked for it again on the way out.
  Future<double> folioPaid(int reservationId) async {
    final d = await db;
    final desk = await d.rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS p FROM reservation_payments '
      'WHERE reservation_id = ?',
      [reservationId],
    );
    final onTickets = await d.rawQuery(
      '''
      SELECT COALESCE(SUM(p.amount), 0) AS p
      FROM order_payments p
      JOIN orders o ON o.id = p.order_id
      WHERE o.reservation_id = ?
    ''',
      [reservationId],
    );
    return ((desk.first['p'] ?? 0) as num).toDouble() +
        ((onTickets.first['p'] ?? 0) as num).toDouble();
  }

  Future<double> folioOutstanding(int reservationId) async =>
      await folioTotal(reservationId) - await folioPaid(reservationId);

  Future<int> payFolio({
    required int reservationId,
    required double amount,
    required String method,
    String operator = '',
  }) async {
    if (amount <= 0) throw ArgumentError('A payment has to be more than zero');
    const methods = ['cash', 'mobile', 'bank'];
    if (!methods.contains(method)) {
      throw ArgumentError('Not a payment method: $method');
    }
    return (await db).insert('reservation_payments', {
      'reservation_id': reservationId,
      'amount': amount,
      'method': method,
      'at': DateTime.now().toIso8601String(),
      'operator': operator,
    });
  }

  /// Checks a guest out, and refuses while the folio is short.
  ///
  /// The whole reason to let people sign for drinks is that they settle at the
  /// end. A check-out that closed a folio still owing money would turn the
  /// feature into a way of losing it, quietly, one stay at a time.
  Future<void> checkOut(int reservationId) async {
    final owed = await folioOutstanding(reservationId);
    if (owed > settlementEpsilon) {
      throw ArgumentError(
        'That stay still owes ${owed.round()}. Take the payment first.',
      );
    }
    // Tickets signed to the stay close with it. Left open they would sit on
    // the terminal for ever, since nobody is coming back to pay them.
    final d = await db;
    await d.update(
      'orders',
      {'status': 'paid', 'closed_at': DateTime.now().toIso8601String()},
      where: 'reservation_id = ? AND status != ?',
      whereArgs: [reservationId, 'void'],
    );
    await setReservationStatus(reservationId, 'checked_out');
  }

  Future<String?> _setting(String key) async {
    final rows = await (await db).query(
      'house_settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> _setSetting(String key, String value) async => (await db).insert(
    'house_settings',
    {'key': key, 'value': value},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  /// Puts a picture on a dish, or takes it off with null.
  Future<void> setMenuItemImage(int menuItemId, String? path) async =>
      (await db).update(
        'menu_items',
        {'image_path': path},
        where: 'id = ?',
        whereArgs: [menuItemId],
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
    int? departmentId,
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
      'department_id': departmentId,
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

    // A ticket stays inside its department unless the house has said
    // otherwise. Enforced here rather than only in the terminal, because the
    // damage is to the books rather than to the screen: bar takings landing
    // on a restaurant ticket is exactly the muddle departments exist to
    // prevent, and it is invisible until somebody asks which half is
    // profitable. An item belonging to no department is sold everywhere.
    final ticketDept = order.first['department_id'] as int?;
    final itemDept = item.first['department_id'] as int?;
    if (ticketDept != null && itemDept != null && ticketDept != itemDept) {
      if (!await allowMixedTickets()) {
        final names = await _departmentNames([ticketDept, itemDept]);
        throw ArgumentError(
          '${item.first['name']} belongs to ${names[itemDept] ?? 'another '
                  'department'} and this ticket is ${names[ticketDept] ?? 'another'}'
          '. Turn on mixed tickets in Settings if you serve them together.',
        );
      }
    }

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

  /// What the ticket comes to, delivery included.
  ///
  /// The fee is part of the total rather than something added at the door: it
  /// feeds [amountOutstanding], so leaving it out would let a delivery settle
  /// and close with the fee never collected, and the ticket would look
  /// perfectly paid.
  Future<double> orderTotal(int orderId) async {
    final rows = await (await db).rawQuery(
      'SELECT COALESCE(SUM(i.unit_price * i.quantity), 0) AS t '
      'FROM order_items i WHERE i.order_id = ?',
      [orderId],
    );
    final food = ((rows.first['t'] ?? 0) as num).toDouble();
    return food + await deliveryFee(orderId);
  }

  /// What the food alone came to, with no delivery in it.
  ///
  /// Reports of what the kitchen sold have to use this. The fee is money the
  /// house took, but it is not a dish.
  Future<double> foodTotal(int orderId) async {
    final rows = await (await db).rawQuery(
      'SELECT COALESCE(SUM(unit_price * quantity), 0) AS t '
      'FROM order_items WHERE order_id = ?',
      [orderId],
    );
    return ((rows.first['t'] ?? 0) as num).toDouble();
  }

  Future<double> deliveryFee(int orderId) async {
    final rows = await (await db).query(
      'orders',
      columns: ['delivery_fee'],
      where: 'id = ?',
      whereArgs: [orderId],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    return ((rows.first['delivery_fee'] ?? 0) as num).toDouble();
  }

  /// Who is carrying orders today.
  Future<List<Map<String, Object?>>> deliveryAgents() async =>
      (await db).query('delivery_agents', where: 'active = 1', orderBy: 'name');

  Future<int> addDeliveryAgent({
    required String name,
    String phone = '',
  }) async {
    if (name.trim().isEmpty) {
      throw ArgumentError('A delivery agent needs a name');
    }
    return (await db).insert('delivery_agents', {
      'name': name.trim(),
      'phone': phone.trim(),
      'active': 1,
    });
  }

  /// Records where a delivery is going, who is taking it and what it costs.
  ///
  /// Refuses on anything that is not a delivery. An address quietly attached
  /// to a dine-in ticket is how a waiter ends up looking at a table number and
  /// a street address on the same bill.
  Future<void> setDelivery({
    required int orderId,
    int? agentId,
    double fee = 0,
    String address = '',
    String phone = '',
  }) async {
    if (fee < 0) throw ArgumentError('A delivery fee cannot be negative');
    final d = await db;
    final order = await d.query(
      'orders',
      columns: ['kind', 'status'],
      where: 'id = ?',
      whereArgs: [orderId],
      limit: 1,
    );
    if (order.isEmpty) throw ArgumentError('No such order');
    if (order.first['kind'] != 'delivery') {
      throw ArgumentError('That ticket is not a delivery');
    }
    if (order.first['status'] == 'paid') {
      throw ArgumentError('That order is already paid');
    }
    await d.update(
      'orders',
      {
        'delivery_agent_id': agentId,
        'delivery_fee': fee,
        'delivery_address': address.trim(),
        'customer_phone': phone.trim(),
      },
      where: 'id = ?',
      whereArgs: [orderId],
    );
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

  /// The lines on a ticket, each with the dish's picture beside it.
  ///
  /// The name and the price come from the line, where they were copied when
  /// the order was placed — that is deliberate, and the reason is on the
  /// `order_items` table above: a menu edited tomorrow must not rewrite what a
  /// customer was charged today.
  ///
  /// The picture is the one thing read live from the menu instead. It is not
  /// part of what was charged, so there is nothing to protect; copying it
  /// would pin an old photograph to every past ticket and leave the same
  /// dish looking like two different things.
  ///
  /// **LEFT**, not an inner join — belt as well as braces. What actually
  /// stops a ticket losing a line is the foreign key: `order_items` references
  /// `menu_items`, and with `PRAGMA foreign_keys = ON` (set in `onOpen`)
  /// SQLite refuses to delete a dish somebody has ordered. The LEFT is for the
  /// case where that is not in force — a database restored by hand, or opened
  /// by a tool that does not set the pragma. Then the ticket still keeps its
  /// lines, its names and its money, and loses only the picture.
  Future<List<Map<String, Object?>>> linesOf(int orderId) async =>
      (await db).rawQuery(
        '''
        SELECT oi.*, mi.image_path
        FROM order_items oi
        LEFT JOIN menu_items mi ON mi.id = oi.menu_item_id
        WHERE oi.order_id = ?
        ORDER BY oi.id
        ''',
        [orderId],
      );

  Future<List<Map<String, Object?>>> openOrders() async {
    final d = await db;
    return d.rawQuery('''
      SELECT o.id, o.ticket_no, o.kind, o.status, t.label AS table_label,
             o.delivery_fee, o.delivery_address, o.customer_phone,
             -- The terminal narrows its menu to the ticket's department from
             -- this. Left out, every ticket looked department-less and the bar
             -- was offered the whole kitchen list. It never showed up in a
             -- unit test, because addLine still refused the item -- only in
             -- the running app, as a menu offering things nobody can order.
             o.department_id, o.reservation_id,
             a.name AS delivery_agent,
             (SELECT COALESCE(SUM(unit_price * quantity), 0)
                FROM order_items i WHERE i.order_id = o.id)
               + o.delivery_fee AS total
      FROM orders o
      LEFT JOIN tables_ t ON t.id = o.table_id
      LEFT JOIN delivery_agents a ON a.id = o.delivery_agent_id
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
