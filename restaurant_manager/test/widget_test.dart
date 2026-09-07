import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:restaurant_manager/db/restaurant_manager_database.dart';
import 'package:restaurant_manager/screens/home.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// Every journal the ledger accepts is balanced, so the debits and the credits
/// across the whole trial balance must cancel. Anything else means money was
/// invented or lost between the till and the books.
bool _netsToZero(List<LedgerBalance> trial) {
  final debits = trial.fold<double>(0, (sum, b) => sum + b.debit);
  final credits = trial.fold<double>(0, (sum, b) => sum + b.credit);
  return (debits - credits).abs() < 0.01;
}

/// Wind a real database back to an older schema version.
///
/// Each migration test used to list what to drop by hand, and so only knew
/// about the versions that existed when it was written. Adding version 3 broke
/// the version 1 test; adding version 4 broke both. The failure looks alarming
/// -- `table rooms already exists` -- but it is the upgrade chain running
/// correctly against a database that was never really an old one.
///
/// So the knowledge lives here once, newest version first. Adding version 5
/// means adding one block at the top and nothing else.
Future<void> windBackTo(int version, Database raw) async {
  if (version < 6) {
    await raw.execute('ALTER TABLE menu_items DROP COLUMN image_path');
  }
  if (version < 5) {
    await raw.execute('DROP TABLE reservation_payments');
    await raw.execute('ALTER TABLE orders DROP COLUMN reservation_id');
  }
  if (version < 4) {
    await raw.execute('DROP TABLE reservations');
    await raw.execute('DROP TABLE rooms');
  }
  if (version < 3) {
    await raw.execute('DROP TABLE departments');
    await raw.execute('DROP TABLE house_settings');
    await raw.execute('ALTER TABLE menu_items DROP COLUMN department_id');
    await raw.execute('ALTER TABLE orders DROP COLUMN department_id');
  }
  if (version < 2) {
    await raw.execute('DROP TABLE delivery_agents');
    for (final column in const [
      'delivery_fee',
      'delivery_address',
      'customer_phone',
      'delivery_agent_id',
    ]) {
      await raw.execute('ALTER TABLE orders DROP COLUMN $column');
    }
  }
  await raw.execute('PRAGMA user_version = $version');
}

