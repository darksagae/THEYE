import 'package:flutter/material.dart';

import 'picture_tile.dart';

/// One thing for sale, as the person selling it sees it.
///
/// The picture leads, because that is the entire point: a waiter taking an
/// order, a shop assistant reaching for a shelf and a dispenser picking a box
/// all recognise the thing by sight faster than they read its name, and most
/// of them are working at speed with somebody waiting.
///
/// **Shared rather than copied.** The three tills' product tiles were
/// byte-identical before this -- `agri_pos` and `supermarket_pos` matched to
/// the character, `pharma_pos` to the whitespace -- so changing the picker
/// meant changing the same widget three times and letting it drift a fourth.
///
/// It takes strings, not a product. Each of the older tills has its own
/// `Product`, its own `PosConfig` and its own money formatting; a shared
/// widget that knew about any of them could not be used by the others. So the
/// caller formats the price and decides what the footnote says, and this is
/// only responsible for how it looks.
class SaleTile extends StatefulWidget {
  const SaleTile({
    super.key,
    required this.name,
    required this.price,
    required this.onTap,
    this.imagePath,
    this.footnote,
    this.footnoteColor,
    this.enabled = true,
    this.tooltip,
  });

  /// What it is called. Also the source of the initials when there is no
  /// picture, which is the normal case rather than the exception.
  final String name;

  /// Already formatted, currency and all. See the class note.
  final String price;

  /// Where the picture was copied to, or null.
  final String? imagePath;

  /// The line under the price: stock remaining, or why it cannot be sold.
  final String? footnote;
  final Color? footnoteColor;

  /// False for a thing that is drawn but may not be sold -- out of stock, or
  /// expired. It still appears, because a seller looking for it needs to see
  /// that it is there and unavailable rather than wonder whether they typed
  /// the name wrong.
  final bool enabled;

  /// The full record, shown on hover. The tills put the whole imported row
  /// here so the counter can check a detail without leaving the sale.
  final String? tooltip;

  final VoidCallback onTap;

  @override
  State<SaleTile> createState() => _SaleTileState();
}

class _SaleTileState extends State<SaleTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final card = MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _hover && widget.enabled
                ? scheme.surfaceContainerHighest
                : scheme.surface.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _hover && widget.enabled
                  ? scheme.primary.withValues(alpha: 0.7)
                  : scheme.outline.withValues(alpha: 0.25),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The picture takes whatever height is left after the three
              // lines of text, so the caller sets the card's size and this
              // fills it. LayoutBuilder rather than a fixed square: the grid
              // is sized in the terminal, and a square hard-coded here would
              // overflow the moment somebody changed it.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => Opacity(
                    // Greyed rather than hidden. A seller must still be able
                    // to see which thing it is they cannot sell.
                    opacity: widget.enabled ? 1 : 0.45,
                    // Centred, and square on the shorter side: the card is
                    // taller than it is wide on a narrow grid and wider than
                    // it is tall on a broad one, and a picture that is not
                    // square in a stretched column overflows one of them.
                    child: Center(
                      child: PictureTile(
                        name: widget.name,
                        path: widget.imagePath,
                        size: box.biggest.shortestSide,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                widget.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: scheme.onSurface,
                ),
              ),
              Text(
                widget.price,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              if (widget.footnote != null)
                Text(
                  widget.footnote!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: widget.footnoteColor ?? scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    final tip = widget.tooltip;
    if (tip == null || tip.isEmpty) return card;
    return Tooltip(
      message: tip,
      excludeFromSemantics: true,
      waitDuration: const Duration(milliseconds: 250),
      preferBelow: false,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.symmetric(horizontal: 8),
      child: card,
    );
  }
}
