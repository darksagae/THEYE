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
