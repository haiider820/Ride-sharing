import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import '../screens/sos_map.dart';
import 'pill.dart';

/// Shown to everyone on a ride while an SOS is open: who raised it and a
/// button to the live map. This is how the companion sees the SOS after the
/// request is accepted (there is no push channel).
class RideSosBanner extends ConsumerWidget {
  const RideSosBanner({super.key, required this.rideStatusId});

  final String rideStatusId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.haider;
    return FutureBuilder<List<SosEvent>>(
      future: ref.watch(extrasRepoProvider).rideSos(rideStatusId),
      builder: (context, snap) {
        final alerts = snap.data ?? const <SosEvent>[];
        if (alerts.isEmpty) return const SizedBox.shrink();
        final alert = alerts.first;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(HaiderSpacing.s12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      CupertinoIcons.exclamationmark_triangle_fill,
                      color: HaiderStatus.of(HaiderStatusKind.danger, p),
                    ),
                    const SizedBox(width: HaiderSpacing.s8),
                    Expanded(
                      child: Text(
                        alert.userName == null
                            ? 'SOS is active on this ride'
                            : 'SOS · ${alert.userName}',
                        style: HaiderText.section,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: HaiderSpacing.s8),
                Pill.secondary(
                  label: 'Open live map',
                  icon: CupertinoIcons.map,
                  expand: false,
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SosMapScreen(
                        shareToken: alert.shareToken,
                        initial: alert,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
