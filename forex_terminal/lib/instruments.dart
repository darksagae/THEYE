/// How an instrument is named, grouped and quoted.
///
/// **Why this file exists.** The watchlist said `EUR/USD` while Positions,
/// Orders and the Journal said `frxEURUSD`, because each screen made its own
/// arrangement with the broker's spelling. One instrument with two names in
/// one window is a support call, so the derivation lives here and every screen
/// calls it.
///
/// Nothing here reaches the database or a broker. It is a pure reading of a
/// symbol string, which is what makes it usable from a journal row that has
/// only the symbol and no instrument record to look up.
library;

import 'brokers/broker.dart';

/// A human name for a broker symbol.
///
/// Deriv prefixes spot FX with `frx`; cTrader does not prefix at all. Both end
/// up as six letters, so both end up as `EUR/USD`. Anything that is not six
/// letters — a synthetic index, a share, whatever a future broker invents —
/// keeps the broker's own [brokerName] if there is one, because the broker is
/// a better authority on its own products than a rule here would be.
String symbolLabel(String symbol, {String? brokerName}) {
  final bare = _bare(symbol);
  if (_sixLetters.hasMatch(bare)) {
    return '${bare.substring(0, 3)}/${bare.substring(3)}';
  }
  return (brokerName != null && brokerName.isNotEmpty) ? brokerName : symbol;
}

/// How the watchlist is divided.
///
/// Derived from the symbol rather than taken from the broker's own taxonomy.
/// Deriv says `forex`/`commodities`, cTrader says something else, and a
/// watchlist that regrouped itself when the account changed would be a
/// watchlist nobody could learn.
enum InstrumentGroup {
  majors('Majors'),
  crosses('Crosses'),
  metals('Metals'),
  indices('Indices'),
  synthetics('Synthetics'),
  crypto('Crypto'),
  other('Other');

  const InstrumentGroup(this.label);
  final String label;
}

/// The eight currencies that make a pair a major when quoted against the
/// dollar, and a cross when quoted against each other.
const _reserve = {'EUR', 'GBP', 'JPY', 'CHF', 'CAD', 'AUD', 'NZD'};
const _metals = {'XAU', 'XAG', 'XPT', 'XPD'};
final _sixLetters = RegExp(r'^[A-Z]{6}$');

InstrumentGroup groupOf(String symbol, {String? market}) {
  final bare = _bare(symbol);
  if (_sixLetters.hasMatch(bare)) {
    final base = bare.substring(0, 3), quote = bare.substring(3);
    if (_metals.contains(base)) return InstrumentGroup.metals;
    final major =
        (base == 'USD' && _reserve.contains(quote)) ||
        (quote == 'USD' && _reserve.contains(base));
    if (major) return InstrumentGroup.majors;
    if (_reserve.contains(base) && _reserve.contains(quote)) {
      return InstrumentGroup.crosses;
    }
  }
  // Fall back to whatever the broker called the market. This is where
  // synthetic indices and crypto land, and neither has a symbol shape worth
  // parsing.
  final m = (market ?? '').toLowerCase();
  if (m.contains('crypto')) return InstrumentGroup.crypto;
  // Checked before `ind`, because Deriv spells these "synthetic_index" and a
  // substring match would file a simulated instrument next to a real one.
  if (m.contains('synthetic')) return InstrumentGroup.synthetics;
  if (m.contains('ind')) return InstrumentGroup.indices;
  if (m.contains('metal') || m.contains('commodit')) {
    return InstrumentGroup.metals;
  }
  return InstrumentGroup.other;
}

/// How many decimal places this instrument quotes to.
///
/// The old rule was `JPY ? 3 : 5`, which is right for spot FX and wrong for
/// gold — it drew XAU/USD as 3184.50000 and made a two-cent move look like a
/// rounding error. The broker's own figure wins wherever we have it.
int digitsFor(String symbol, {InstrumentInfo? info}) {
  if (info?.digits != null) return info!.digits!;
  final pip = info?.pipSize;
  if (pip != null && pip > 0) {
    // A pip is one unit of the last-but-one place, so 0.0001 -> 5 digits.
    var d = 0;
    var p = pip;
    while (p < 1 && d < 8) {
      p *= 10;
      d++;
    }
    return d + 1;
  }
  final bare = _bare(symbol);
  if (_sixLetters.hasMatch(bare)) {
    if (_metals.contains(bare.substring(0, 3))) return 2;
    if (bare.contains('JPY')) return 3;
    return 5;
  }
  return 2;
}

String _bare(String symbol) {
  final s = symbol.toUpperCase();
  return s.startsWith('FRX') ? s.substring(3) : s;
}

/// Which instrument a desk opens on.
///
/// A list read from the database arrives ordered by symbol, so taking the
/// first watched entry opened the terminal on AUD/JPY -- alphabetically
/// first, and nobody's benchmark. This is a preference about where to
/// *start*: everything the account offers is still in the watchlist beside it.
InstrumentInfo pickOpening(List<InstrumentInfo> all, Set<String> watched) {
  final watching = all.where((i) => watched.contains(i.symbol)).toList();
  final from = watching.isEmpty ? all : watching;

  // The three pairs carrying most of the world's spot volume, in order.
  for (final want in ['EURUSD', 'GBPUSD', 'USDJPY']) {
    for (final i in from) {
      if (i.symbol.toUpperCase().endsWith(want)) return i;
    }
  }
  for (final i in from) {
    if (groupOf(i.symbol, market: i.market) == InstrumentGroup.majors) {
      return i;
    }
  }
  return from.first;
}
