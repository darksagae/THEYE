import 'package:flutter_test/flutter_test.dart';

import 'package:produce_system/models/models.dart';

void main() {
  group('what an account may open', () {
    tearDown(Session.instance.clear);

    test('staff get POE and whatever the manager granted; loans never', () {
      final s = Session.instance
        ..role = 'staff'
        ..tabs = TabAccess.parse('offloading,expenses');
      expect(s.can(TabAccess.poe), isTrue);
      expect(s.can(TabAccess.offloading), isTrue);
      expect(s.can(TabAccess.expenses), isTrue);
      expect(s.can(TabAccess.onloading), isFalse);
      expect(s.can(TabAccess.settings), isFalse);
      // Expenses was granted; the loans inside it were not.
      expect(s.seesLoans, isFalse);
    });

    test('a fresh staff account has POE alone', () {
      final s = Session.instance..role = 'staff';
      expect(s.can(TabAccess.poe), isTrue);
      for (final (id, _) in TabAccess.grantable) {
        expect(s.can(id), isFalse, reason: id);
      }
    });

    test('a manager opens everything without being granted anything', () {
      final s = Session.instance..role = 'manager';
      expect(s.seesLoans, isTrue);
      for (final (id, _) in TabAccess.grantable) {
        expect(s.can(id), isTrue, reason: id);
      }
    });

    test('an unknown tab name in the column is ignored', () {
      expect(TabAccess.parse('offloading,nonsense, trucks '),
          {'offloading', 'trucks'});
      expect(TabAccess.encode({'trucks', 'offloading'}), 'offloading,trucks');
    });
  });

  group('the sidebar', () {
    tearDown(Session.instance.clear);

    List<String> labels() =>
        [for (final (_, label) in TabAccess.visibleTo(Session.instance)) label];

    test('a fresh staff account sees POE alone', () {
      Session.instance
        ..username = 'aisha'
        ..role = 'staff';
      expect(labels(), ['POE']);
    });

    test('a granted staff account sees those tabs, in sidebar order', () {
      Session.instance
        ..username = 'aisha'
        ..role = 'staff'
        ..tabs = TabAccess.parse('expenses,offloading');
      expect(labels(), ['POE', 'Offloading', 'Expenses']);
    });

    test('a manager sees every tab, and the loans in Expenses', () {
      Session.instance
        ..username = 'manager'
        ..role = 'manager';
      expect(labels(), [
        'POE',
        'Offloading',
        'Onloading',
        'Trucks',
        'Expenses & Loans',
        'Settings',
      ]);
    });
  });
}
