import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/glass_liquid_theme.dart';

/// The shared surface language lifted from car_sales_system: every panel is
/// white-at-8% over the themed gradient with a white-at-25% hairline border,
/// and every interactive card warms to cream on hover with its text flipping
/// to black. Keeping the values here means a screen never restates them.
const Color kGlassFill = Color(0x14FFFFFF); // white @ 8%
const Color kGlassHoverFill = Color(0xFFFFFAF0);
const Color kGlassHoverBorder = Color(0xFFFFF1E6);

BoxDecoration _glassBox({bool hovered = false, double radius = 16}) =>
    BoxDecoration(
      color: hovered ? kGlassHoverFill : Colors.white.withOpacity(0.08),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: hovered ? kGlassHoverBorder : Colors.white.withOpacity(0.25),
      ),
    );

/// Page body for a tab: 24 all round, header, optional search, then content.
/// No Scaffold — these render inside the home screen's, so the sidebar's
/// gradient shows straight through.
class GlassScreen extends StatelessWidget {
  final Widget header;
  final Widget? search;
  final Widget child;

  const GlassScreen({
    super.key,
    required this.header,
    this.search,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: 24),
          if (search != null) ...[search!, const SizedBox(height: 24)],
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Title bar: icon, title, then a count pill and any actions pushed right.
class GlassHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? pill;
  final List<Widget> actions;

  const GlassHeader({
    super.key,
    required this.icon,
    required this.title,
    this.pill,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: _glassBox(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 28, color: Colors.white),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                title,
                style: GoogleFonts.poppins(
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Spacer(),
            if (pill != null) GlassPill(text: pill!),
            for (final a in actions) ...[const SizedBox(width: 8), a],
          ],
        ),
      ),
    );
  }
}

/// The small rounded count badge that sits at the right of a header.
class GlassPill extends StatelessWidget {
  final String text;
  final Color? color;

  const GlassPill({super.key, required this.text, this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: (color ?? Colors.white).withOpacity(0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: (color ?? Colors.white).withOpacity(0.2)),
      ),
      child: Text(
        text,
        style: GoogleFonts.poppins(
          color: color ?? Colors.white,
          fontWeight: FontWeight.w500,
          fontSize: 12,
        ),
      ),
    );
  }
}

/// A glass button for header actions — the outlined/filled Material buttons
/// read as foreign against these panels.
class GlassActionButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  const GlassActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  @override
  State<GlassActionButton> createState() => _GlassActionButtonState();
}

