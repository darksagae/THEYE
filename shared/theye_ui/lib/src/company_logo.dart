import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Supplies the operator's logo bytes, or null when none has been uploaded.
///
/// Each product passes its own config's loader — `PosConfig.instance.logoBytes`
/// in the POS products, whatever the equivalent is elsewhere. The widget stays
/// out of the business of knowing which config a product uses.
typedef LogoBytesLoader = Future<Uint8List?> Function();

/// The operator's logo, as uploaded in the setup wizard.
///
/// Every logo in the UI should go through this widget so one upload rebrands
/// the whole app at once.
///
/// There is deliberately **no bundled image behind it**. When no logo has been
/// uploaded you get [CompanyLogoPlaceholder] — the company's initials — never
/// another company's artwork. A bundled fallback would stamp whichever logo
/// happened to be in the build onto a different client's receipts and invoices,
/// which is exactly what this repo's white-label rule forbids.
class CompanyLogo extends StatelessWidget {
  const CompanyLogo({
    super.key,
    required this.loadBytes,
    this.initials = '',
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.placeholder,
    this.fallbackIcon,
  });

  /// Where the bytes come from. See [LogoBytesLoader].
  final LogoBytesLoader loadBytes;

  /// Company initials, shown by the placeholder when there is no logo yet.
  final String initials;

  final double? width;
  final double? height;
  final BoxFit fit;

  /// Shown when no logo has been uploaded. Defaults to the initials mark.
  final Widget? placeholder;

  /// Glyph the placeholder falls back to when even the company name is blank —
  /// a fresh install, before the wizard has run. Products pass something that
  /// suits them; there is no sensible universal default, so it stays optional.
  final IconData? fallbackIcon;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: loadBytes(),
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
      placeholder ??
      CompanyLogoPlaceholder(
        initials: initials,
        width: width,
        height: height,
        fallbackIcon: fallbackIcon,
      );
}

/// Neutral stand-in for a company that has not uploaded a logo: its initials on
/// a tinted rounded square, falling back to [fallbackIcon] when even the company
/// name is still blank.
class CompanyLogoPlaceholder extends StatelessWidget {
  const CompanyLogoPlaceholder({
    super.key,
    this.initials = '',
    this.width,
    this.height,
    this.fallbackIcon,
  });

  final String initials;
  final double? width;
  final double? height;
  final IconData? fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final side = (height ?? width ?? 40).clamp(16.0, 512.0);

    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(side * 0.2),
      ),
      child: Padding(
        padding: EdgeInsets.all(side * 0.15),
        child: FittedBox(
          fit: BoxFit.contain,
          child: initials.isEmpty
              ? Icon(
                  fallbackIcon ?? Icons.business_rounded,
                  color: scheme.primary,
                )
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
