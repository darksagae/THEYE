import '../config/produce_config.dart';

class Session {
  Session._();
  static final Session instance = Session._();
  int? accountId;
  String username = '';
  String role = '';
  bool get isManager => role == 'manager';

  void clear() {
    accountId = null;
    username = '';
    role = '';
  }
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

  PoeTotals(this.cells, {required this.pricePerKg, required this.laborPerBag});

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

  /// What the seller takes home: labour comes out of their cash.
  double get net => totalCash - labor;
}
