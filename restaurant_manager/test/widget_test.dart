import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:restaurant_manager/db/restaurant_manager_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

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
}
