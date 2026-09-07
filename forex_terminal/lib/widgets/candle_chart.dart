import 'dart:math';

import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../brokers/broker.dart';

/// A candlestick chart, painted rather than pulled in.
///
/// The repo carries no charting package and this does not add one. A painter
/// is a hundred lines, matches the glass the rest of the estate is drawn in,
/// takes the theme's own colours in both brightnesses, and can be tested by
/// asking it what it computed rather than by photographing it.
class CandleChart extends StatelessWidget {
  const CandleChart({
    super.key,
    required this.candles,
    this.live,
    this.digits = 5,
  });

  final List<Candle> candles;

  /// The latest price, drawn as a line across the whole chart. Null before
  /// the first tick arrives.
  final double? live;

  /// How many decimals the instrument quotes to. Yen pairs are 3, most others
  /// 5, and getting it wrong is the difference between a price and a smear.
  final int digits;

  @override
  Widget build(BuildContext context) {
    if (candles.isEmpty) {
      return Center(
        child: Text(
          'No prices yet',
          style: TextStyle(color: GlassLiquidTheme.textTertiary),
        ),
      );
    }
    return CustomPaint(
      painter: _CandlePainter(
        candles: candles,
        live: live,
        digits: digits,
        up: GlassLiquidTheme.accentGreen,
        down: GlassLiquidTheme.accentRed,
        grid: GlassLiquidTheme.textTertiary.withValues(alpha: 0.18),
        text: GlassLiquidTheme.textTertiary,
      ),
      child: const SizedBox.expand(),
    );
  }
}

/// The arithmetic, separated from the painting so a test can check it without
/// a canvas: given these candles and this height, where does a price sit?
class ChartScale {
  ChartScale(List<Candle> candles, {this.padding = 0.08})
    : low = candles.map((c) => c.low).reduce(min),
      high = candles.map((c) => c.high).reduce(max);

  final double low;
  final double high;

  /// Head and foot room, as a fraction of the range, so the extremes are not
  /// drawn flush against the edges.
  final double padding;

  double get _pad => (high - low) * padding;
  double get top => high + _pad;
  double get bottom => low - _pad;

  /// Where [price] falls in a box [height] tall, measured from the top.
  ///
  /// A flat series -- every candle identical, which a quiet market really
  /// does produce -- would divide by zero, so it is drawn down the middle
  /// rather than at infinity.
  double y(double price, double height) {
    final span = top - bottom;
    if (span <= 0) return height / 2;
    return height * (top - price) / span;
  }
}

class _CandlePainter extends CustomPainter {
  _CandlePainter({
    required this.candles,
    required this.live,
    required this.digits,
    required this.up,
    required this.down,
    required this.grid,
    required this.text,
  });

  final List<Candle> candles;
  final double? live;
  final int digits;
  final Color up;
  final Color down;
  final Color grid;
  final Color text;

  /// Room down the right for the price axis.
  static const _axis = 62.0;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Size(size.width - _axis, size.height);
    if (plot.width <= 0 || candles.isEmpty) return;

    final scale = ChartScale(candles);
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;

    // Four gridlines and their prices. Enough to read a level off, few
    // enough not to become the thing you look at.
    for (var i = 0; i <= 4; i++) {
      final price = scale.bottom + (scale.top - scale.bottom) * i / 4;
      final y = scale.y(price, plot.height);
      canvas.drawLine(Offset(0, y), Offset(plot.width, y), line);
      _label(canvas, price.toStringAsFixed(digits), plot.width + 6, y, text);
    }

    final slot = plot.width / candles.length;
    // Never thinner than a hairline: 400 candles in a narrow pane would
    // otherwise compute a zero-width body and draw nothing at all.
    final body = max(1.0, min(slot * 0.62, 14.0));

    for (var i = 0; i < candles.length; i++) {
      final c = candles[i];
      final cx = slot * (i + 0.5);
      final paint = Paint()
        ..color = c.isUp ? up : down
        ..strokeWidth = max(1.0, body * 0.16);

      canvas.drawLine(
        Offset(cx, scale.y(c.high, plot.height)),
        Offset(cx, scale.y(c.low, plot.height)),
        paint,
      );

      final openY = scale.y(c.open, plot.height);
      final closeY = scale.y(c.close, plot.height);
      final top = min(openY, closeY);
      // A doji closes where it opened. Without a floor its body is zero tall
      // and the candle vanishes, which reads as missing data rather than as
      // a market that did not move.
      final height = max(1.0, (closeY - openY).abs());
      canvas.drawRect(
        Rect.fromLTWH(cx - body / 2, top, body, height),
        paint..style = PaintingStyle.fill,
      );
    }

    final now = live;
    if (now != null && now >= scale.bottom && now <= scale.top) {
      final y = scale.y(now, plot.height);
      final marker = Paint()
        ..color = GlassLiquidTheme.accentBlue
        ..strokeWidth = 1;
      // Dashed, so it reads as "where we are" rather than as another
      // gridline somebody drew.
      for (var x = 0.0; x < plot.width; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(x + 4, y), marker);
      }
      _label(
        canvas,
        now.toStringAsFixed(digits),
        plot.width + 6,
        y,
        GlassLiquidTheme.accentBlue,
        bold: true,
      );
    }
  }

  void _label(
    Canvas canvas,
    String s,
    double x,
    double y,
    Color colour, {
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontSize: 10,
          color: colour,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(x, y - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _CandlePainter old) =>
      old.candles != candles || old.live != live || old.digits != digits;
}
