import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/trading/scalping.dart';

void main() {
  test('Wilder RSI handles flat, gains, losses, and smoothing', () {
    expect(rsi(List.filled(30, 1)), 50);
    expect(rsi(List.generate(30, (i) => i + 1.0)), 100);
    expect(rsi(List.generate(30, (i) => 30.0 - i)), 0);
    expect(rsi([1, 2, 1, 2], 2), 75);
  });
  test('warmup, invalid prices, and flat history never signal', () {
    for (final strategy in ScalpStrategy.values) {
      for (final prices in [
        List.filled(203, 1.0),
        List.filled(204, 1.0),
        [...List.filled(203, 1.0), double.nan],
        [...List.filled(203, 1.0), double.infinity],
      ]) {
        expect(scalpSignal(prices, strategy), 0);
      }
    }
  });
  test('EMA cross fires once and mirrors for a downtrend', () {
    final prices = [
      for (var i = 0; i < 230; i++) 1 + i * .001,
      for (var i = 0; i < 16; i++) 1.23 - i * .0015,
      for (var i = 0; i < 12; i++) 1.21 + i * .003,
    ];
    final buys = [
      for (var i = 204; i <= prices.length; i++)
        if (scalpSignal(prices.sublist(0, i), ScalpStrategy.trendCross) == 1) i,
    ];
    expect(buys, hasLength(1));
    expect(
      scalpSignal(
        prices.map((x) => 3 - x).take(buys.single).toList(),
        ScalpStrategy.trendCross,
      ),
      -1,
    );
    expect(
      scalpSignal(
        prices.take(buys.single + 1).toList(),
        ScalpStrategy.trendCross,
      ),
      0,
    );
  });
  test('RSI must recover through threshold, not merely become oversold', () {
    final prices = [
      for (var i = 0; i < 240; i++) 1 + i * .001,
      for (var i = 0; i < 15; i++) 1.239 - i * .002,
    ];
    expect(rsi(prices), lessThan(30));
    expect(scalpSignal(prices, ScalpStrategy.rsiRecovery), 0);
    prices.add(prices.last + .006);
    expect(scalpSignal(prices, ScalpStrategy.rsiRecovery), 1);
    expect(
      scalpSignal(prices.map((x) => 3 - x).toList(), ScalpStrategy.rsiRecovery),
      -1,
    );
  });
}
