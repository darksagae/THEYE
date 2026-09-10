import 'dart:ui';
import 'package:flutter/material.dart';
import 'glass_liquid_theme.dart';

class GlassContainer extends StatelessWidget {
  final Widget child;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderWidth;
  final List<BoxShadow>? boxShadow;
  final ImageFilter? backdropFilter;
  final bool enableBlur;
  final Gradient? gradient;

  /// Paint the fill flat: one colour, no lit edge, no shadow.
  ///
  /// The glass gradient and the drop shadow are what make a panel read as a
  /// pane floating over the page. On a button they only muddy the colour it
  /// was given -- an amber that shades to a lighter amber at one corner and
  /// carries a dark halo underneath is not the amber anybody chose.
  final bool flat;
  final VoidCallback? onTap;
  final bool enableHover;
  final Duration animationDuration;

  const GlassContainer({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.padding,
    this.margin,
    this.borderRadius = GlassLiquidTheme.radiusLarge,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth = 1.0,
    this.boxShadow,
    this.backdropFilter,
    this.enableBlur = true,
    this.gradient,
    this.flat = false,
    this.onTap,
    this.enableHover = true,
    this.animationDuration = const Duration(milliseconds: 200),
  });

  /// The fill, resolved so that [backgroundColor] actually reaches the paint.
  ///
  /// A BoxDecoration given both a color and a gradient paints only the
  /// gradient -- the shader replaces the color outright. This container
  /// always supplied a default gradient, so every caller that asked for a
  /// backgroundColor got the same grey glass instead and nothing could be
  /// told apart: a screen of GlassButtons all rendered identically whatever
  /// colour each one asked for. So the gradient is now derived from the
  /// colour when there is one, keeping the lit top-left edge that makes it
  /// read as glass while letting the colour through.
  ///
  /// An explicit [gradient] still wins, and a caller that passes no colour
  /// still gets the original surface gradient, so nothing that looked right
  /// before moves.
  Gradient? get _fill {
    if (gradient != null) return gradient;
    if (flat) return null;
    final bg = backgroundColor;
    if (bg == null) {
      return LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [GlassLiquidTheme.surfaceChip, GlassLiquidTheme.surfaceSubtle],
      );
    }
    // A caller asking for nothing gets nothing -- a gradient here would
    // paint a wash over what is meant to be see-through.
    if (bg.a == 0) return null;
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color.alphaBlend(const Color(0x26FFFFFF), bg), bg],
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget container = Container(
      width: width,
      height: height,
      margin: margin,
      decoration: BoxDecoration(
        color: backgroundColor ?? GlassLiquidTheme.surfacePanel,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? GlassLiquidTheme.borderStandard,
          width: borderWidth,
        ),
        boxShadow:
            boxShadow ??
            [
              BoxShadow(
                color: GlassLiquidTheme.glassShadow,
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
        gradient: _fill,
      ),
      child: enableBlur
          ? ClipRRect(
              borderRadius: BorderRadius.circular(borderRadius),
              child: BackdropFilter(
                filter: backdropFilter ?? GlassLiquidTheme.backdropBlur,
                child: Padding(
                  padding: padding ?? EdgeInsets.zero,
                  child: child,
                ),
              ),
            )
          : Padding(padding: padding ?? EdgeInsets.zero, child: child),
    );

    if (onTap != null) {
      return AnimatedContainer(
        duration: animationDuration,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(borderRadius),
            child: container,
          ),
        ),
      );
    }

    return container;
  }
}

