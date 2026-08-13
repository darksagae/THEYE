import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/company/company_config.dart';

/// The buying company's logo, as uploaded in the setup wizard.
///
/// Every logo in the UI goes through this widget so one upload rebrands the
/// whole app at once. There is no bundled image behind it: when the company
/// has not uploaded a logo yet you get [CompanyLogoPlaceholder] (its
/// initials), never another company's artwork.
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

  /// Shown when no logo has been uploaded. Defaults to the initials mark.
  final Widget? placeholder;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: CompanyConfig.instance.logoBytes(),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) return _fallback(context);
        return Image.memory(
          bytes,
          width: width,
          height: height,
          fit: fit,
          gaplessPlayback: true,
          errorBuilder: (context, _, __) => _fallback(context),
        );
      },
    );
  }

  Widget _fallback(BuildContext context) =>
      placeholder ?? CompanyLogoPlaceholder(width: width, height: height);
}

/// Neutral stand-in for a company that has not uploaded a logo: its initials
/// on a tinted rounded square, falling back to a car glyph when even the
/// company name is still blank (a fresh install, before the wizard runs).
class CompanyLogoPlaceholder extends StatelessWidget {
  const CompanyLogoPlaceholder({super.key, this.width, this.height});

  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initials = CompanyConfig.instance.initials;
    final side = (height ?? width ?? 40).clamp(16.0, 512.0);

    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primary.withOpacity(0.12),
        borderRadius: BorderRadius.circular(side * 0.2),
      ),
      child: Padding(
        padding: EdgeInsets.all(side * 0.15),
        child: FittedBox(
          fit: BoxFit.contain,
          child: initials.isEmpty
              ? Icon(Icons.directions_car_rounded, color: scheme.primary)
              : Text(
                  initials,
                  style: TextStyle(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
        ),
      ),
    );
  }
}
