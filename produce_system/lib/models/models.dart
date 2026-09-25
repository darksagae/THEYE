import 'dart:math';

import '../config/produce_config.dart';

class Session {
  Session._();
  static final Session instance = Session._();
  int? accountId;
  String username = '';
  String role = '';

  /// The tabs a manager has granted this staff account, beyond POE.
  Set<String> tabs = {};

  bool get isManager => role == 'manager';

  /// Whether the signed-in account may open [tab] (one of [TabAccess.ids]).
  bool can(String tab) =>
      isManager || tab == TabAccess.poe || tabs.contains(tab);

  /// Loans — who owes the yard and whom the yard owes — are the manager's
  /// alone, and cannot be granted.
  bool get seesLoans => isManager;

  void clear() {
    accountId = null;
    username = '';
    role = '';
    tabs = {};
  }
}

/// The tabs, by a name that does not change when a label does.
class TabAccess {
  TabAccess._();
  static const poe = 'poe';
  static const offloading = 'offloading';
  static const onloading = 'onloading';
  static const trucks = 'trucks';
  static const expenses = 'expenses';
  static const settings = 'settings';

  /// What a manager can hand a staff account, with the label they see.
  static const grantable = <(String, String)>[
    (offloading, 'Offloading'),
    (onloading, 'Onloading'),
    (trucks, 'Trucks'),
    (expenses, 'Expenses'),
    (settings, 'Settings'),
  ];

  /// The tabs this account opens, in sidebar order.
  ///
  /// The sidebar is built from this rather than shown and then refused — a
  /// tab that opens onto "you may not see this" is worse than a tab that is
  /// not there. Kept out of the widget so it can be read at a glance and
  /// tested without pumping a screen.
  static List<(String, String)> visibleTo(Session session) => [
        (poe, 'POE'),
        (offloading, 'Offloading'),
        (onloading, 'Onloading'),
        (trucks, 'Trucks'),
        // The loans inside Expenses are the manager's alone, so a staff
        // member granted it gets the shorter name and the expenses only.
        (expenses, session.seesLoans ? 'Expenses & Loans' : 'Expenses'),
        (settings, 'Settings'),
      ].where((t) => session.can(t.$1)).toList();

  static Set<String> parse(String? raw) => {
        for (final t in (raw ?? '').split(','))
          if (grantable.any((g) => g.$1 == t.trim())) t.trim(),
      };

  static String encode(Set<String> tabs) => [
        for (final g in grantable)
          if (tabs.contains(g.$1)) g.$1,
      ].join(',');
}

/// All the numbers for one truck's table, computed from its bag weights.
class TruckTotals {
  final List<double> weights;
  final double pricePerKg;

  TruckTotals(this.weights, this.pricePerKg);

  int get bags => weights.length;
  double get totalKg => weights.fold(0.0, (a, w) => a + w);

  /// Amount owed to the seller (farmer): total kg × buying price.
  double get farmerAmount => totalKg * pricePerKg;

  /// Workers' pay: per-bag rate depends on the bag's weight
  /// (below threshold = lower rate, at/above = higher rate).
  double get workersPay {
    final p = ProduceConfig.instance.profile;
    return weights.fold(0.0, (a, w) => a + p.payForBag(w));
  }

  /// Blocks of 5 lines with their balances — the paper-book layout.
  List<List<double>> get blocks {
    final out = <List<double>>[];
    for (var i = 0; i < weights.length; i += 5) {
      out.add(weights.sublist(
          i, i + 5 > weights.length ? weights.length : i + 5));
    }
    return out;
  }
}

/// One Point of Entry sheet's numbers, computed exactly as the yard's Excel
/// sheet computes them.
///
/// `cells` is indexed by position on the sheet — five to a column, columns
/// left to right — and an empty cell is 0, as it is in the spreadsheet.
class PoeTotals {
  static const int perColumn = 5;

  final List<double> cells;
  final double pricePerKg;
  final double laborPerBag;

  /// What these goods pay off of a loan the trader was advanced.
  final double loan;

  PoeTotals(this.cells,
      {required this.pricePerKg, required this.laborPerBag, this.loan = 0});

  /// The underlined figure under each column.
  List<double> columnTotals(int columns) => [
        for (var c = 0; c < columns; c++)
          [
            for (var r = 0; r < perColumn; r++)
              if (c * perColumn + r < cells.length) cells[c * perColumn + r],
          ].fold(0.0, (a, w) => a + w),
      ];

  double get total => cells.fold(0.0, (a, w) => a + w);

  /// Only a cell with a weight in it is a bag.
  int get bags => cells.where((w) => w > 0).length;

  double get labor => bags * laborPerBag;

  double get totalCash => total * pricePerKg;

  /// What the seller takes home: labour, and any loan these goods settle,
  /// come out of their cash.
  double get net => totalCash - labor - loan;

  /// How much of an outstanding loan these goods can settle: all of it, or
  /// as much as the goods are worth after labour when they fall short — the
  /// rest stays owed.
  double settleable(double balance) =>
      max(0, min(balance, totalCash - labor));
}

/// The loan holder a POE sheet belongs to, read off the name on the sheet.
///
/// The sheet carries whatever the operator will remember — "JUDE YELLOW" for
/// Jude's yellow beans — so a holder matches when the sheet's name is theirs,
/// or starts with theirs followed by a space. The longest match wins, so
/// "JUDE K" is not mistaken for "JUDE".
String? matchTrader(String sheetName, Iterable<String> holders) {
  final name = normalisePerson(sheetName);
  String? best;
  for (final h in holders) {
    if (h.isEmpty) continue;
    if ((name == h || name.startsWith('$h ')) &&
        (best == null || h.length > best.length)) {
      best = h;
    }
  }
  return best;
}

/// One spelling per person, so "jude ", "Jude" and "JUDE" are one ledger.
String normalisePerson(String raw) =>
    raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ');

/// A saved sheet's net from a row carrying `total_kg` and `bags` sums, so a
/// list can show it without loading every cell.
double poeRowNet(Map<String, Object?> s) =>
    ((s['total_kg'] as num) * (s['price_per_kg'] as num) -
            (s['bags'] as int) * (s['labor_per_bag'] as num) -
            ((s['loan_settled'] as num?) ?? 0))
        .toDouble();
