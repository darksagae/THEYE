import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../config/app_branding.dart';
import '../theme/leon_theme.dart';

/// The company's logo, as set in Settings → Branding.
///
/// Every logo in the control app goes through this widget so one change
/// rebrands the whole app at once. There is no bundled image behind it: with
/// no logo set you get [CompanyLogoPlaceholder] (the company's initials),
/// never another company's artwork.
class CompanyLogo extends StatelessWidget {
  const CompanyLogo({
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.placeholder,
  });

  final double? width;
  final double? height;
  final BoxFit fit;

  /// Shown when no logo has been set. Defaults to the initials mark.
  final Widget? placeholder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppBranding.revision,
      builder: (context, _, __) {
        // Fast path: cache is warm, so no frame shows the placeholder first.
        final cached = AppBranding.logoBytesSync;
        if (cached.isNotEmpty) return _image(context, cached);

        return FutureBuilder<Uint8List>(
          future: AppBranding.logoBytes(),
          builder: (context, snapshot) {
            final bytes = snapshot.data;
            if (bytes == null || bytes.isEmpty) return _fallback(context);
            return _image(context, bytes);
          },
        );
      },
    );
  }

  Widget _image(BuildContext context, Uint8List bytes) => Image.memory(
        bytes,
        width: width,
        height: height,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (context, _, __) => _fallback(context),
      );

  Widget _fallback(BuildContext context) =>
      placeholder ?? CompanyLogoPlaceholder(width: width, height: height);
}

/// Neutral stand-in for a company that has not set a logo: its initials on a
/// tinted rounded square, falling back to a car glyph when the company name is
/// still blank.
class CompanyLogoPlaceholder extends StatelessWidget {
  const CompanyLogoPlaceholder({super.key, this.width, this.height});

  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final initials = AppBranding.initials;
    final side = (height ?? width ?? 42).clamp(16.0, 512.0);

    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: LeonColors.accentTint,
        borderRadius: BorderRadius.circular(side * 0.24),
      ),
      child: Padding(
        padding: EdgeInsets.all(side * 0.18),
        child: FittedBox(
          fit: BoxFit.contain,
          child: initials.isEmpty
              ? const Icon(Icons.directions_car_rounded,
                  color: LeonColors.accent)
              : Text(
                  initials,
                  style: LeonTypography.sans(
                    fontWeight: FontWeight.w700,
                    color: LeonColors.accent,
                  ),
                ),
        ),
      ),
    );
  }
}
