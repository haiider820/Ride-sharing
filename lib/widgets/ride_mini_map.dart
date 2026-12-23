import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:latlong2/latlong.dart';

import '../core/geo_bounds.dart';

/// A small, non-interactive map of a ride request: pickup, drop-off and a
/// dashed path between them, fitted to both points.
class RideMiniMap extends StatelessWidget {
  const RideMiniMap({
    super.key,
    required this.from,
    required this.to,
    this.height = 160,
  });

  final LatLng? from;
  final LatLng? to;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final origin = from;
    final destination = to;
    if (origin == null || destination == null) {
      return Container(
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: p.surfaceHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          'Map preview unavailable',
          style: HaiderText.small.copyWith(color: p.inkMuted),
        ),
      );
    }
    final points = [origin, destination];
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: height,
        child: FlutterMap(
          options: MapOptions(
            initialCenter: origin,
            initialZoom: 11,
            initialCameraFit: CameraFit.coordinates(
              coordinates: points,
              padding: const EdgeInsets.all(34),
            ),
            cameraConstraint: pakistanCameraConstraint,
            interactionOptions:
                const InteractionOptions(flags: InteractiveFlag.none),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.haider.co_ride',
            ),
            PolylineLayer(
              polylines: [
                Polyline(
                  points: points,
                  strokeWidth: 4,
                  color: p.primary,
                  pattern: StrokePattern.dashed(segments: [10, 8]),
                ),
              ],
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: origin,
                  width: 18,
                  height: 18,
                  child: _Dot(color: p.primary),
                ),
                Marker(
                  point: destination,
                  width: 18,
                  height: 18,
                  child: _Dot(color: p.accent),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 4),
        ],
      ),
    );
  }
}
