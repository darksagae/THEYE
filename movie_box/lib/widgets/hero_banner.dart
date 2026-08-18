import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../models/models.dart';
import 'artwork_image.dart';
import 'focus_ring.dart';

/// The featured title across the top of Home: backdrop, name, metadata line,
/// synopsis and a Play button.
///
/// The metadata line is the one from the reference layout — rating, year and
/// genres, separated by middots — and each part is omitted rather than shown
/// empty when the operator has not supplied it. A catalogue built from a folder
/// scan will often have nothing but filenames, and a hero reading
/// "★ null | null | " is worse than one that just shows the name.
class HeroBanner extends StatelessWidget {
  const HeroBanner({
    super.key,
    required this.title,
    this.onPlay,
    this.onDetails,
    this.autofocus = false,
    this.height = 420,
  });

  final MediaTitle title;
  final VoidCallback? onPlay;
  final VoidCallback? onDetails;
  final bool autofocus;
  final double height;

  String get _meta {
    final parts = <String>[
      if (title.rating != null) '★ ${title.rating!.toStringAsFixed(1)}',
      if (title.year != null) '${title.year}',
      if (title.genres.isNotEmpty) title.genres.join(', '),
    ];
    return parts.join('  ·  ');
  }

  @override
  Widget build(BuildContext context) {
    final meta = _meta;

    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _Backdrop(path: title.backdropPath ?? title.posterPath),
          // Scrim. Without it, white text over a bright backdrop is unreadable,
          // and there is no way to know what the operator's artwork looks like.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  GlassLiquidTheme.currentBackground,
                  GlassLiquidTheme.currentBackground.withValues(alpha: 0.85),
                  GlassLiquidTheme.currentBackground.withValues(alpha: 0.1),
                ],
                stops: const [0.0, 0.45, 1.0],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  GlassLiquidTheme.currentBackground,
                  GlassLiquidTheme.currentBackground.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.6],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              GlassLiquidTheme.spacingXLarge,
              GlassLiquidTheme.spacingXLarge,
              GlassLiquidTheme.spacingXLarge,
              GlassLiquidTheme.spacingLarge,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Text(
                    title.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 44,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                      color: GlassLiquidTheme.textPrimary,
                    ),
                  ),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  Text(
                    meta,
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      color: GlassLiquidTheme.textSecondary,
                    ),
                  ),
                ],
                if (title.synopsis.isNotEmpty) ...[
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Text(
                      title.synopsis,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        height: 1.5,
                        color: GlassLiquidTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: GlassLiquidTheme.spacingLarge),
                Row(
                  children: [
                    _HeroButton(
                      icon: FontAwesomeIcons.play,
                      label: 'Play',
                      filled: true,
                      autofocus: autofocus,
                      onPressed: onPlay,
                    ),
                    const SizedBox(width: GlassLiquidTheme.spacingMedium),
                    _HeroButton(
                      icon: FontAwesomeIcons.circleInfo,
                      label: 'More info',
                      onPressed: onDetails,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.path});

  final String? path;

  @override
  Widget build(BuildContext context) {
    final provider = artworkProvider(path);
    if (provider != null) {
      return Image(
        image: provider,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    }
    // No artwork: the theme's own gradient, which is what the rest of the app
    // sits on anyway.
    return DecoratedBox(
      decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
    );
  }
}

class _HeroButton extends StatelessWidget {
  const _HeroButton({
    required this.icon,
    required this.label,
    this.onPressed,
    this.filled = false,
    this.autofocus = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return FocusRing(
      onPressed: onPressed,
      autofocus: autofocus,
      semanticLabel: label,
      borderRadius: 26,
      scaleOnFocus: 1.05,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 13),
        decoration: BoxDecoration(
          color: filled
              ? GlassLiquidTheme.textPrimary
              : Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(26),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FaIcon(
              icon,
              size: 14,
              color: filled
                  ? GlassLiquidTheme.currentBackground
                  : GlassLiquidTheme.textPrimary,
            ),
            const SizedBox(width: GlassLiquidTheme.spacingSmall),
            Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: filled
                    ? GlassLiquidTheme.currentBackground
                    : GlassLiquidTheme.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
