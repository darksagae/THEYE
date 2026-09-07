import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forex_terminal/brokers/broker.dart';
import 'package:forex_terminal/widgets/candle_chart.dart';

void main() {
  group('ChartScale', () {
    List<Candle> bars(List<double> closes) => [
      for (final c in closes)
        Candle(
          at: DateTime(2026, 9, 4),
          open: c,
          high: c + 0.5,
          low: c - 0.5,
          close: c,
        ),
    ];

    test(
      'puts the highest price near the top and the lowest near the bottom',
      () {
        final s = ChartScale(bars([10, 20, 30]));
        final top = s.y(30.5, 100);
        final bottom = s.y(9.5, 100);
        expect(top, lessThan(bottom));
        expect(top, greaterThan(0));
        expect(bottom, lessThan(100));
      },
    );

    test(
      'a flat series draws down the middle rather than dividing by zero',
      () {
        // A quiet market really does produce this, and the naive scale divides
        // by a zero range.
        final s = ChartScale(bars([1.16, 1.16, 1.16]));
        final y = s.y(1.16, 200);
        expect(y.isFinite, isTrue);
        expect(y, 100);
      },
    );

    test('leaves headroom so the extremes are not flush against the edge', () {
      final s = ChartScale(bars([100, 200]));
      expect(s.top, greaterThan(200.5));
      expect(s.bottom, lessThan(99.5));
    });
  });

  testWidgets('the chart says so rather than drawing nothing when empty', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: CandleChart(candles: [])),
      ),
    );
    expect(find.text('No prices yet'), findsOneWidget);
  });

  testWidgets('the chart paints when it has bars', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CandleChart(
            candles: [
              for (var i = 0; i < 20; i++)
                Candle(
                  at: DateTime(2026, 9, 4).add(Duration(minutes: i)),
                  open: 1.16 + i * 0.001,
                  high: 1.163 + i * 0.001,
                  low: 1.158 + i * 0.001,
                  close: 1.161 + i * 0.001,
                ),
            ],
            live: 1.17,
          ),
        ),
      ),
    );
    expect(find.byType(CustomPaint), findsWidgets);
  });
}
