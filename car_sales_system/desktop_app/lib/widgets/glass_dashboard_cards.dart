import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:theye_ui/theme.dart';

class GlassStatCard extends StatefulWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  final int animationDelay;

  const GlassStatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
    this.animationDelay = 0,
  });
  @override
  State<GlassStatCard> createState() => _GlassStatCardState();
}

class _GlassStatCardState extends State<GlassStatCard> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    // Was a ternary comparing `bg` to a hardcoded cream hex, which meant the
    // theme-aware value computed for the *non-hovering* case was discarded --
    // the base card fell through to a literal `Colors.white.withOpacity(0.08)`
    // regardless of what `bg` actually held. And the hover colours were
    // themselves hardcoded to the dark-mode cream/black pair, which is wrong
    // on a light page: `GlassLiquidTheme.hoverFill` is dark ink there, with
    // cream text, precisely so a hover state is still visible on a light
    // background (see `GlassPalette.hoverFill`'s own doc comment).
    //
    // The base fill reads `surfacePanel`, not `glassPrimary`: the latter is
    // this product's own solid white in the palette, but at runtime it is
    // also `ThemeProvider`'s adjustable background-gradient stop (see
    // `GlassLiquidTheme.updateBackgroundColors`), which for this product's
    // light theme is a grey, not this palette's white. `surfacePanel` is
    // never repointed that way, so it is the one token this card can take a
    // colour from and mean it.
    final bg = _isHovering ? GlassLiquidTheme.hoverFill : GlassLiquidTheme.surfacePanel;
    final br = _isHovering ? GlassLiquidTheme.hoverBorder : GlassLiquidTheme.glassBorder;
    final textColor = _isHovering ? GlassLiquidTheme.hoverForeground : GlassLiquidTheme.textPrimary;
    final subText = _isHovering ? GlassLiquidTheme.hoverForegroundMuted : GlassLiquidTheme.textSecondary;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovering = true),
      onExit: (_) => setState(() => _isHovering = false),
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusLarge),
          border: Border.all(color: br),
        ),
        padding: const EdgeInsets.all(GlassLiquidTheme.spacingLarge),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusLarge),
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(GlassLiquidTheme.spacingSmall),
                decoration: BoxDecoration(
                    color: widget.color.withOpacity(_isHovering ? 0.15 : 0.2),
                  borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusSmall),
                  border: Border.all(
                      color: widget.color.withOpacity(_isHovering ? 0.4 : 0.3),
                    width: 1,
                  ),
                ),
                child: FaIcon(
                    widget.icon,
                    color: _isHovering ? textColor : widget.color,
                  size: 20,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: GlassLiquidTheme.spacingSmall,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                    color: widget.color.withOpacity(_isHovering ? 0.14 : 0.1),
                  borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusSmall),
                ),
                child: Text(
                  'LIVE',
                  style: GlassLiquidTheme.caption.copyWith(
                      color: _isHovering ? textColor : widget.color,
                    fontWeight: FontWeight.w600,
                    ),
                ),
              ),
            ],
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          Text(
              widget.value,
            style: GlassLiquidTheme.heading2.copyWith(
              fontSize: 28,
              fontWeight: FontWeight.bold,
                color: textColor,
              ),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          Text(
              widget.title,
            style: GlassLiquidTheme.bodyMedium.copyWith(
                color: subText,
              ),
          ),
        ],
          ),
        ),
      ).animate(delay: Duration(milliseconds: widget.animationDelay))
        .fadeIn(duration: 600.ms, curve: Curves.easeOut)
          .slideY(begin: 0.3, end: 0, duration: 600.ms, curve: Curves.easeOut),
    );
  }
}

class GlassActivityCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String? time;
  final VoidCallback? onTap;

  const GlassActivityCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.time,
    this.onTap,
  });
  @override
  State<GlassActivityCard> createState() => _GlassActivityCardState();
}

