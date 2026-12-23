import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:latlong2/latlong.dart';

import '../core/geo_bounds.dart';
import '../models/models.dart';
import '../providers.dart';

/// Live map of a shared SOS: the last known position of the person who
/// raised it, refreshed every 10 seconds through the public share token.
/// Opened by the driver or an accepted companion from the ride/chat banner.
class SosMapScreen extends ConsumerStatefulWidget {
  const SosMapScreen({super.key, required this.shareToken, this.initial});

  final String shareToken;
  final SosEvent? initial;

  @override
  ConsumerState<SosMapScreen> createState() => _SosMapScreenState();
}

class _SosMapScreenState extends ConsumerState<SosMapScreen> {
  final MapController _map = MapController();
  SosEvent? _event;
  Timer? _poll;
  bool _followed = false;

  @override
  void initState() {
    super.initState();
    _event = widget.initial;
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 10), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _map.dispose();
    super.dispose();
  }

  LatLng? get _point {
    final event = _event;
    if (event?.lastLat == null || event?.lastLng == null) return null;
    return LatLng(event!.lastLat!, event.lastLng!);
  }

  Future<void> _refresh() async {
    try {
      final event =
          await ref.read(extrasRepoProvider).sosShare(widget.shareToken);
      if (!mounted) return;
      setState(() => _event = event);
      final point = _point;
      if (point != null && !_followed) {
        _followed = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          try {
            _map.move(point, 16);
          } catch (_) {
            // The initialCenter already points there.
          }
        });
      }
    } catch (_) {
      // Offline or a bad token: the next poll retries.
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final event = _event;
    final point = _point;
    final resolved = event?.isResolved == true;
    return Scaffold(
      appBar: AppBar(title: const Text('SOS live map')),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: point ?? pakistanCenter,
              initialZoom: point == null ? 6 : 15,
              cameraConstraint: pakistanCameraConstraint,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.haider.co_ride',
              ),
              if (point != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: point,
                      width: 200,
                      height: 84,
                      alignment: Alignment.bottomCenter,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(999),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                            child: Text(
                              event?.userName ?? 'SOS',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                          Icon(
                            CupertinoIcons.exclamationmark_triangle_fill,
                            size: 38,
                            color: HaiderStatus.of(
                              HaiderStatusKind.danger,
                              p,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
          Positioned(
            left: HaiderSpacing.s16,
            right: HaiderSpacing.s16,
            bottom: HaiderSpacing.s16,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      event?.userName == null
                          ? 'SOS alert'
                          : 'SOS · ${event!.userName}',
                      style: HaiderText.section,
                    ),
                    const SizedBox(height: HaiderSpacing.s4),
                    Text(
                      event == null
                          ? 'Waiting for the alert…'
                          : point == null
                              ? 'No position shared yet - checking every 10 seconds.'
                              : 'Last position ${point.latitude.toStringAsFixed(5)}, '
                                  '${point.longitude.toStringAsFixed(5)} · updated every 10s',
                      style: HaiderText.small.copyWith(color: p.inkMuted),
                    ),
                    const SizedBox(height: HaiderSpacing.s4),
                    Text(
                      resolved
                          ? 'This alert was resolved.'
                          : 'The alert is open. Emergency services: 1122.',
                      style: HaiderText.small.copyWith(
                        color: resolved
                            ? p.inkMuted
                            : HaiderStatus.of(HaiderStatusKind.danger, p),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