class GlassCard extends StatelessWidget {
  final Widget child;
  final String? title;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? borderColor;
  final bool enableHover;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.padding,
    this.margin,
    this.borderRadius = GlassLiquidTheme.radiusLarge,
    this.backgroundColor,
    this.borderColor,
    this.enableHover = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      margin: margin,
      borderRadius: borderRadius,
      backgroundColor: backgroundColor,
      borderColor: borderColor,
      enableHover: enableHover,
      onTap: onTap,
      // The padding wraps the whole card, title included.
      //
      // It used to wrap only `child`, which meant a card given both a title
      // and a padding drew that title hard against its own border - outside
      // the rounded corner and clipped along the top edge. The gallery golden
      // caught it. Cards that pass no padding are unaffected: the default is
      // still zero, so nothing that looks right today moves.
      child: Padding(
        padding: padding ?? EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null || trailing != null)
              Padding(
                padding: const EdgeInsets.only(
                  bottom: GlassLiquidTheme.spacingMedium,
                ),
                child: Row(
                  children: [
                    if (title != null)
                      Expanded(
                        child: Text(title!, style: GlassLiquidTheme.heading3),
                      ),
                    if (trailing != null) trailing!,
                  ],
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

class GlassButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final bool isLoading;
  final bool isEnabled;

  const GlassButton({
    super.key,
    required this.child,
    this.onPressed,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius = GlassLiquidTheme.radiusMedium,
    this.padding,
    this.width,
    this.height,
    this.isLoading = false,
    this.isEnabled = true,
  });

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 150),
      vsync: this,
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.95).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  /// A button with nothing to call is a disabled button.
  ///
  /// [isEnabled] used to be the only thing consulted here, and it defaults to
  /// true -- so `onPressed: null`, which is how the whole framework spells
  /// "not available right now", still drew a live button that rippled under
  /// the finger and did nothing. Split off items sat next to Settle bill
  /// looking every bit as ready as it was.
  bool get _enabled =>
      widget.isEnabled && !widget.isLoading && widget.onPressed != null;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _scaleAnimation,
      builder: (context, child) {
        return Opacity(
          // Dimmed rather than greyed: the button keeps whatever colour it
          // was given, so a disabled primary action still reads as the
          // primary action, just out of reach.
          opacity: _enabled ? 1.0 : 0.45,
          child: Transform.scale(
            scale: _scaleAnimation.value,
            child: GlassContainer(
              width: widget.width,
              height: widget.height,
              padding:
                  widget.padding ??
                  const EdgeInsets.symmetric(
                    horizontal: GlassLiquidTheme.spacingLarge,
                    vertical: GlassLiquidTheme.spacingMedium,
                  ),
              borderRadius: widget.borderRadius,
              // No navy fallback. glassSecondary is the palette's navy
              // stop, and while GlassContainer was discarding
              // backgroundColor this default was inert -- an uncoloured
              // button drew the neutral surface glass. Honouring the colour
              // turned every plain button navy at once. A button that names
              // no colour wants the neutral glass it always had, and passing
              // null is how that is asked for.
              backgroundColor: widget.backgroundColor,
              borderColor: widget.borderColor ?? GlassLiquidTheme.glassBorder,
              enableBlur: true,
              // Flat: one colour, no lit corner, no halo. The glass gradient
              // and the drop shadow are what make a panel read as floating
              // over the page; on a button they only muddy the colour it was
              // given. An amber that shades to a paler amber at one corner
              // and sits on a dark smear is not the amber anybody chose, and
              // stacked buttons piled their shadows into one smudge.
              flat: true,
              onTap: _enabled
                  ? () {
                      _animationController.forward().then((_) {
                        _animationController.reverse();
                      });
                      widget.onPressed?.call();
                    }
                  : null,
              child: Center(
                child: widget.isLoading
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            GlassLiquidTheme.textPrimary,
                          ),
                        ),
                      )
                    : widget.child,
              ),
            ),
          ),
        );
      },
    );
  }
}

class GlassInputField extends StatelessWidget {
  final TextEditingController? controller;
  final String? hintText;
  final String? labelText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final bool obscureText;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final void Function(String)? onChanged;

  /// Fired when the field is submitted — Enter on a keyboard, the action key
  /// on a soft keyboard, or OK on a remote. Search boxes need it; without one
  /// the only way to run a search is to reach for the button beside it, which
  /// on a television means leaving the field and travelling there.
  final void Function(String)? onSubmitted;