class _GlassActivityCardState extends State<GlassActivityCard> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    // See _GlassStatCardState.build for why this reads the hover tokens
    // instead of hardcoded cream/black literals, and for `surfaceChip`
    // over `glassSecondary` -- this row sits inside the (now white)
    // "Recent Activity" panel, so it needs the token that stays a visible
    // step off white, not the one `ThemeProvider` repoints to a grey of
    // its own choosing.
    final bg = _isHovering ? GlassLiquidTheme.hoverFill : GlassLiquidTheme.surfaceChip;
    final br = _isHovering ? GlassLiquidTheme.hoverBorder : GlassLiquidTheme.glassBorder.withOpacity(0.5);
    final titleColor = _isHovering ? GlassLiquidTheme.hoverForeground : GlassLiquidTheme.textPrimary;
    final subColor = _isHovering ? GlassLiquidTheme.hoverForegroundMuted : GlassLiquidTheme.textSecondary;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovering = true),
      onExit: (_) => setState(() => _isHovering = false),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          border: Border.all(color: br),
        ),
        padding: const EdgeInsets.all(GlassLiquidTheme.spacingMedium),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(GlassLiquidTheme.spacingSmall),
            decoration: BoxDecoration(
                color: widget.color.withOpacity(_isHovering ? 0.15 : 0.2),
              borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusSmall),
            ),
            child: FaIcon(
                widget.icon,
                color: _isHovering ? titleColor : widget.color,
              size: 16,
            ),
          ),
          const SizedBox(width: GlassLiquidTheme.spacingMedium),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    widget.title,
                  style: GlassLiquidTheme.bodyLarge.copyWith(
                    fontWeight: FontWeight.w600,
                      color: titleColor,
                    ),
                ),
                const SizedBox(height: 4),
                Text(
                    widget.subtitle,
                    style: GlassLiquidTheme.bodySmall.copyWith(color: subColor),
                ),
              ],
            ),
          ),
            if (widget.time != null)
            Text(
                widget.time!,
                style: GlassLiquidTheme.caption.copyWith(color: subColor),
            ),
        ],
          ),
        ),
      ),
    );
  }
}

class GlassQuickActionCard extends StatefulWidget {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const GlassQuickActionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  State<GlassQuickActionCard> createState() => _GlassQuickActionCardState();
}

