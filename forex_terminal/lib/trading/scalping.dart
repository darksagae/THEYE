/// Frozen research entry hypotheses. No promise of profitability.
enum ScalpStrategy { trendCross, rsiRecovery }

List<double> ema(List<double> values, int n) {
  final out = <double>[values.first];
  final alpha = 2 / (n + 1);
  for (final v in values.skip(1)) {
    out.add(out.last + alpha * (v - out.last));
  }
  return out;
}

double rsi(List<double> values, [int n = 14]) {
  var gain = 0.0, loss = 0.0;
  for (var i = 1; i <= n; i++) {
    final d = values[i] - values[i - 1];
    gain += d > 0 ? d : 0;
    loss += d < 0 ? -d : 0;
  }
  gain /= n;
  loss /= n;
  for (var i = n + 1; i < values.length; i++) {
    final d = values[i] - values[i - 1];
    gain = (gain * (n - 1) + (d > 0 ? d : 0)) / n;
    loss = (loss * (n - 1) + (d < 0 ? -d : 0)) / n;
  }
  if (gain == 0 && loss == 0) return 50;
  return loss == 0 ? 100 : 100 - 100 / (1 + gain / loss);
}

int scalpSignal(List<double> closes, ScalpStrategy strategy) {
  if (closes.length < 204 || closes.any((x) => !x.isFinite || x <= 0)) return 0;
  final trend = ema(closes, 200);
  final up = closes.last > trend.last && trend.last > trend[trend.length - 4];
  final down = closes.last < trend.last && trend.last < trend[trend.length - 4];
  if (strategy == ScalpStrategy.trendCross) {
    final f = ema(closes, 5), s = ema(closes, 20);
    final i = f.length - 1;
    if (up && f[i] > s[i] && f[i - 1] <= s[i - 1]) return 1;
    if (down && f[i] < s[i] && f[i - 1] >= s[i - 1]) return -1;
  } else {
    final previous = rsi(closes.sublist(0, closes.length - 1)),
        now = rsi(closes);
    if (up && previous <= 30 && now > 30) return 1;
    if (down && previous >= 70 && now < 70) return -1;
  }
  return 0;
}
