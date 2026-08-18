import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../models/models.dart';
import 'artwork_image.dart';
import 'focus_ring.dart';

/// One poster in a rail or a grid.
///
/// Deliberately *not* built on GlassCard. Glass belongs on the chrome of this
/// app — the nav rail, dialogs, settings — not over the artwork. A poster is
/// the content; frosting it would be like putting a scrim over the thing the
/// viewer came to look at. What it does take from the shared theme is
/// everything else: radii, spacing, type and the accent used for focus.
class PosterCard extends StatelessWidget {
  const PosterCard({
    super.key,
    required this.title,
    this.onPressed,
    this.autofocus = false,
    this.width = 150,
    this.progressPercent,
    this.subtitle,
  });

  final MediaTitle title;
  final VoidCallback? onPressed;
  final bool autofocus;
  final double width;

  /// When set, draws the Continue Watching progress bar under the poster.
  final int? progressPercent;

  final String? subtitle;

  double get _height => width * 1.5; // standard 2:3 poster

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: GlassLiquidTheme.spacingMedium),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            FocusRing(
              onPressed: onPressed,
              autofocus: autofocus,
              semanticLabel: title.name,
              borderRadius: GlassLiquidTheme.radiusMedium,
              child: SizedBox(
                width: width,
                height: _height,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _Artwork(path: title.posterPath, name: title.name),
                    if (progressPercent != null && progressPercent! > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: _ProgressBar(percent: progressPercent!),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            Text(
              title.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: GlassLiquidTheme.textPrimary,
              ),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The poster image, or a readable stand-in.
///
/// No bundled placeholder artwork, for the same reason the operator's logo has
/// none: a shipped image would show one library's art in another's catalogue.
/// A missing poster falls back to the title's own name on a neutral tile.
class _Artwork extends StatelessWidget {
  const _Artwork({required this.path, required this.name});

  final String? path;
  final String name;

  @override
  Widget build(BuildContext context) {
    final provider = artworkProvider(path);
    if (provider != null) {
      return Image(
        image: provider,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _fallback(),
      );
    }
    return _fallback();
  }

  Widget _fallback() => Container(
    color: GlassLiquidTheme.glassPrimary,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(GlassLiquidTheme.spacingSmall),
    child: Text(
      name,
      textAlign: TextAlign.center,
      maxLines: 4,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.poppins(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: GlassLiquidTheme.textSecondary,
      ),
    ),
  );
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 4,
      color: Colors.black.withValues(alpha: 0.55),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: (percent / 100).clamp(0.0, 1.0),
        child: Container(color: GlassLiquidTheme.accentBlue),
      ),
    );
  }
}
