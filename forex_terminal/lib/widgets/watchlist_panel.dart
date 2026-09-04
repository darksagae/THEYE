import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../brokers/broker.dart';
import '../instruments.dart';

/// What the desk is watching, and everything else it could watch.
///
/// **Why this is its own widget.** The terminal used to render a hardcoded map
/// of five pairs, so an account offering eighty symbols still showed five, and
/// nothing could catch it because there was nothing to mount but the whole
/// screen. This takes a list and draws it, which means a test can hand it
/// twelve instruments and count twelve rows.
class WatchlistPanel extends StatefulWidget {
  const WatchlistPanel({
    super.key,
    required this.instruments,
    required this.watched,
    required this.selected,
    required this.onPick,
    required this.onStar,
    this.priceFor,
  });

  /// Everything the broker offers. Empty before an account is attached.
  final List<InstrumentInfo> instruments;

  /// The symbols marked as watched.
  final Set<String> watched;

  final String? selected;
  final ValueChanged<String> onPick;
  final void Function(String symbol, bool watch) onStar;

  /// The live quote for a symbol, where the screen has one.
  final String? Function(String symbol)? priceFor;

  @override
  State<WatchlistPanel> createState() => _WatchlistPanelState();
}

class _WatchlistPanelState extends State<WatchlistPanel> {
  final _search = TextEditingController();

  /// Searching shows the whole offering, because the only reason to search is
  /// to find something not on the list yet. Clearing the box goes back to what
  /// is being watched.
  bool _showAll = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<InstrumentInfo> get _visible {
    final q = _search.text.trim().toUpperCase();
    final searching = q.isNotEmpty;
    return [
      for (final i in widget.instruments)
        if (searching || _showAll || widget.watched.contains(i.symbol))
          if (!searching ||
              i.symbol.toUpperCase().contains(q) ||
              symbolLabel(
                i.symbol,
                brokerName: i.displayName,
              ).toUpperCase().contains(q))
            i,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final grouped = <InstrumentGroup, List<InstrumentInfo>>{};
    for (final i in visible) {
      grouped.putIfAbsent(groupOf(i.symbol, market: i.market), () => []).add(i);
    }

    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Watchlist',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
              ),
              if (widget.instruments.isNotEmpty)
                _Toggle(
                  showAll: _showAll,
                  count: widget.instruments.length,
                  onTap: () => setState(() => _showAll = !_showAll),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              style: TextStyle(
                fontSize: 12,
                color: GlassLiquidTheme.textPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search',
                hintStyle: TextStyle(
                  fontSize: 12,
                  color: GlassLiquidTheme.textTertiary,
                ),
                prefixIcon: Icon(
                  Icons.search,
                  size: 15,
                  color: GlassLiquidTheme.textTertiary,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 30,
                  minHeight: 30,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: visible.isEmpty
                ? GlassEmptyState(
                    icon: Icons.query_stats_outlined,
                    title: widget.instruments.isEmpty
                        ? 'No instruments'
                        : 'Nothing matches',
                    // The old screen simply showed five pairs whatever the
                    // account offered. Saying where the list comes from is how
                    // somebody knows what to do about a short one.
                    subtitle: widget.instruments.isEmpty
                        ? 'Attach a broker account under Account and its '
                              'offering appears here.'
                        : 'Star an instrument to keep it on the list.',
                  )
                : ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      for (final group in InstrumentGroup.values)
                        if (grouped[group] != null) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                            child: Text(
                              group.label.toUpperCase(),
                              style: TextStyle(
                                fontSize: 9.5,
                                letterSpacing: 1.2,
                                fontWeight: FontWeight.bold,
                                color: GlassLiquidTheme.textTertiary,
                              ),
                            ),
                          ),
                          for (final i in grouped[group]!)
                            _WatchRow(
                              key: ValueKey(i.symbol),
                              label: symbolLabel(
                                i.symbol,
                                brokerName: i.displayName,
                              ),
                              price: widget.priceFor?.call(i.symbol),
                              selected: i.symbol == widget.selected,
                              watched: widget.watched.contains(i.symbol),
                              onTap: () => widget.onPick(i.symbol),
                              onStar: () => widget.onStar(
                                i.symbol,
                                !widget.watched.contains(i.symbol),
                              ),
                            ),
                        ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.showAll,
    required this.count,
    required this.onTap,
  });

  final bool showAll;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(5),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Text(
        showAll ? 'Watched' : 'All $count',
        style: TextStyle(fontSize: 11, color: GlassLiquidTheme.accentBlue),
      ),
    ),
  );
}

class _WatchRow extends StatelessWidget {
  const _WatchRow({
    super.key,
    required this.label,
    required this.selected,
    required this.watched,
    required this.onTap,
    required this.onStar,
    this.price,
  });

  final String label;
  final String? price;
  final bool selected;
  final bool watched;
  final VoidCallback onTap;
  final VoidCallback onStar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
        decoration: BoxDecoration(
          color: selected
              ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.14)
              : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  color: GlassLiquidTheme.textPrimary,
                ),
              ),
            ),
            Text(
              price ?? '·',
              style: TextStyle(
                fontSize: 12,
                color: GlassLiquidTheme.textTertiary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            IconButton(
              onPressed: onStar,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              tooltip: watched ? 'Stop watching' : 'Watch',
              icon: Icon(
                watched ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 15,
                color: watched
                    ? GlassLiquidTheme.accentOrange
                    : GlassLiquidTheme.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
