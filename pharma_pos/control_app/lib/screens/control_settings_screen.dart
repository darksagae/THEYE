import 'package:flutter/material.dart';

import 'package:control_core/control_core.dart';
import '../theme/leon_theme.dart';
import '../widgets/leon/leon_bezel_card.dart';
import '../widgets/leon/leon_brand_header.dart';
import '../widgets/leon/leon_section_header.dart';

class ControlSettingsScreen extends StatelessWidget {
  const ControlSettingsScreen({super.key, required this.onLogout});

  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 120),
        children: [
          const LeonBrandHeader(title: 'Settings'),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const LeonSectionHeader('Connection'),
                const SizedBox(height: 10),
                LeonBezelCard(
                  child: Column(children: [
                    _row('Company', AppBranding.companyName),
                    const Divider(height: 20),
                    _row('Cloud portal', AppBranding.serverUrl),
                    const Divider(height: 20),
                    _row('Session',
                        AppBranding.clientToken.isEmpty ? 'Not signed in' : 'Active'),
                  ]),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: onLogout,
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('Sign out'),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'The control center is read-only. It reads your private cloud '
                  'portal using the manager credentials from the main POS.',
                  style: LeonTypography.sans(
                      fontSize: 11, color: LeonColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 96,
          child: Text(label,
              style: LeonTypography.sectionLabel(color: LeonColors.secondary)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(value,
              style: LeonTypography.sans(
                  fontSize: 13, fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}