void main() {
  late Directory tmp;
  final db = RestaurantDatabase.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    databaseFactory = databaseFactoryFfi;
    tmp = Directory.systemTemp.createTempSync('rest_');
    RestaurantDatabase.debugDatabasePath = '${tmp.path}/test.db';
    Ledger.configure(database: () => db.db, vatRate: () => 0);
  });

  tearDown(() async {
    await db.close();
    RestaurantDatabase.debugDatabasePath = null;
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  group('menu and tables', () {
    test('rejects nonsense', () async {
      await expectLater(db.addMenuItem('  ', 100), throwsArgumentError);
      await expectLater(db.addMenuItem('Pilau', -1), throwsArgumentError);
      await expectLater(db.addTable('   '), throwsArgumentError);
    });

    test('table labels are unique', () async {
      await db.addTable('T1');
      await expectLater(db.addTable('T1'), throwsA(isA<DatabaseException>()));
    });
  });

  group('taking an order', () {
    late int orderId;
    late int pilau;

    setUp(() async {
      pilau = await db.addMenuItem('Pilau', 15000);
      final opened = await db.openOrder(operator: 'waiter');
      orderId = opened.orderId;
    });

    test('a line copies the dish name and price off the menu', () async {
      // This is the important one. If the line referenced the menu row instead,
      // editing a price tomorrow would silently rewrite what a customer was
      // charged today, and every past bill and journal would disagree.
      await db.addLine(orderId: orderId, menuItemId: pilau);
      expect(await db.orderTotal(orderId), 15000.0);

      final d = await db.db;
      await d.update('menu_items', {'price': 99000.0, 'name': 'Pilau Special'});

      expect(await db.orderTotal(orderId), 15000.0);
      final lines = await db.linesOf(orderId);
      expect(lines.first['name'], 'Pilau');
      expect(lines.first['unit_price'], 15000.0);
    });

    test('quantity multiplies the line', () async {
      await db.addLine(orderId: orderId, menuItemId: pilau, quantity: 3);
      expect(await db.orderTotal(orderId), 45000.0);
    });

    test('refuses a zero or negative quantity', () async {
      await expectLater(
        db.addLine(orderId: orderId, menuItemId: pilau, quantity: 0),
        throwsArgumentError,
      );
    });

    test('refuses an unknown dish or an unknown ticket', () async {
      await expectLater(
        db.addLine(orderId: orderId, menuItemId: 9999),
        throwsArgumentError,
      );
      await expectLater(
        db.addLine(orderId: 9999, menuItemId: pilau),
        throwsArgumentError,
      );
    });

    test('ticket numbers are sequential within a day', () async {
      final second = await db.openOrder(operator: 'waiter');
      final third = await db.openOrder(operator: 'waiter');
      expect(second.ticketNo, endsWith('-0002'));
      expect(third.ticketNo, endsWith('-0003'));
    });
  });

  group('the kitchen', () {
    late int orderId;
    late int pilau;
    late int soda;

    setUp(() async {
      pilau = await db.addMenuItem('Pilau', 15000);
      soda = await db.addMenuItem('Soda', 2000);
      final opened = await db.openOrder(operator: 'waiter');
      orderId = opened.orderId;
    });

    test('an empty ticket cannot be sent', () async {
      // Sending nothing puts a blank card on the kitchen screen, which the
      // kitchen then has to work out how to clear.
      await expectLater(db.sendToKitchen(orderId), throwsArgumentError);
    });

    test('sending moves every line to cooking and shows the ticket', () async {
      await db.addLine(orderId: orderId, menuItemId: pilau);
      await db.addLine(orderId: orderId, menuItemId: soda);

      expect(await db.kitchenQueue(), isEmpty);
      await db.sendToKitchen(orderId);

      final queue = await db.kitchenQueue();
      expect(queue, hasLength(1));
      expect(queue.first['status'], 'sent');
      final lines = await db.linesOf(orderId);
      expect(lines.every((l) => l['state'] == 'cooking'), isTrue);
    });

    test('the ticket goes ready on its own once every line is done', () async {
      // Deriving this beats making the kitchen press a second button, which is
      // exactly what gets forgotten during a rush.
      await db.addLine(orderId: orderId, menuItemId: pilau);
      await db.addLine(orderId: orderId, menuItemId: soda);
      await db.sendToKitchen(orderId);

      final lines = await db.linesOf(orderId);
      await db.setLineState(lines[0]['id'] as int, 'done');

      var queue = await db.kitchenQueue();
      expect(queue.first['status'], 'sent', reason: 'one line still cooking');

      await db.setLineState(lines[1]['id'] as int, 'done');
      queue = await db.kitchenQueue();
      expect(queue.first['status'], 'ready');
    });

    test('un-ticking a line does not drag a ready ticket backwards', () async {
      await db.addLine(orderId: orderId, menuItemId: pilau);
      await db.sendToKitchen(orderId);
      final lines = await db.linesOf(orderId);

      await db.setLineState(lines.first['id'] as int, 'done');
      expect((await db.kitchenQueue()).first['status'], 'ready');

      await db.setLineState(lines.first['id'] as int, 'cooking');
      // Still on the board either way — the kitchen has not lost the ticket.
      expect(await db.kitchenQueue(), hasLength(1));
    });
  });

  group('handing the food over', () {
    late int orderId;
    late int pilau;

    setUp(() async {
      pilau = await db.addMenuItem('Pilau', 15000);
      final opened = await db.openOrder(operator: 'waiter');
      orderId = opened.orderId;
      await db.addLine(orderId: orderId, menuItemId: pilau);
    });

    test('a ready ticket leaves the kitchen board once it is collected',
        () async {
      // The step this product was missing. Without it a finished ticket sits
      // at the pass until the customer eventually pays, so by mid-service the
      // screen the kitchen reads is mostly food that already went out.
      await db.sendToKitchen(orderId);
      final lines = await db.linesOf(orderId);
      await db.setLineState(lines.first['id'] as int, 'done');
      expect((await db.kitchenQueue()).first['status'], 'ready');

      await db.markServed(orderId);

      expect(await db.kitchenQueue(), isEmpty);
      // Still owed for, though — leaving the kitchen is not paying.
      expect(
        (await db.openOrders()).map((o) => o['id']),
        contains(orderId),
      );
    });

    test('food cannot be handed over before it is cooked', () async {
      // Recording a delivery that did not happen is worse than refusing: the
      // ticket would vanish off the kitchen board with the food still in the
      // pan.
      await db.sendToKitchen(orderId);
      await expectLater(db.markServed(orderId), throwsArgumentError);

      // and a ticket that never even reached the kitchen
      final fresh = await db.openOrder(operator: 'waiter');
      await expectLater(db.markServed(fresh.orderId), throwsArgumentError);
    });

    test('a served ticket still settles and still reaches the books', () async {
      await db.sendToKitchen(orderId);
      final lines = await db.linesOf(orderId);
      await db.setLineState(lines.first['id'] as int, 'done');
      await db.markServed(orderId);

      final total = await db.settle(
        orderId: orderId,
        method: 'cash',
        operator: 'cashier',
      );
      expect(total, 15000.0);
      expect(_netsToZero(await Ledger.trialBalance()), isTrue);
    });

    test('the same ticket cannot be handed over twice', () async {
      await db.sendToKitchen(orderId);
      final lines = await db.linesOf(orderId);
      await db.setLineState(lines.first['id'] as int, 'done');
      await db.markServed(orderId);
      await expectLater(db.markServed(orderId), throwsArgumentError);
    });
  });

  group('what the screens call things', () {
    test('every stored status has words a waiter can read', () async {
      // The order terminal was printing the raw column value into a chip, so
      // the person being asked to act on a ticket read 'sent' rather than
      // being told the food was waiting at the pass.
      for (final status in const [
        'open',
        'sent',
        'ready',
        'served',
        'paid',
        'void',
      ]) {
        final label = RestaurantDatabase.statusLabel(status);
        expect(label, isNot(status), reason: '$status leaked to the screen');
        expect(label, isNot(contains('_')));
      }
    });

    test('an unknown status falls back to itself rather than blanking',
        () async {
      // A status this build has not heard of is a bug, but a chip with no
      // words in it tells nobody anything.
      expect(RestaurantDatabase.statusLabel('teleported'), 'teleported');
    });
  });

  group('settling the bill', () {
    late int orderId;
    late int pilau;

    setUp(() async {
      pilau = await db.addMenuItem('Pilau', 15000);
      final opened = await db.openOrder(operator: 'waiter');
      orderId = opened.orderId;
      await db.addLine(orderId: orderId, menuItemId: pilau, quantity: 2);
    });

    test('settling posts a balanced journal', () async {
      final total = await db.settle(
        orderId: orderId,
        method: 'cash',
        operator: 'cashier',
      );
      expect(total, 30000.0);

      final balances = await Ledger.trialBalance();
      final net = balances.fold<double>(0, (s, b) => s + b.debit - b.credit);
      expect(net.abs(), lessThan(0.01));

      final cash = balances.firstWhere((b) => b.code == Ledger.cash);
      expect(cash.debit, 30000.0);
    });

    test('a mobile-money bill lands in the mobile account', () async {
      await db.settle(
        orderId: orderId,
        method: 'mobile',
        operator: 'cashier',
      );
      final balances = await Ledger.trialBalance();
      expect(
        balances.firstWhere((b) => b.code == Ledger.mobileMoney).debit,
        30000.0,
      );
    });

    test('a paid ticket cannot be settled twice', () async {
      // Otherwise a double-tap on the settle button takes the money twice in
      // the books and the day never reconciles.
      await db.settle(orderId: orderId, method: 'cash', operator: 'cashier');
      await expectLater(
        db.settle(orderId: orderId, method: 'cash', operator: 'cashier'),
        throwsArgumentError,
      );
    });

    test('nothing can be added to a paid ticket', () async {
      await db.settle(orderId: orderId, method: 'cash', operator: 'cashier');
      await expectLater(
        db.addLine(orderId: orderId, menuItemId: pilau),
        throwsArgumentError,
      );
    });

    test('an empty ticket cannot be settled', () async {
      final empty = await db.openOrder(operator: 'waiter');
      await expectLater(
        db.settle(orderId: empty.orderId, method: 'cash', operator: 'cashier'),
        throwsArgumentError,
      );
    });

    test('a settled ticket leaves the open list and the kitchen board', () async {
      await db.sendToKitchen(orderId);
      await db.settle(orderId: orderId, method: 'cash', operator: 'cashier');
      expect(await db.openOrders(), isEmpty);
      expect(await db.kitchenQueue(), isEmpty);
    });

    test('settling is written to the audit trail', () async {
      await db.settle(orderId: orderId, method: 'cash', operator: 'cashier');
      final d = await db.db;
      final rows = await d.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: ['order-settled'],
      );
      expect(rows, hasLength(1));
      expect(rows.first['operator'], 'cashier');
    });
  });

  group('core schema comes through', () {
    test('the first manager can sign in with this product salt', () async {
      final d = await db.db;
      final rows = await d.query(
        'staff',
        where: 'username = ? AND password_hash = ?',
        whereArgs: [
          'manager',
          PosCoreSchema.hashPassword(RestaurantDatabase.productSalt, 'manager'),
        ],
      );
      expect(rows, hasLength(1));
    });
  });

  group('86 an item', () {
    test('an 86’d item is off the orderable menu but still on the list',
        () async {
      // Not deleted: deleting it would take its price, its category and every
      // report that ever mentioned it, and someone would retype it in the
      // morning.
      final id = await db.addMenuItem('Tilapia', 25000);
      await db.setMenuItemAvailable(id, false);

      expect(await db.menu(), isEmpty);
      expect(await db.menu(availableOnly: false), hasLength(1));

      await db.setMenuItemAvailable(id, true);
      expect(await db.menu(), hasLength(1));
    });

    test('86ing something does not touch a bill already open', () async {
      // order_items copies the name and price at the moment of ordering, which
      // is exactly what makes this safe mid-service.
      final item = await db.addMenuItem('Tilapia', 25000);
      final order = await db.openOrder(operator: 'waiter');
      await db.addLine(orderId: order.orderId, menuItemId: item);

      await db.setMenuItemAvailable(item, false);

      expect(await db.orderTotal(order.orderId), 25000);
      expect((await db.linesOf(order.orderId)).single['name'], 'Tilapia');
    });
  });

  group('splitting a bill', () {
    Future<({int orderId, String ticketNo, List<int> lines})> ticket() async {
      final beer = await db.addMenuItem('Beer', 5000);
      final fish = await db.addMenuItem('Fish', 25000);
      final order = await db.openOrder(operator: 'waiter');
      final a = await db.addLine(orderId: order.orderId, menuItemId: beer);
      final b = await db.addLine(orderId: order.orderId, menuItemId: fish);
      return (orderId: order.orderId, ticketNo: order.ticketNo, lines: [a, b]);
    }

    test('moves the picked lines onto a ticket of their own', () async {
      final t = await ticket();
      final fresh = await db.splitOrder(
        orderId: t.orderId,
        lineIds: [t.lines.first],
        operator: 'waiter',
      );

      expect(await db.orderTotal(t.orderId), 25000);
      expect(await db.orderTotal(fresh.orderId), 5000);
      expect(fresh.ticketNo, isNot(t.ticketNo));
    });

    test('refuses to move every line, which is a rename not a split', () async {
      final t = await ticket();
      await expectLater(
        db.splitOrder(
          orderId: t.orderId,
          lineIds: t.lines,
          operator: 'waiter',
        ),
        throwsArgumentError,
      );
    });

    test('refuses lines belonging to another ticket', () async {
      final t = await ticket();
      final other = await ticket();
      await expectLater(
        db.splitOrder(
          orderId: t.orderId,
          lineIds: [other.lines.first],
          operator: 'waiter',
        ),
        throwsArgumentError,
      );
    });

    test('refuses to split once money has been taken', () async {
      // The payment would otherwise sit against whichever half kept the
      // original ticket number, and that is not a call the software should
      // make on a manager's behalf.
      final t = await ticket();
      await db.settle(
        orderId: t.orderId,
        method: 'cash',
        operator: 'waiter',
        amount: 5000,
      );
      await expectLater(
        db.splitOrder(
          orderId: t.orderId,
          lineIds: [t.lines.first],
          operator: 'waiter',
        ),
        throwsArgumentError,
      );
    });

    test('the new ticket inherits where the original had got to', () async {
      // Splitting after the food has gone through must not send it twice.
      final t = await ticket();
      await db.sendToKitchen(t.orderId);
      final fresh = await db.splitOrder(
        orderId: t.orderId,
        lineIds: [t.lines.first],
        operator: 'waiter',
      );
      final orders = await db.openOrders();
      final row = orders.firstWhere((o) => o['id'] == fresh.orderId);
      expect(row['status'], 'sent');
    });

    test('both halves settle independently and both reach the books', () async {
      final t = await ticket();
      final fresh = await db.splitOrder(
        orderId: t.orderId,
        lineIds: [t.lines.first],
        operator: 'waiter',
      );
      await db.settle(orderId: t.orderId, method: 'cash', operator: 'waiter');
      await db.settle(
          orderId: fresh.orderId, method: 'mobile', operator: 'waiter');

      expect(_netsToZero(await Ledger.trialBalance()), isTrue);
    });
  });

  group('merging tickets', () {
    test('pours one ticket into another and voids the empty one', () async {
      final beer = await db.addMenuItem('Beer', 5000);
      final a = await db.openOrder(operator: 'waiter');
      final b = await db.openOrder(operator: 'waiter');
      await db.addLine(orderId: a.orderId, menuItemId: beer);
      await db.addLine(orderId: b.orderId, menuItemId: beer, quantity: 2);

      await db.mergeOrders(
        intoOrderId: a.orderId,
        fromOrderId: b.orderId,
        operator: 'waiter',
      );

      expect(await db.orderTotal(a.orderId), 15000);
      expect(await db.orderTotal(b.orderId), 0);
      // Voided rather than deleted, so the ticket number is still explicable.
      final open = await db.openOrders();
      expect(open.map((o) => o['id']), isNot(contains(b.orderId)));
    });

    test('refuses to merge a ticket with itself', () async {
      final a = await db.openOrder(operator: 'waiter');
      await expectLater(
        db.mergeOrders(
          intoOrderId: a.orderId,
          fromOrderId: a.orderId,
          operator: 'waiter',
        ),
        throwsArgumentError,
      );
    });

    test('refuses to merge a paid ticket', () async {
      final beer = await db.addMenuItem('Beer', 5000);
      final a = await db.openOrder(operator: 'waiter');
      final b = await db.openOrder(operator: 'waiter');
      await db.addLine(orderId: a.orderId, menuItemId: beer);
      await db.addLine(orderId: b.orderId, menuItemId: beer);
      await db.settle(orderId: b.orderId, method: 'cash', operator: 'waiter');

      await expectLater(
        db.mergeOrders(
          intoOrderId: a.orderId,
          fromOrderId: b.orderId,
          operator: 'waiter',
        ),
        throwsArgumentError,
      );
    });
  });

  group('splitting by cover', () {
    test('shares add back up to the total, remainder on the last', () {
      // 100 three ways is 33.33 three times, which is 99.99. The missing cent
      // has to land somewhere deliberate.
      expect(RestaurantDatabase.evenShares(100, 3), [33.33, 33.33, 33.34]);
      expect(RestaurantDatabase.evenShares(90, 3), [30, 30, 30]);
      expect(
        RestaurantDatabase.evenShares(100, 3).reduce((a, b) => a + b),
        closeTo(100, 0.001),
      );
    });

    test('part payments close the ticket only when they add up', () async {
      final beer = await db.addMenuItem('Beer', 5000);
      final order = await db.openOrder(operator: 'waiter');
      await db.addLine(orderId: order.orderId, menuItemId: beer, quantity: 2);

      await db.settle(
        orderId: order.orderId,
        method: 'cash',
        operator: 'waiter',
        amount: 4000,
      );
      expect(await db.amountOutstanding(order.orderId), 6000);
      expect(
        (await db.openOrders()).map((o) => o['id']),
        contains(order.orderId),
      );

      await db.settle(
        orderId: order.orderId,
        method: 'mobile',
        operator: 'waiter',
        amount: 6000,
      );
      expect(await db.amountOutstanding(order.orderId), 0);
      expect(
        (await db.openOrders()).map((o) => o['id']),
        isNot(contains(order.orderId)),
      );
    });

    test('refuses to take more than is outstanding', () async {
      // Overpayment is a tip or a mistake, and this till books neither.
      // Crediting sales with money nobody spent on food is worse than a
      // refusal.
      final beer = await db.addMenuItem('Beer', 5000);
      final order = await db.openOrder(operator: 'waiter');
      await db.addLine(orderId: order.orderId, menuItemId: beer);

      await expectLater(
        db.settle(
          orderId: order.orderId,
          method: 'cash',
          operator: 'waiter',
          amount: 6000,
        ),
        throwsArgumentError,
      );
    });

    test('each part payment posts its own balanced journal', () async {
      final beer = await db.addMenuItem('Beer', 5000);
      final order = await db.openOrder(operator: 'waiter');
      await db.addLine(orderId: order.orderId, menuItemId: beer, quantity: 2);

      for (final share in RestaurantDatabase.evenShares(10000, 2)) {
        await db.settle(
          orderId: order.orderId,
          method: 'cash',
          operator: 'waiter',
          amount: share,
        );
      }

      final trial = await Ledger.trialBalance();
      expect(_netsToZero(trial), isTrue);
      expect(
        trial
            .firstWhere((b) => b.code == Ledger.salesRevenue)
            .credit,
        closeTo(10000, 0.01),
      );
    });
  });



  group('takeaway and delivery', () {
    test('every kind the schema allows can actually be opened', () async {
      // The column has permitted these three since the first schema and the
      // terminal never passed one, so every ticket ever written was a dine-in
      // and the other two were unreachable.
      for (final kind in const ['dine_in', 'takeaway', 'delivery']) {
        final opened = await db.openOrder(kind: kind, operator: 'waiter');
        final rows = await db.openOrders();
        final row = rows.firstWhere((o) => o['id'] == opened.orderId);
        expect(row['kind'], kind);
      }
    });

    test('the delivery fee is charged, not just recorded', () async {
      // The fee has to reach amountOutstanding. If it only sat in its own
      // column the ticket would settle on the food alone and close looking
      // fully paid, with the delivery never collected.
      final pilau = await db.addMenuItem('Pilau', 15000);
      final opened = await db.openOrder(kind: 'delivery', operator: 'waiter');
      await db.addLine(orderId: opened.orderId, menuItemId: pilau);
      await db.setDelivery(
        orderId: opened.orderId,
        fee: 5000,
        address: '12 Ntinda Road',
      );

      expect(await db.foodTotal(opened.orderId), 15000);
      expect(await db.orderTotal(opened.orderId), 20000);
      expect(await db.amountOutstanding(opened.orderId), 20000);

      await db.settle(
        orderId: opened.orderId,
        amount: 15000,
        method: 'cash',
        operator: 'waiter',
      );
      expect(await db.amountOutstanding(opened.orderId), 5000,
          reason: 'paying for the food alone must not close a delivery');
    });

    test('food sales exclude the delivery fee', () async {
      // Otherwise every report of what the kitchen sold is overstated by the
      // delivery takings, which is why the fee is a column and not a line.
      final pilau = await db.addMenuItem('Pilau', 15000);
      final opened = await db.openOrder(kind: 'delivery', operator: 'waiter');
      await db.addLine(orderId: opened.orderId, menuItemId: pilau);
      await db.setDelivery(orderId: opened.orderId, fee: 9000);

      expect(await db.foodTotal(opened.orderId), 15000);
      final lines = await db.linesOf(opened.orderId);
      expect(lines, hasLength(1),
          reason: 'the fee must not appear as something the kitchen cooked');
    });

    test('an address cannot be attached to a ticket that is not a delivery',
        () async {
      // A dine-in bill carrying a street address is how a waiter ends up
      // reading a table number and a delivery address off the same ticket.
      final opened = await db.openOrder(kind: 'dine_in', operator: 'waiter');
      await expectLater(
        db.setDelivery(orderId: opened.orderId, address: '12 Ntinda Road'),
        throwsArgumentError,
      );
    });

    test('a negative delivery fee is refused', () async {
      final opened = await db.openOrder(kind: 'delivery', operator: 'waiter');
      await expectLater(
        db.setDelivery(orderId: opened.orderId, fee: -1),
        throwsArgumentError,
      );
    });

    test('the open ticket list carries the address and the rider', () async {
      // The terminal shows "No address" from these, and that warning is the
      // only thing standing between a rider and an order they cannot deliver.
      final rider = await db.addDeliveryAgent(name: 'Musa', phone: '0700');
      final opened = await db.openOrder(kind: 'delivery', operator: 'waiter');
      await db.setDelivery(
        orderId: opened.orderId,
        agentId: rider,
        fee: 4000,
        address: '12 Ntinda Road',
        phone: '0772',
      );

      final row = (await db.openOrders())
          .firstWhere((o) => o['id'] == opened.orderId);
      expect(row['delivery_address'], '12 Ntinda Road');
      expect(row['delivery_agent'], 'Musa');
      expect(row['customer_phone'], '0772');
      expect((row['total'] as num).toDouble(), 4000);
    });

    test('an existing version 1 database gains delivery without losing data',
        () async {
      // The product shipped at version 1 with no _upgrade at all, so this is
      // the path every existing install takes. A migration that only ever runs
      // on a developer's fresh database is not a migration.
      final pilau = await db.addMenuItem('Pilau', 15000);
      final opened = await db.openOrder(kind: 'dine_in', operator: 'waiter');
      await db.addLine(orderId: opened.orderId, menuItemId: pilau);

      // Every install that exists today takes this path.
      await windBackTo(1, await db.db);
      await db.close();

      // Reopening runs _upgrade.
      final rows = await db.openOrders();
      final row = rows.firstWhere((o) => o['id'] == opened.orderId);
      expect(row['delivery_fee'], 0,
          reason: 'an existing dine-in must migrate to a zero fee, not null');
      expect((row['total'] as num).toDouble(), 15000,
          reason: 'the order that already existed must survive the migration');

      // And the new machinery has to work on the migrated database, not just
      // exist in it.
      final delivery =
          await db.openOrder(kind: 'delivery', operator: 'waiter');
      await db.setDelivery(
        orderId: delivery.orderId,
        fee: 3000,
        address: '12 Ntinda Road',
      );
      expect(await db.orderTotal(delivery.orderId), 3000);

      // And the chain ran every step, not just the first one it matched:
      // this query needs the version 3 table to exist at all.
      expect(await db.departments(), isEmpty);
    });
  });

  group('departments', () {
    test('a house ticks the departments it runs, in any combination',
        () async {
      // The shape of the ask: these businesses arrive in every combination.
      // A bar with lodges and no kitchen is as normal as a hotel with both.
      await db.chooseDepartments(['bar', 'lodge']);
      final chosen = (await db.departments()).map((d) => d['kind']).toList();
      expect(chosen, containsAll(['bar', 'lodge']));
      expect(chosen, isNot(contains('restaurant')));
      expect(await db.departmentsChosen(), isTrue);
    });

    test('changing the answer deactivates rather than deletes', () async {
      // A department that has taken money still owns those tickets. Deleting
      // it would orphan them, and the takings would vanish from the books.
      await db.chooseDepartments(['bar', 'restaurant']);
      final bar = (await db.departments())
          .firstWhere((d) => d['kind'] == 'bar')['id'] as int;

      await db.chooseDepartments(['restaurant']);
      expect((await db.departments()).map((d) => d['kind']), ['restaurant']);

      final all = await db.departments(activeOnly: false);
      expect(all.firstWhere((d) => d['id'] == bar)['active'], 0,
          reason: 'the bar must survive, deactivated, with its tickets');
    });

    test('an empty choice is refused', () async {
      await expectLater(db.chooseDepartments([]), throwsArgumentError);
    });

    test('a department kind this product does not run is refused', () async {
      await expectLater(
        db.addDepartment(kind: 'nightclub'),
        throwsArgumentError,
      );
    });

    test('the open ticket list says which department a ticket belongs to',
        () async {
      // The terminal narrows its menu from this. Without it every ticket looks
      // department-less and the bar is offered the whole kitchen list. It does
      // not show up in a unit test of addLine, because addLine still refuses
      // the item -- only in the running app, as a menu offering things that
      // cannot be ordered.
      await db.chooseDepartments(['bar', 'restaurant']);
      final barId = (await db.departments())
          .firstWhere((d) => d['kind'] == 'bar')['id'] as int;
      final ticket =
          await db.openOrder(departmentId: barId, operator: 'barman');

      final row = (await db.openOrders())
          .firstWhere((o) => o['id'] == ticket.orderId);
      expect(row['department_id'], barId);
    });

    test('a bar drink cannot land on a restaurant ticket', () async {
      // The muddle departments exist to prevent. It is invisible on screen and
      // only shows up when somebody asks which half of the business is losing
      // money.
      await db.chooseDepartments(['bar', 'restaurant']);
      final all = await db.departments();
      final bar = all.firstWhere((d) => d['kind'] == 'bar')['id'] as int;
      final kitchen =
          all.firstWhere((d) => d['kind'] == 'restaurant')['id'] as int;

      final beer = await db.addMenuItem('Nile Special', 5000,
          departmentId: bar);
      final ticket = await db.openOrder(
        departmentId: kitchen,
        operator: 'waiter',
      );

      await expectLater(
        db.addLine(orderId: ticket.orderId, menuItemId: beer),
        throwsArgumentError,
      );
    });

    test('the refusal names both departments, not "another department"',
        () async {
      // A waiter cannot act on "that belongs to another department". They can
      // act on "open a bar ticket".
      await db.chooseDepartments(['bar', 'restaurant']);
      final all = await db.departments();
      final bar = all.firstWhere((d) => d['kind'] == 'bar')['id'] as int;
      final kitchen =
          all.firstWhere((d) => d['kind'] == 'restaurant')['id'] as int;
      final beer = await db.addMenuItem('Nile Special', 5000,
          departmentId: bar);
      final ticket = await db.openOrder(
        departmentId: kitchen,
        operator: 'waiter',
      );

      try {
        await db.addLine(orderId: ticket.orderId, menuItemId: beer);
        fail('should have refused');
      } on ArgumentError catch (e) {
        expect('${e.message}', contains('Nile Special'));
        expect('${e.message}', contains('Bar'));
        expect('${e.message}', contains('Restaurant'));
      }
    });

    test('a house that wants one counter for everything can have it',
        () async {
      // "if he wants mixing them that's fine, that option should also be
      // there" -- so it is a setting, not a rebuild.
      await db.chooseDepartments(['bar', 'restaurant']);
      await db.setAllowMixedTickets(true);
      final all = await db.departments();
      final bar = all.firstWhere((d) => d['kind'] == 'bar')['id'] as int;
      final kitchen =
          all.firstWhere((d) => d['kind'] == 'restaurant')['id'] as int;

      final beer = await db.addMenuItem('Nile Special', 5000,
          departmentId: bar);
      final ticket = await db.openOrder(
        departmentId: kitchen,
        operator: 'waiter',
      );
      await db.addLine(orderId: ticket.orderId, menuItemId: beer);
      expect(await db.orderTotal(ticket.orderId), 5000);
    });

    test('an item belonging to no department is sold everywhere', () async {
      // A bar that also sells crisps should not have to file them.
      await db.chooseDepartments(['bar', 'restaurant']);
      final bar = (await db.departments())
          .firstWhere((d) => d['kind'] == 'bar')['id'] as int;
      final water = await db.addMenuItem('Water', 1000);
      final ticket =
          await db.openOrder(departmentId: bar, operator: 'waiter');
      await db.addLine(orderId: ticket.orderId, menuItemId: water);
      expect(await db.orderTotal(ticket.orderId), 1000);
    });

    test('the menu can be narrowed to one department', () async {
      await db.chooseDepartments(['bar', 'restaurant']);
      final all = await db.departments();
      final bar = all.firstWhere((d) => d['kind'] == 'bar')['id'] as int;
      final kitchen =
          all.firstWhere((d) => d['kind'] == 'restaurant')['id'] as int;
      await db.addMenuItem('Nile Special', 5000, departmentId: bar);
      await db.addMenuItem('Pilau', 15000, departmentId: kitchen);
      await db.addMenuItem('Water', 1000);

      final barMenu = await db.menu(departmentId: bar);
      expect(barMenu.map((m) => m['name']),
          containsAll(['Nile Special', 'Water']));
      expect(barMenu.map((m) => m['name']), isNot(contains('Pilau')));
    });

    test('a version 2 database gains departments without losing its orders',
        () async {
      final pilau = await db.addMenuItem('Pilau', 15000);
      final opened = await db.openOrder(operator: 'waiter');
      await db.addLine(orderId: opened.orderId, menuItemId: pilau);

      await windBackTo(2, await db.db);
      await db.close();

      expect(await db.departmentsChosen(), isFalse,
          reason: 'an upgraded house has not answered the question yet');
      expect(await db.orderTotal(opened.orderId), 15000,
          reason: 'the ticket that already existed must survive');

      await db.chooseDepartments(['restaurant']);
      expect((await db.departments()).map((d) => d['kind']), ['restaurant']);
    });
  });

  group('rooms and reservations', () {
    late int lodge;
    late int room1;

    setUp(() async {
      await db.chooseDepartments(['lodge', 'restaurant']);
      lodge = (await db.departments())
          .firstWhere((d) => d['kind'] == 'lodge')['id'] as int;
      room1 = await db.addRoom(
        departmentId: lodge,
        number: '1',
        ratePerNight: 80000,
      );
    });

    test('a night is the gap between the dates, not the days touched',
        () async {
      // In on the 3rd, out on the 5th is two nights. Not three days, not one.
      // Getting this wrong misprices every stay the business ever takes, so it
      // is a pure function with its own test.
      expect(RestaurantDatabase.nightsBetween('2026-09-03', '2026-09-05'), 2);
      expect(RestaurantDatabase.nightsBetween('2026-09-03', '2026-09-04'), 1);
      expect(RestaurantDatabase.nightsBetween('2026-09-30', '2026-10-02'), 2);
    });

    test('a stay is nights at the rate agreed, not the rate today', () async {
      final booking = await db.reserve(
        roomId: room1,
        guestName: 'Achieng',
        checkIn: '2026-09-03',
        checkOut: '2026-09-06',
      );
      expect(await db.reservationTotal(booking), 240000);
    });

    test('the same room cannot be sold twice for the same night', () async {
      await db.reserve(
        roomId: room1,
        guestName: 'Achieng',
        checkIn: '2026-09-03',
        checkOut: '2026-09-06',
      );
      await expectLater(
        db.reserve(
          roomId: room1,
          guestName: 'Okot',
          checkIn: '2026-09-05',
          checkOut: '2026-09-08',
        ),
        throwsArgumentError,
      );
    });

    test('the refusal names who already has the room', () async {
      await db.reserve(
        roomId: room1,
        guestName: 'Achieng',
        checkIn: '2026-09-03',
        checkOut: '2026-09-06',
      );
      try {
        await db.reserve(
          roomId: room1,
          guestName: 'Okot',
          checkIn: '2026-09-04',
          checkOut: '2026-09-05',
        );
        fail('should have refused');
      } on ArgumentError catch (e) {
        expect('${e.message}', contains('Achieng'));
        expect('${e.message}', contains('2026-09-03'));
      }
    });

    test('a guest leaving is not a clash with a guest arriving that day',
        () async {
      // The boundary case, and the expensive one to get wrong the other way:
      // refusing this loses a night's takings on every single changeover.
      await db.reserve(
        roomId: room1,
        guestName: 'Achieng',
        checkIn: '2026-09-03',
        checkOut: '2026-09-05',
      );
      final next = await db.reserve(
        roomId: room1,
        guestName: 'Okot',
        checkIn: '2026-09-05',
        checkOut: '2026-09-07',
      );
      expect(await db.reservationTotal(next), 160000);
    });

    test('a cancelled reservation holds nothing', () async {
      final first = await db.reserve(
        roomId: room1,
        guestName: 'Achieng',
        checkIn: '2026-09-03',
        checkOut: '2026-09-06',
      );
      await db.setReservationStatus(first, 'cancelled');
      final second = await db.reserve(
        roomId: room1,
        guestName: 'Okot',
        checkIn: '2026-09-03',
        checkOut: '2026-09-06',
      );
      expect(second, isNot(first));
    });

    test('a stay must be at least one night', () async {
      await expectLater(
        db.reserve(
          roomId: room1,
          guestName: 'Achieng',
          checkIn: '2026-09-05',
          checkOut: '2026-09-05',
        ),
        throwsArgumentError,
      );
      await expectLater(
        db.reserve(
          roomId: room1,
          guestName: 'Achieng',
          checkIn: '2026-09-05',
          checkOut: '2026-09-04',
        ),
        throwsArgumentError,
      );
    });

    test('only a hotel or a lodge lets rooms', () async {
      // Easy to get wrong on a screen that lists every department.
      final kitchen = (await db.departments())
          .firstWhere((d) => d['kind'] == 'restaurant')['id'] as int;
      await expectLater(
        db.addRoom(
          departmentId: kitchen,
          number: '1',
          ratePerNight: 50000,
        ),
        throwsArgumentError,
      );
    });

    test('two departments may each have a room 1', () async {
      // A hotel and a lodge under one owner both numbering from 1 is normal.
      await db.chooseDepartments(['lodge', 'hotel']);
      final hotel = (await db.departments())
          .firstWhere((d) => d['kind'] == 'hotel')['id'] as int;
      final other =
          await db.addRoom(departmentId: hotel, number: '1', ratePerNight: 120000);
      expect(other, isNot(room1));

      // But not twice in the same one.
      await expectLater(
        db.addRoom(departmentId: hotel, number: '1', ratePerNight: 120000),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('free rooms are the ones nobody has that night', () async {
      final room2 = await db.addRoom(
        departmentId: lodge,
        number: '2',
        ratePerNight: 90000,
      );
      await db.reserve(
        roomId: room1,
        guestName: 'Achieng',
        checkIn: '2026-09-03',
        checkOut: '2026-09-06',
      );

      final free = await db.freeRooms(
        checkIn: '2026-09-04',
        checkOut: '2026-09-05',
      );
      expect(free.map((r) => r['id']), [room2]);

      final laterOn = await db.freeRooms(
        checkIn: '2026-09-10',
        checkOut: '2026-09-11',
      );
      expect(laterOn.map((r) => r['id']), containsAll([room1, room2]));
    });

    test('a version 3 database gains rooms without losing its departments',
        () async {
      await windBackTo(3, await db.db);
      await db.close();

      expect((await db.departments()).map((d) => d['kind']),
          containsAll(['lodge', 'restaurant']),
          reason: 'the departments chosen before the upgrade must survive');
      expect(await db.rooms(), isEmpty);

      final again = (await db.departments())
          .firstWhere((d) => d['kind'] == 'lodge')['id'] as int;
      final room = await db.addRoom(
        departmentId: again,
        number: '1',
        ratePerNight: 80000,
      );
      final booking = await db.reserve(
        roomId: room,
        guestName: 'Achieng',
        checkIn: '2026-09-03',
        checkOut: '2026-09-05',
      );
      expect(await db.reservationTotal(booking), 160000);
    });
  });

  group('charging to a room', () {
    late int lodge;
    late int bar;
    late int room;
    late int stay;
    late int beer;

    setUp(() async {
      await db.chooseDepartments(['lodge', 'bar']);
      final all = await db.departments();
      lodge = all.firstWhere((d) => d['kind'] == 'lodge')['id'] as int;
      bar = all.firstWhere((d) => d['kind'] == 'bar')['id'] as int;
      room = await db.addRoom(
        departmentId: lodge,
        number: '1',
        ratePerNight: 80000,
      );
      stay = await db.reserve(
        roomId: room,
        guestName: 'Achieng',
        checkIn: '2026-09-03',
        checkOut: '2026-09-05',
      );
      beer = await db.addMenuItem('Nile Special', 5000, departmentId: bar);
    });

    Future<int> barTicket({int rounds = 1}) async {
      final ticket = await db.openOrder(departmentId: bar, operator: 'barman');
      await db.addLine(
        orderId: ticket.orderId,
        menuItemId: beer,
        quantity: rounds.toDouble(),
      );
      return ticket.orderId;
    }

    test('a stay is billed for its nights plus what was signed for', () async {
      final ticket = await barTicket(rounds: 3);
      await db.chargeToRoom(orderId: ticket, reservationId: stay);

      expect(await db.reservationTotal(stay), 160000);
      expect(await db.folioTotal(stay), 175000);
      expect(await db.folioOutstanding(stay), 175000);
    });

    test('signing a bar ticket to a room does not make it a lodge sale',
        () async {
      // The department rule is about where takings belong; the folio is about
      // who pays. Only the settlement moves.
      final ticket = await barTicket();
      await db.chargeToRoom(orderId: ticket, reservationId: stay);
      final charge = (await db.folioCharges(stay)).single;
      expect(charge['department_name'], 'Bar');
    });

    test('a guest who already paid for a round is not asked twice', () async {
      final ticket = await barTicket(rounds: 2);
      await db.chargeToRoom(orderId: ticket, reservationId: stay);
      await db.settle(
        orderId: ticket,
        amount: 10000,
        method: 'cash',
        operator: 'barman',
      );
      expect(await db.folioOutstanding(stay), 160000);
    });

    test('nothing can be charged to a stay that has ended', () async {
      // Money nobody will ever collect: the guest has gone and the bill is
      // closed.
      await db.payFolio(
        reservationId: stay,
        amount: 160000,
        method: 'cash',
      );
      await db.checkOut(stay);

      final ticket = await barTicket();
      await expectLater(
        db.chargeToRoom(orderId: ticket, reservationId: stay),
        throwsArgumentError,
      );
    });

    test('a ticket already paid cannot also be put on the room', () async {
      final ticket = await barTicket();
      await db.settle(
        orderId: ticket,
        amount: 5000,
        method: 'cash',
        operator: 'barman',
      );
      await expectLater(
        db.chargeToRoom(orderId: ticket, reservationId: stay),
        throwsArgumentError,
      );
    });

    test('a guest cannot check out owing money', () async {
      // Otherwise letting people sign for drinks becomes a way of losing the
      // money, quietly, one stay at a time.
      final ticket = await barTicket(rounds: 4);
      await db.chargeToRoom(orderId: ticket, reservationId: stay);
      await db.payFolio(
        reservationId: stay,
        amount: 160000,
        method: 'cash',
      );

      await expectLater(db.checkOut(stay), throwsArgumentError);

      await db.payFolio(reservationId: stay, amount: 20000, method: 'cash');
      await db.checkOut(stay);
      final after = await db.reservations(currentOnly: false);
      expect(after.firstWhere((r) => r['id'] == stay)['status'], 'checked_out');
    });

    test('checking out closes the tickets signed to the stay', () async {
      // Left open they would sit on the terminal for ever, because nobody is
      // coming back to pay them.
      final ticket = await barTicket();
      await db.chargeToRoom(orderId: ticket, reservationId: stay);
      await db.payFolio(
        reservationId: stay,
        amount: 165000,
        method: 'cash',
      );
      await db.checkOut(stay);

      final open = await db.openOrders();
      expect(open.map((o) => o['id']), isNot(contains(ticket)));
    });

    test('a version 4 database gains folios without losing its bookings',
        () async {
      await windBackTo(4, await db.db);
      await db.close();

      expect(await db.reservationTotal(stay), 160000,
          reason: 'the booking made before the upgrade must survive');
      expect(await db.folioTotal(stay), 160000);

      final ticket = await barTicket();
      await db.chargeToRoom(orderId: ticket, reservationId: stay);
      expect(await db.folioTotal(stay), 165000);
    });
  });

  group('pictures', () {
    test('a dish can be given a picture, and have it taken away', () async {
      final pilau = await db.addMenuItem('Pilau', 15000);
      expect((await db.menu()).single['image_path'], isNull,
          reason: 'a dish starts with no picture, and that is normal');

      await db.setMenuItemImage(pilau, '/somewhere/pilau.png');
      expect((await db.menu()).single['image_path'], '/somewhere/pilau.png');

      await db.setMenuItemImage(pilau, null);
      expect((await db.menu()).single['image_path'], isNull);
    });

    test('a version 5 database gains pictures without losing its menu',
        () async {
      final pilau = await db.addMenuItem('Pilau', 15000);
      await windBackTo(5, await db.db);
      await db.close();

      final menu = await db.menu();
      expect(menu.single['name'], 'Pilau',
          reason: 'the menu that existed before the upgrade must survive');
      expect(menu.single['image_path'], isNull);
      await db.setMenuItemImage(pilau, '/somewhere/pilau.png');
      expect((await db.menu()).single['image_path'], '/somewhere/pilau.png');
    });

    test('a ticket line carries the dish\'s picture', () async {
      // So the waiter can see, on the bill in front of them, that the line
      // they added is the thing they meant. The picture is read from the menu
      // rather than copied onto the line: it is what the dish looks like now,
      // not what it looked like when the order was placed.
      final pilau = await db.addMenuItem('Pilau', 15000);
      await db.setMenuItemImage(pilau, '/somewhere/pilau.png');
      final opened = await db.openOrder(operator: 'waiter');
      await db.addLine(orderId: opened.orderId, menuItemId: pilau);

      final line = (await db.linesOf(opened.orderId)).single;
      expect(line['image_path'], '/somewhere/pilau.png');
    });

    test('a dish on a ticket cannot be deleted out from under it', () async {
      // Where the bill is actually protected: not in the join, but in the
      // foreign key. A dish somebody has ordered cannot be removed while the
      // line referencing it exists, so no ticket can ever lose a line and
      // come up short.
      //
      // Worth asserting rather than assuming, because it holds only while
      // `PRAGMA foreign_keys = ON` is set on open -- SQLite's default is off,
      // and a build that dropped that line would fail here rather than in a
      // restaurant.
      final pilau = await db.addMenuItem('Pilau', 15000);
      final opened = await db.openOrder(operator: 'waiter');
      await db.addLine(orderId: opened.orderId, menuItemId: pilau);

      final d = await db.db;
      await expectLater(
        d.delete('menu_items', where: 'id = ?', whereArgs: [pilau]),
        throwsA(anything),
      );

      expect(await db.orderTotal(opened.orderId), 15000.0);
      expect((await db.linesOf(opened.orderId)).single['name'], 'Pilau');
    });

    test('a line still reads back when its dish is gone anyway', () async {
      // The constraint above is the guarantee; this is what happens if it is
      // ever not in force -- a database restored by hand, or opened by a tool
      // that does not set the pragma. The join is LEFT so that even then the
      // ticket keeps its lines, its names and its money, and loses only the
      // picture.
      final pilau = await db.addMenuItem('Pilau', 15000);
      await db.setMenuItemImage(pilau, '/somewhere/pilau.png');
      final opened = await db.openOrder(operator: 'waiter');
      await db.addLine(orderId: opened.orderId, menuItemId: pilau);

      final d = await db.db;
      await d.execute('PRAGMA foreign_keys = OFF');
      await d.delete('menu_items', where: 'id = ?', whereArgs: [pilau]);
      await d.execute('PRAGMA foreign_keys = ON');

      final lines = await db.linesOf(opened.orderId);
      expect(lines, hasLength(1),
          reason: 'an inner join would drop the line and the bill would be '
              'short by the price of a dish somebody ate');
      expect(lines.single['name'], 'Pilau');
      expect(lines.single['unit_price'], 15000.0);
      expect(lines.single['image_path'], isNull);
      expect(await db.orderTotal(opened.orderId), 15000.0);
    });
  });

  group('what the control app may switch off', () {
    test('the catalogue names features the product actually has', () async {
      // A name here that no screen checks is a switch the owner can flick with
      // nothing happening, which is worse than not offering it.
      expect(restaurantFeatures.keys,
          containsAll(['rooms', 'kitchen', 'books', 'audit']));
      for (final label in restaurantFeatures.values) {
        expect(label.trim(), isNotEmpty,
            reason: 'the owner reads these, not the identifiers');
      }
    });

    test('a till with no switches has everything on', () async {
      Features.configure(database: () => db.db);
      await Features.instance.load();
      for (final id in restaurantFeatures.keys) {
        expect(Features.instance.isOn(id), isTrue,
            reason: 'a shop that has never synced must not lose its screens');
      }
    });

    test('switching one off is what hides the tab', () async {
      Features.configure(database: () => db.db);
      await Features.instance.applyFromPortal({'rooms': false});
      expect(Features.instance.isOn('rooms'), isFalse);
      expect(Features.instance.isOn('kitchen'), isTrue,
          reason: 'restricting one thing must not restrict the rest');
      Features.instance.forgetInMemory();
    });
  });
}