class _GlassActionButtonState extends State<GlassActionButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final fg = _hover ? Colors.black : Colors.white;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: _glassBox(hovered: _hover, radius: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FaIcon(widget.icon, size: 13, color: fg),
              const SizedBox(width: 8),
              Text(
                widget.label,
                style: GoogleFonts.poppins(
                    color: fg, fontSize: 13, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The search field from the car sales customers screen, verbatim: glass
/// panel, borderless field, magnifying-glass prefix at white-60.
class GlassSearchBar extends StatelessWidget {
  final String hintText;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;
  final Widget? trailing;
  // A barcode scanner types into this field and presses Enter, so the POS
  // terminal needs to hold focus here and act on submit.
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  const GlassSearchBar({
    super.key,
    required this.hintText,
    required this.onChanged,
    this.controller,
    this.trailing,
    this.focusNode,
    this.autofocus = false,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: _glassBox(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                autofocus: autofocus,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                style: GoogleFonts.poppins(color: Colors.white),
                decoration: InputDecoration(
                  hintText: hintText,
                  hintStyle:
                      GoogleFonts.poppins(color: Colors.white.withOpacity(0.6)),
                  border: InputBorder.none,
                  prefixIcon: FaIcon(
                    FontAwesomeIcons.magnifyingGlass,
                    color: Colors.white.withOpacity(0.6),
                    size: 16,
                  ),
                ),
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ],
        ),
      ),
    );
  }
}

/// A row in a list: leading badge, title, subtitle, trailing actions. Warms
/// to cream on hover exactly like the car sales customer card.
class GlassListCard extends StatefulWidget {
  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final List<Widget> chips;
  final Widget? trailing;
  final VoidCallback? onTap;

  const GlassListCard({
    super.key,
    this.icon,
    this.iconColor,
    required this.title,
    this.subtitle,
    this.chips = const [],
    this.trailing,
    this.onTap,
  });

  @override
  State<GlassListCard> createState() => _GlassListCardState();
}

class _GlassListCardState extends State<GlassListCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final accent = widget.iconColor ?? GlassLiquidTheme.accentBlue;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        decoration: _glassBox(hovered: _hover),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                if (widget.icon != null) ...[
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: _hover
                          ? Colors.black.withOpacity(0.08)
                          : Colors.white.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(25),
                    ),
                    child: Center(
                      child: FaIcon(
                        widget.icon,
                        color: _hover ? Colors.black : accent,
                        size: 20,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.title,
                              style: GoogleFonts.poppins(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: _hover ? Colors.black : Colors.white,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          for (final c in widget.chips) ...[
                            const SizedBox(width: 8),
                            c,
                          ],
                        ],
                      ),
                      if (widget.subtitle != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          widget.subtitle!,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            color: _hover ? Colors.black87 : Colors.white70,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.trailing != null) ...[
                  const SizedBox(width: 12),
                  // Icons and any text in the trailing slot have to flip with
                  // the card, otherwise white-on-cream goes invisible on hover.
                  IconTheme(
                    data: IconThemeData(
                        color: _hover ? Colors.black87 : Colors.white70,
                        size: 20),
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                          color: _hover ? Colors.black : Colors.white),
                      child: widget.trailing!,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Small status chip for inside a card title (LOW, EXPIRED, tags).
class GlassChip extends StatelessWidget {
  final String label;
  final Color color;

  const GlassChip({super.key, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(
            fontSize: 10, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}

/// Headline figure card, as on the car sales dashboard.
class GlassStatCard extends StatefulWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String? badge;
  final VoidCallback? onTap;

  const GlassStatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.badge,
    this.onTap,
  });

  @override
  State<GlassStatCard> createState() => _GlassStatCardState();
}

class _GlassStatCardState extends State<GlassStatCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        decoration: _glassBox(hovered: _hover, radius: 20),
        padding: const EdgeInsets.all(GlassLiquidTheme.spacingLarge),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(GlassLiquidTheme.spacingSmall),
                    decoration: BoxDecoration(
                      color: widget.color.withOpacity(_hover ? 0.15 : 0.2),
                      borderRadius:
                          BorderRadius.circular(GlassLiquidTheme.radiusSmall),
                      border: Border.all(
                        color: widget.color.withOpacity(_hover ? 0.4 : 0.3),
                        width: 1,
                      ),
                    ),
                    child: FaIcon(
                      widget.icon,
                      color: _hover ? Colors.black : widget.color,
                      size: 20,
                    ),
                  ),
                  const Spacer(),
                  if (widget.badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: GlassLiquidTheme.spacingSmall,
                          vertical: 4),
                      decoration: BoxDecoration(
                        color: widget.color.withOpacity(_hover ? 0.14 : 0.1),
                        borderRadius:
                            BorderRadius.circular(GlassLiquidTheme.radiusSmall),
                      ),
                      child: Text(
                        widget.badge!,
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          color: _hover ? Colors.black : widget.color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.value,
                  style: GoogleFonts.poppins(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: _hover ? Colors.black : Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Text(
                widget.title,
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  color: _hover
                      ? Colors.black.withOpacity(0.7)
                      : GlassLiquidTheme.textSecondary,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Plain glass panel for anything that isn't a row card — tables, forms,
/// empty states.
class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: _glassBox(),
      padding: padding,
      child: child,
    );
  }
}

/// Ledger table on a glass panel, scrolling horizontally so a wide table
/// never forces the page sideways.
class GlassDataTable extends StatelessWidget {
  final List<String> columns;
  final List<List<Widget>> rows;

  const GlassDataTable({super.key, required this.columns, required this.rows});

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: EdgeInsets.zero,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingTextStyle: GoogleFonts.poppins(
            color: Colors.white,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
          dataTextStyle:
              GoogleFonts.poppins(color: Colors.white70, fontSize: 13),
          dividerThickness: 0.5,
          columns: [for (final c in columns) DataColumn(label: Text(c))],
          rows: [
            for (final r in rows)
              DataRow(cells: [for (final c in r) DataCell(c)]),
          ],
        ),
      ),
    );
  }
}

/// Centred icon + message for an empty list, matching the car sales layout.
class GlassEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;

  const GlassEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FaIcon(icon, size: 64, color: Colors.white.withOpacity(0.5)),
          const SizedBox(height: 16),
          Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w500,
              color: Colors.white.withOpacity(0.8),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 8),
            Text(
              subtitle!,
              style: GoogleFonts.poppins(
                fontSize: 14,
                color: Colors.white.withOpacity(0.6),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