  final void Function()? onTap;
  final bool readOnly;
  final int? maxLines;
  final Color? backgroundColor;
  final Color? borderColor;
  final double borderRadius;

  const GlassInputField({
    super.key,
    this.controller,
    this.hintText,
    this.labelText,
    this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.keyboardType,
    this.validator,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.readOnly = false,
    this.maxLines = 1,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius = GlassLiquidTheme.radiusMedium,
  });

  @override
  Widget build(BuildContext context) {
    final field = _field();
    if (labelText == null) return field;

    // The label is drawn above the field rather than handed to InputDecoration.
    //
    // Material floats a label onto its own border line, which sits at the top
    // edge of the decoration. This widget's border belongs to the surrounding
    // GlassContainer and has no gap cut in it, so a floated label gets sliced
    // in half by the glass edge — and contentPadding does not help, because it
    // moves the text, not the label. Putting the label outside the container
    // sidesteps the whole mechanism.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            labelText!,
            style: GlassLiquidTheme.caption.copyWith(
              color: GlassLiquidTheme.textTertiary,
            ),
          ),
        ),
        field,
      ],
    );
  }

  Widget _field() {
    return GlassContainer(
      // Neutral for the same reason as GlassButton above: glassPrimary is a
      // navy stop, and this default only began painting once the colour was
      // honoured.
      backgroundColor: backgroundColor,
      borderColor: borderColor ?? GlassLiquidTheme.glassBorder,
      borderRadius: borderRadius,
      enableBlur: true,
      padding: EdgeInsets.zero,
      child: TextFormField(
        controller: controller,
        obscureText: obscureText,
        keyboardType: keyboardType,
        validator: validator,
        onChanged: onChanged,
        onFieldSubmitted: onSubmitted,
        onTap: onTap,
        readOnly: readOnly,
        maxLines: maxLines,
        style: GlassLiquidTheme.bodyLarge,
        decoration: InputDecoration(
          // Falls back to the label as placeholder text when no hint is given,
          // so an empty field still says what it is.
          hintText: hintText ?? labelText,
          hintStyle: GlassLiquidTheme.bodyMedium.copyWith(
            color: GlassLiquidTheme.textTertiary,
          ),
          labelStyle: GlassLiquidTheme.bodyMedium,
          prefixIcon: prefixIcon != null
              ? Padding(
                  padding: const EdgeInsets.only(left: 8, right: 6),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: Center(child: prefixIcon),
                  ),
                )
              : null,
          suffixIcon: suffixIcon,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(borderRadius),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(borderRadius),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(borderRadius),
            borderSide: BorderSide(
              color: GlassLiquidTheme.accentBlue,
              width: 2,
            ),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(borderRadius),
            borderSide: BorderSide(color: GlassLiquidTheme.accentRed, width: 2),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(borderRadius),
            borderSide: BorderSide(color: GlassLiquidTheme.accentRed, width: 2),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: GlassLiquidTheme.spacingMedium,
            vertical: GlassLiquidTheme.spacingMedium,
          ),
          filled: false,
        ),
      ),
    );
  }
}

class GlassFloatingPanel extends StatelessWidget {
  final Widget child;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? backgroundColor;
  final bool enableBlur;
  final Alignment alignment;

  const GlassFloatingPanel({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.padding,
    this.margin,
    this.borderRadius = GlassLiquidTheme.radiusXLarge,
    this.backgroundColor,
    this.enableBlur = true,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: GlassContainer(
        width: width,
        height: height,
        margin: margin,
        padding: padding,
        borderRadius: borderRadius,
        backgroundColor: backgroundColor,
        enableBlur: enableBlur,
        boxShadow: [
          BoxShadow(
            color: GlassLiquidTheme.glassShadowLarge,
            blurRadius: 30,
            offset: const Offset(0, 12),
          ),
        ],
        child: child,
      ),
    );
  }
}
