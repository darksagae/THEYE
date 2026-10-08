/// The arithmetic every tested strategy is made of, ported line for line
/// from the forward test (`tool/forward_test/engine.py`).
///
/// **Why a port and not a library.** These numbers were tested in that file.
/// An RSI from somewhere else -- seeded differently, smoothed differently --
/// is a different indicator, and the test results shown beside a strategy
/// would then describe something this app does not run. `test/strategy_test`
/// holds values produced by the Python and fails if these drift from them.
library;

import 'dart:math' as math;

/// Wilder's RSI over the whole of [closes], newest last: the first [n]
/// changes averaged, every later one smoothed in. Null with too few closes.
double? rsi(List<double> closes, int n) {
  if (closes.length < n + 1) return null;
  var gain = 0.0, loss = 0.0;
  for (var i = 1; i <= n; i++) {
    final d = closes[i] - closes[i - 1];
    gain += math.max(d, 0);
    loss += math.max(-d, 0);
  }
  var ag = gain / n, al = loss / n;
  for (var i = n + 1; i < closes.length; i++) {
    final d = closes[i] - closes[i - 1];
    ag = (ag * (n - 1) + math.max(d, 0)) / n;
    al = (al * (n - 1) + math.max(-d, 0)) / n;
  }
  return al == 0 ? 100.0 : 100 - 100 / (1 + ag / al);
}

/// Bollinger bands of the last [n] closes at [k] standard deviations (the
/// population figure, as the forward test computes it). Null with too few.
({double lower, double upper})? bands(List<double> closes, int n, double k) {
  if (closes.length < n) return null;
  final w = closes.sublist(closes.length - n);
  var sum = 0.0, squares = 0.0;
  for (final x in w) {
    sum += x;
    squares += x * x;
  }
  final mean = sum / n;
  final sd = math.sqrt(math.max(squares / n - mean * mean, 0));
  return (lower: mean - k * sd, upper: mean + k * sd);
}

/// +1 (Rise) below [lo], -1 (Fall) above [hi], 0 between or with no value.
int reversal(double? value, double lo, double hi) => value == null
    ? 0
    : value < lo
    ? 1
    : value > hi
    ? -1
    : 0;

/// +1 when the last close is under the lower band, -1 when over the upper.
int outsideBands(List<double> closes, int n, double k) {
  final b = bands(closes, n, k);
  if (b == null) return 0;
  final last = closes.last;
  return last < b.lower
      ? 1
      : last > b.upper
      ? -1
      : 0;
}

/// The hour on a New York clock at [instant].
///
/// The rollover strategies are defined by it: 17:00 in New York is the
/// daily rollover, which is 21:00 UTC in summer and 22:00 in winter. No
/// time-zone package is needed for one rule that has not changed since
/// 2007 -- daylight time from 02:00 on the second Sunday of March to 02:00
/// on the first Sunday of November -- and a test pins its edges.
int newYorkHour(DateTime instant) {
  final t = instant.toUtc();
  DateTime sunday(int month, int nth) {
    var d = DateTime.utc(t.year, month, 1);
    while (d.weekday != DateTime.sunday) {
      d = d.add(const Duration(days: 1));
    }
    return d.add(Duration(days: 7 * (nth - 1)));
  }

  final summerStarts = sunday(3, 2).add(const Duration(hours: 7));
  final summerEnds = sunday(11, 1).add(const Duration(hours: 6));
  final summer = !t.isBefore(summerStarts) && t.isBefore(summerEnds);
  return t.subtract(Duration(hours: summer ? 4 : 5)).hour;
}
