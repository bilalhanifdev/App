// lib/widgets/offline_banner.dart
// Shown when there is no network connectivity.

import 'package:flutter/material.dart';

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});
  @override
  Widget build(BuildContext context) {
    // Simple placeholder — always hidden for now.
    // Integrate connectivity_plus if you want real network detection.
    return const SizedBox.shrink();
  }
}