class _GlassQuickActionCardState extends State<GlassQuickActionCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _glowAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    
    _scaleAnimation = Tween<double>(
      begin: 1.0,
      end: 1.05,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    ));
    
    _glowAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    ));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _controller.forward(),
      onTapUp: (_) {
        _controller.reverse();
        widget.onTap?.call();
      },
      onTapCancel: () => _controller.reverse(),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Transform.scale(
            scale: _scaleAnimation.value,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
                boxShadow: [
                  BoxShadow(
                    color: GlassLiquidTheme.glassShadow,
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                  BoxShadow(
                    color: widget.color.withOpacity(0.3 * _glowAnimation.value),
                    blurRadius: 20 * _glowAnimation.value,
                    spreadRadius: 2 * _glowAnimation.value,
                  ),
                ],
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: GlassLiquidTheme.surfacePanel,
                  borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
                  border: Border.all(
                    color: GlassLiquidTheme.borderStandard,
                  ),
                ),
                padding: const EdgeInsets.all(GlassLiquidTheme.spacingLarge),
                child: Column(
                  children: [
                    FaIcon(
                      widget.icon,
                      color: widget.color,
                      size: 32,
                    ),
                    const SizedBox(height: GlassLiquidTheme.spacingSmall),
                    Text(
                      widget.title,
                      style: GlassLiquidTheme.bodyMedium.copyWith(
                        fontWeight: FontWeight.w600,
                        color: GlassLiquidTheme.textPrimary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class GlassNavigationCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final bool isSelected;
  final VoidCallback? onTap;

  const GlassNavigationCard({
    super.key,
    required this.title,
    required this.icon,
    this.isSelected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: GlassLiquidTheme.surfacePanel,
        borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
        border: Border.all(
          color: GlassLiquidTheme.borderStandard,
        ),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: GlassLiquidTheme.spacingMedium,
        vertical: GlassLiquidTheme.spacingSmall,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
        child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FaIcon(
            icon,
            color: isSelected ? GlassLiquidTheme.accentBlue : GlassLiquidTheme.textSecondary,
            size: 16,
          ),
          const SizedBox(width: GlassLiquidTheme.spacingSmall),
          Text(
            title,
            style: GlassLiquidTheme.bodyMedium.copyWith(
              color: isSelected ? GlassLiquidTheme.accentBlue : GlassLiquidTheme.textSecondary,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
        ),
      ),
    );
  }
}

class GlassProgressCard extends StatelessWidget {
  final String title;
  final double progress;
  final String progressText;
  final Color color;
  final IconData icon;

  const GlassProgressCard({
    super.key,
    required this.title,
    required this.progress,
    required this.progressText,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return _Hoverable(
      builder: (isHovering) {
        // See _GlassStatCardState.build for why this reads the hover tokens
        // instead of hardcoded cream/black literals, and `surfacePanel`
        // rather than `glassPrimary` for the same reason as that card.
        final bg = isHovering ? GlassLiquidTheme.hoverFill : GlassLiquidTheme.surfacePanel;
        final br = isHovering ? GlassLiquidTheme.hoverBorder : GlassLiquidTheme.glassBorder;
        final titleColor = isHovering ? GlassLiquidTheme.hoverForeground : GlassLiquidTheme.textPrimary;
        final subColor = isHovering ? GlassLiquidTheme.hoverForegroundMuted : GlassLiquidTheme.textSecondary;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusLarge),
        border: Border.all(color: br),
      ),
      padding: const EdgeInsets.all(GlassLiquidTheme.spacingLarge),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              FaIcon(
                icon,
                color: isHovering ? titleColor : color,
                size: 20,
              ),
              const SizedBox(width: GlassLiquidTheme.spacingSmall),
              Text(
                title,
                style: GlassLiquidTheme.bodyLarge.copyWith(
                  fontWeight: FontWeight.w600,
                  color: titleColor,
                ),
              ),
              const Spacer(),
              Text(
                progressText,
                style: GlassLiquidTheme.bodyMedium.copyWith(
                  color: isHovering ? titleColor : color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          Container(
            height: 8,
            decoration: BoxDecoration(
              // Was `Colors.black.withOpacity(0.08)` on hover -- an 8% black
              // wash is invisible against `hoverFill`'s own near-black in
              // light mode, where hovering warms the card to dark ink rather
              // than cream. `titleColor` is already the readable foreground
              // for whichever hover fill is actually showing. The track
              // itself is `surfaceChip`, not `glassSecondary`, for the same
              // reason as the activity row above: it needs to stay visible
              // against a white card, which `glassSecondary` cannot promise
              // once `ThemeProvider` has repointed it.
              color: isHovering ? titleColor.withOpacity(0.15) : GlassLiquidTheme.surfaceChip,
              borderRadius: BorderRadius.circular(4),
            ),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: progress.clamp(0.0, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  color: isHovering ? titleColor : color,
                  borderRadius: BorderRadius.circular(4),
                  boxShadow: [
                    BoxShadow(
                      color: (isHovering ? titleColor : color).withOpacity(0.5),
                      blurRadius: 8,
                      spreadRadius: 0,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
        );
      },
    );
  }
}

class _Hoverable extends StatefulWidget {
  final Widget Function(bool isHovering) builder;
  const _Hoverable({required this.builder});
  @override
  State<_Hoverable> createState() => _HoverableState();
}

class _HoverableState extends State<_Hoverable> {
  bool _isHovering = false;
  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovering = true),
      onExit: (_) => setState(() => _isHovering = false),
      child: widget.builder(_isHovering),
    );
  }
}
