import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';

import 'glass_liquid_theme.dart';

/// The shared surface language lifted from car_sales_system: every panel is
/// white-at-8% over the themed gradient with a white-at-25% hairline border,
/// and every interactive card warms to cream on hover with its text flipping
/// to black. Keeping the values here means a screen never restates them.
/// The glass surface, the hover fill, and the hover border.
///
/// Kept as names because they are exported and other code reads them, but they
/// are no longer constants: a colour that cannot change cannot have a light
/// mode. Each forwards to the palette now. Prefer
/// `GlassLiquidTheme.surfacePanel` / `.hoverFill` / `.hoverBorder` directly in
/// new code.
Color get kGlassFill => GlassLiquidTheme.surfacePanel;
Color get kGlassHoverFill => GlassLiquidTheme.hoverFill;
Color get kGlassHoverBorder => GlassLiquidTheme.hoverBorder;

BoxDecoration _glassBox({bool hovered = false, double radius = 16}) =>
    BoxDecoration(
      color: hovered ? kGlassHoverFill : GlassLiquidTheme.surfacePanel,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: hovered ? kGlassHoverBorder : GlassLiquidTheme.borderStandard,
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
/// Section title bar for a [GlassScreen].
///
/// Taken from agri_pos rather than the other products' copies: below 1100px it
/// drops the action buttons onto their own row instead of letting them squeeze
/// or overflow the title. Same public API as every other copy, so it is a
/// drop-in for them too.
class GlassHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? pill;
  final List<Widget> actions;

  /// Drawn before the icon. Null on a screen reached from a sidebar tab, which
  /// is every POS screen — there is nothing to go back to. Set it on a screen
  /// that was pushed, so a mouse user has a way out that is not the keyboard.
  final Widget? leading;

  const GlassHeader({
    super.key,
    required this.icon,
    required this.title,
    this.pill,
    this.actions = const [],
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: _glassBox(),
      child: LayoutBuilder(
        builder: (context, box) {
          final titleRow = Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 4)],
              Icon(icon, size: 28, color: GlassLiquidTheme.textPrimary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (pill != null) ...[
                const SizedBox(width: 8),
                Flexible(child: GlassPill(text: pill!)),
              ],
            ],
          );
          final actionWrap = Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: actions,
          );
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: box.maxWidth < 1100 && actions.isNotEmpty
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      titleRow,
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: actionWrap,
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: titleRow),
                      if (actions.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        Flexible(child: actionWrap),
                      ],
                    ],
                  ),
          );
        },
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
        color: (color ?? GlassLiquidTheme.textPrimary).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (color ?? GlassLiquidTheme.textPrimary).withValues(alpha: 0.2),
        ),
      ),
      child: Text(
        text,
        style: GoogleFonts.poppins(
          color: color ?? GlassLiquidTheme.textPrimary,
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
    final fg = _hover
        ? GlassLiquidTheme.hoverForeground
        : GlassLiquidTheme.textPrimary;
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
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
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
                style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                decoration: InputDecoration(
                  hintText: hintText,
                  hintStyle: GoogleFonts.poppins(
                    color: GlassLiquidTheme.textTertiary,
                  ),
                  border: InputBorder.none,
                  prefixIcon: FaIcon(
                    FontAwesomeIcons.magnifyingGlass,
                    color: GlassLiquidTheme.textTertiary,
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

  /// Shown in place of the icon circle. A person's photograph goes here — any
  /// product listing people rather than things wants a face where the generic
  /// icon would be. Takes precedence over [icon] when both are given.
  final Widget? leading;

  const GlassListCard({
    super.key,
    this.icon,
    this.iconColor,
    required this.title,
    this.subtitle,
    this.chips = const [],
    this.trailing,
    this.leading,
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
                if (widget.leading != null) ...[
                  widget.leading!,
                  const SizedBox(width: 16),
                ] else if (widget.icon != null) ...[
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: _hover
                          ? GlassLiquidTheme.hoverSurfaceTint
                          : GlassLiquidTheme.surfaceChip,
                      borderRadius: BorderRadius.circular(25),
                    ),
                    child: Center(
                      child: FaIcon(
                        widget.icon,
                        color: _hover
                            ? GlassLiquidTheme.hoverForeground
                            : accent,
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
                                color: _hover
                                    ? GlassLiquidTheme.hoverForeground
                                    : GlassLiquidTheme.textPrimary,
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
                            color: _hover
                                ? GlassLiquidTheme.hoverForegroundMuted
                                : GlassLiquidTheme.textSecondary,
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
                      color: _hover
                          ? GlassLiquidTheme.hoverForegroundMuted
                          : GlassLiquidTheme.textSecondary,
                      size: 20,
                    ),
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                        color: _hover
                            ? GlassLiquidTheme.hoverForeground
                            : GlassLiquidTheme.textPrimary,
                      ),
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
        color: color.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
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
                    padding: const EdgeInsets.all(
                      GlassLiquidTheme.spacingSmall,
                    ),
                    decoration: BoxDecoration(
                      color: widget.color.withValues(
                        alpha: _hover ? 0.15 : 0.2,
                      ),
                      borderRadius: BorderRadius.circular(
                        GlassLiquidTheme.radiusSmall,
                      ),
                      border: Border.all(
                        color: widget.color.withValues(
                          alpha: _hover ? 0.4 : 0.3,
                        ),
                        width: 1,
                      ),
                    ),
                    child: FaIcon(
                      widget.icon,
                      color: _hover
                          ? GlassLiquidTheme.hoverForeground
                          : widget.color,
                      size: 20,
                    ),
                  ),
                  const Spacer(),
                  if (widget.badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: GlassLiquidTheme.spacingSmall,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: widget.color.withValues(
                          alpha: _hover ? 0.14 : 0.1,
                        ),
                        borderRadius: BorderRadius.circular(
                          GlassLiquidTheme.radiusSmall,
                        ),
                      ),
                      child: Text(
                        widget.badge!,
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          color: _hover
                              ? GlassLiquidTheme.hoverForeground
                              : widget.color,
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
                    color: _hover
                        ? GlassLiquidTheme.hoverForeground
                        : GlassLiquidTheme.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Text(
                widget.title,
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  color: _hover
                      ? GlassLiquidTheme.hoverForegroundMuted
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

  /// Gap between columns. Material's 56 is generous and right for a three- or
  /// four-column table; a table with six narrow columns needs less, or its
  /// last column — often the one the table exists to show — lands off the
  /// right edge and has to be scrolled to.
  final double columnSpacing;

  const GlassDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.columnSpacing = 56,
  });

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: EdgeInsets.zero,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingTextStyle: GoogleFonts.poppins(
            color: GlassLiquidTheme.textPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
          dataTextStyle: GoogleFonts.poppins(
            color: GlassLiquidTheme.textSecondary,
            fontSize: 13,
          ),
          dividerThickness: 0.5,
          columnSpacing: columnSpacing,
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

/// Field decoration for inputs sitting on a glass surface. Material's default
/// underline renders as a grey smear over the blur.
InputDecoration glassInputDecoration(
  String label, {
  String? hint,
  String? helper,
  String? errorText,
  String? counterText,
  Widget? suffix,
}) => InputDecoration(
  labelText: label,
  labelStyle: GoogleFonts.poppins(
    color: GlassLiquidTheme.textSecondary,
    fontSize: 13,
  ),
  floatingLabelStyle: GoogleFonts.poppins(
    color: GlassLiquidTheme.focusAccent,
    fontSize: 13,
  ),
  hintText: hint,
  hintStyle: GoogleFonts.poppins(
    color: GlassLiquidTheme.textDisabled,
    fontSize: 13,
  ),
  helperText: helper,
  helperStyle: GoogleFonts.poppins(
    color: GlassLiquidTheme.textDisabled,
    fontSize: 11,
  ),
  errorText: errorText,
  errorStyle: GoogleFonts.poppins(
    color: GlassLiquidTheme.accentRed,
    fontSize: 11,
  ),
  counterText: counterText,
  suffixIcon: suffix,
  filled: true,
  fillColor: GlassLiquidTheme.surfaceSunken,
  enabledBorder: OutlineInputBorder(
    borderSide: BorderSide(color: GlassLiquidTheme.borderStandard),
    borderRadius: BorderRadius.circular(12),
  ),
  focusedBorder: OutlineInputBorder(
    borderSide: BorderSide(color: GlassLiquidTheme.focusAccent),
    borderRadius: BorderRadius.circular(12),
  ),
  errorBorder: OutlineInputBorder(
    borderSide: BorderSide(color: GlassLiquidTheme.accentRed),
    borderRadius: BorderRadius.circular(12),
  ),
  focusedErrorBorder: OutlineInputBorder(
    borderSide: BorderSide(color: GlassLiquidTheme.accentRed),
    borderRadius: BorderRadius.circular(12),
  ),
  disabledBorder: OutlineInputBorder(
    borderSide: BorderSide(color: GlassLiquidTheme.borderSubtle),
    borderRadius: BorderRadius.circular(12),
  ),
);

/// Text input on a glass surface. Thin wrapper so screens stop restating the
/// same decoration on every field.
class GlassField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? helper;
  final String? errorText;
  final bool obscureText;
  final bool autofocus;
  final bool enabled;
  final TextInputType? keyboardType;
  final int? maxLength;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextCapitalization textCapitalization;

  const GlassField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.helper,
    this.errorText,
    this.obscureText = false,
    this.autofocus = false,
    this.enabled = true,
    this.keyboardType,
    this.maxLength,
    this.onChanged,
    this.onSubmitted,
    this.textCapitalization = TextCapitalization.none,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: controller,
        obscureText: obscureText,
        autofocus: autofocus,
        enabled: enabled,
        keyboardType: keyboardType,
        maxLength: maxLength,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textCapitalization: textCapitalization,
        style: GoogleFonts.poppins(
          color: GlassLiquidTheme.textPrimary,
          fontSize: 14,
        ),
        decoration: glassInputDecoration(
          label,
          hint: hint,
          helper: helper,
          errorText: errorText,
          counterText: maxLength == null ? null : '',
        ),
      ),
    );
  }
}

/// Dialog on the same glass card as the rest of the app. Material's
/// AlertDialog paints an opaque slab that reads as a different application.
class GlassDialog extends StatelessWidget {
  final String title;
  final IconData? icon;
  final Widget content;
  final List<Widget> actions;
  final double width;

  const GlassDialog({
    super.key,
    required this.title,
    this.icon,
    required this.content,
    this.actions = const [],
    this.width = 440,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            width: width,
            decoration: BoxDecoration(
              // Denser than a panel: a dialog floats over live content and
              // needs to stay readable against whatever is behind it.
              //
              // This was the one colour in the package the tokenising pass
              // missed, and it was the worst one to miss: hardcoded to the
              // dark value, it painted a near-black panel under light mode's
              // dark text, so every dialog in every product came out unusable
              // the moment light was selected. The palette has carried the
              // right pair the whole time.
              color: GlassLiquidTheme.surfaceDialog,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: GlassLiquidTheme.borderStandard,
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: GlassLiquidTheme.shadowDialog,
                  blurRadius: 40,
                  offset: const Offset(0, 16),
                ),
              ],
            ),
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (icon != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: GlassLiquidTheme.accentBlue.withValues(
                            alpha: 0.2,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: GlassLiquidTheme.accentBlue.withValues(
                              alpha: 0.3,
                            ),
                          ),
                        ),
                        child: FaIcon(
                          icon,
                          color: GlassLiquidTheme.accentBlue,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 14),
                    ],
                    Expanded(
                      child: Text(
                        title,
                        style: GoogleFonts.poppins(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: GlassLiquidTheme.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Flexible(child: SingleChildScrollView(child: content)),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  // Wrap, not Row: three buttons on a narrow window overflowed
                  // and painted the yellow-and-black stripes over the dialog.
                  // agri_pos found this and fixed it in its own copy, with a
                  // test; the fix never made it back here, so every other
                  // product still had the bug. Taken from
                  // agri_pos/lib/widgets/glass_ui.dart.
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.end,
                      children: actions,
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

/// Dialog footer button. `primary` fills with the accent; otherwise it is the
/// same quiet glass as a header action.
class GlassDialogButton extends StatefulWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final IconData? icon;

  const GlassDialogButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.icon,
  });

  @override
  State<GlassDialogButton> createState() => _GlassDialogButtonState();
}

class _GlassDialogButtonState extends State<GlassDialogButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onPressed == null;
    final Color fill;
    final Color border;
    final Color fg;
    if (disabled) {
      fill = GlassLiquidTheme.surfaceDisabled;
      border = GlassLiquidTheme.borderSubtle;
      fg = GlassLiquidTheme.textDisabled;
    } else if (widget.primary) {
      // The accent by default; agri and pharma configure a neutral palette
      // instead, which is why this is a token rather than accentBlue inline.
      fill = _hover ? kGlassHoverFill : GlassLiquidTheme.primaryActionFill;
      border = _hover ? kGlassHoverBorder : GlassLiquidTheme.primaryActionBorder;
      fg = _hover
          ? GlassLiquidTheme.hoverForeground
          : GlassLiquidTheme.textPrimary;
    } else {
      fill = _hover ? kGlassHoverFill : GlassLiquidTheme.surfacePanel;
      border = _hover ? kGlassHoverBorder : GlassLiquidTheme.borderStandard;
      fg = _hover
          ? GlassLiquidTheme.hoverForeground
          : GlassLiquidTheme.textSecondary;
    }

    return MouseRegion(
      cursor: disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = !disabled),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                FaIcon(widget.icon, size: 13, color: fg),
                const SizedBox(width: 8),
              ],
              Text(
                widget.label,
                style: GoogleFonts.poppins(
                  color: fg,
                  fontSize: 13,
                  fontWeight: widget.primary
                      ? FontWeight.w600
                      : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Segmented picker on glass (role, payment channel, staffing mode).
class GlassSegmented<T> extends StatelessWidget {
  final List<(T, String, IconData?)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  const GlassSegmented({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: GlassLiquidTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: GlassLiquidTheme.borderSubtle),
      ),
      child: Row(
        children: [
          for (final o in options)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(o.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: o.$1 == selected
                        ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.2)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: o.$1 == selected
                          ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.5)
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (o.$3 != null) ...[
                        FaIcon(
                          o.$3,
                          size: 13,
                          color: o.$1 == selected
                              ? GlassLiquidTheme.textPrimary
                              : GlassLiquidTheme.textTertiary,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        o.$2,
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: o.$1 == selected
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: o.$1 == selected
                              ? GlassLiquidTheme.textPrimary
                              : GlassLiquidTheme.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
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
          FaIcon(icon, size: 64, color: GlassLiquidTheme.textTertiary),
          const SizedBox(height: 16),
          Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w500,
              color: GlassLiquidTheme.textSecondary,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 8),
            Text(
              subtitle!,
              style: GoogleFonts.poppins(
                fontSize: 14,
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
