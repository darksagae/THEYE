import 'package:flutter/material.dart';

import '../theme/leon_theme.dart';

/// Centered spinner used while a control screen loads its data.
class ControlLoading extends StatelessWidget {
  const ControlLoading({super.key});

  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator());
}

/// Friendly "couldn't reach the portal" panel with a retry, in the Leon look.
class ControlError extends StatelessWidget {
  final String error;
  final VoidCallback onRetry;
  const ControlError({super.key, required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_rounded, size: 42, color: LeonColors.muted),
          const SizedBox(height: 14),
          Text(error,
              textAlign: TextAlign.center,
              style: LeonTypography.sans(
                  fontSize: 13, color: LeonColors.secondary)),
          const SizedBox(height: 16),
          OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retry')),
        ]),
      ),
    );
  }
}
