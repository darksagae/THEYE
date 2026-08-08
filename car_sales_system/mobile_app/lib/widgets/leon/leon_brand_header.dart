import 'package:flutter/material.dart';
import '../../theme/leon_theme.dart';
import '../../config/app_branding.dart';
import '../company_logo.dart';

/// Company logo + company name on every control screen.
class LeonBrandHeader extends StatelessWidget {
  final String? title;
  final String? subtitle;
  final Widget? trailing;

  const LeonBrandHeader({
    super.key,
    this.title,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    // Rebuild when the company name or logo changes in Settings → Branding.
    return ValueListenableBuilder<int>(
      valueListenable: AppBranding.revision,
      builder: (context, _, __) => _buildHeader(context),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: const CompanyLogo(width: 42, height: 42),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppBranding.companyName,
                  style: LeonTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: LeonColors.accent,
                    letterSpacing: 0.2,
                  ),
                ),
                if (title != null) ...[
                  const SizedBox(height: 2),
                  Text(title!, style: LeonTypography.heading(fontSize: 22)),
                ],
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: LeonTypography.sans(fontSize: 11, color: LeonColors.secondary),
                  ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
