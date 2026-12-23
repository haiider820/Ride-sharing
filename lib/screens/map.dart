import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../core/geo_bounds.dart';
import '../core/location.dart';
import '../models/models.dart';
import '../providers.dart';

/// In-app OpenStreetMap view of a ride: origin and destination (stored
/// coordinates when the poster picked them, OSM search otherwise), the
/// real driving route from OSRM, and the live positions of everyone in
/// the car. No Google Maps anywhere.
class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({
    super.key,
    required this.rideStatusId,
    required this.originText,
    required this.destinationText,
    this.originLat,
    this.originLng,
    this.destinationLat,
    this.destinationLng,
  });

  final String rideStatusId;
  final String originText;
  final String destinationText;

  /// Exact pick-up / drop-off points chosen on the map when posting.
  /// When present they beat a text search (which can land on the wrong
  /// side of a city).
  final double? originLat;
  final double? originLng;
  final double? destinationLat;
  final double? destinationLng;

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  final MapController _map = MapController();
  LatLng? _origin;
  LatLng? _destination;
  LatLng? _me;
  List<TrailPoint> _myTrail = const [];
  final Map<String, TrackedPosition> _others = {};
  List<LatLng> _route = [];
  Timer? _poll;
  Timer? _push;
  String? _note;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _push?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    await _geocode();
    await _sharePosition();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _refreshOthers());
    _push = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _sharePosition(),
    );
    await _refreshOthers();
  }

  Future<void> _geocode() async {
    final repo = ref.read(extrasRepoProvider);
    try {
      final from = widget.originLat != null && widget.originLng != null
          ? LatLng(widget.originLat!, widget.originLng!)
          : (await repo.searchPlaces(
              widget.originText,
            )).map((place) => LatLng(place.lat, place.lon)).firstOrNull;
      final to = widget.destinationLat != null && widget.destinationLng != null
          ? LatLng(widget.destinationLat!, widget.destinationLng!)
          : (await repo.searchPlaces(
              widget.destinationText,
            )).map((place) => LatLng(place.lat, place.lon)).firstOrNull;
      if (!mounted) return;
      setState(() {
        _origin = from;
        _destination = to;
        if (_origin == null || _destination == null) {
          _note = 'Could not find this route on the map.';
        }
      });
      await _loadRoute();
      _fitMap();
    } catch (_) {
      if (mounted) {
        setState(() => _note = 'Place search is unavailable right now.');
      }
    }
  }

  /// Real driving route from a public OSRM server (open source, no key).
  /// Two OSM-hosted routers are tried; if neither answers there is simply
  /// no route line - a straight line would pretend the road goes through
  /// buildings, which is exactly what this screen must not show.
  Future<void> _loadRoute() async {
    final o = _origin;
    final d = _destination;
    if (o == null || d == null) return;
    final path =
        '/route/v1/driving/${o.longitude},${o.latitude};${d.longitude},${d.latitude}';
    for (final host in [
      'router.project-osrm.org',
      'routing.openstreetmap.de',
    ]) {
      try {
        final uri = Uri.https(host, path, {
          'overview': 'full',
          'geometries': 'geojson',
        });
        final res = await http.get(uri).timeout(const Duration(seconds: 10));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final routes = data['routes'] as List?;
          if (routes != null && routes.isNotEmpty) {
            final geometry = (routes.first as Map)['geometry'] as Map;
            final coords = geometry['coordinates'] as List;
            if (!mounted) return;
            setState(
              () => _route = coords
                  .map(
                    (c) => LatLng(
                      ((c as List)[1] as num).toDouble(),
                      (c[0] as num).toDouble(),
                    ),
                  )
                  .toList(),
            );
            return;
          }
        }
      } catch (_) {
        // Try the next router.
      }
    }
    if (mounted) {
      setState(() {
        _route = [];
        _note = 'Driving route unavailable right now.';
      });
    }
  }

  bool _fittedParticipants = false;

  void _fitMap() {
    final points = <LatLng>[
      if (_origin != null) _origin!,
      if (_destination != null) _destination!,
      // Once someone shares a position, their marker and trail are part of
      // the picture too - otherwise "You" can sit off-screen.
      if (_fittedParticipants) ...[
        if (_me != null) _me!,
        for (final other in _others.values) LatLng(other.lat, other.lng),
        for (final other in _others.values)
          for (final point in other.trail) LatLng(point.lat, point.lng),
        for (final point in _myTrail) LatLng(point.lat, point.lng),
      ],
    ];
    if (points.length < 2) return;
    final lats = points.map((p) => p.latitude).toList();
    final lngs = points.map((p) => p.longitude).toList();
    final center = LatLng(
      (lats.reduce(min) + lats.reduce(max)) / 2,
      (lngs.reduce(min) + lngs.reduce(max)) / 2,
    );
    final span = max(
      lats.reduce(max) - lats.reduce(min),
      lngs.reduce(max) - lngs.reduce(min),
    );
    final zoom = span <= 0
        ? 14.0
        : (log(360 / span) / ln2 - 1).clamp(4.0, 15.0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        _map.move(center, zoom);
      } catch (_) {
        // The map may not be laid out yet; the initial view still works.
      }
    });
  }

  Future<void> _sharePosition() async {
    if (_locating) return;
    _locating = true;
    try {
      final pos = await currentPosition();
      if (pos == null) {
        if (mounted) {
          setState(
            () => _note =
                'Location unavailable right now — your position is not shown.',
          );
        }
        return;
      }
      if (!mounted) return;
      setState(() => _me = LatLng(pos.latitude, pos.longitude));
      await ref
          .read(extrasRepoProvider)
          .updateTracking(
            rideStatusId: widget.rideStatusId,
            lat: pos.latitude,
            lng: pos.longitude,
          );
    } catch (_) {
      // Tracking is best effort; the route is still shown.
    } finally {
      _locating = false;
    }
  }

  Future<void> _refreshOthers() async {
    try {
      final list = await ref
          .read(extrasRepoProvider)
          .getTracking(widget.rideStatusId);
      final myId = ref.read(authProvider)?.id;
      if (!mounted) return;
      TrackedPosition? mine;
      for (final position in list) {
        if (position.userId == myId) mine = position;
      }
      setState(() {
        _myTrail = mine?.trail ?? const [];
        if (mine != null && _me == null) {
          _me = LatLng(mine.lat, mine.lng);
        }
        _others
          ..clear()
          ..addEntries(
            list
                .where((t) => t.userId != myId)
                .map((t) => MapEntry(t.userId, t)),
          );
      });
      if (!_fittedParticipants && (_others.isNotEmpty || _myTrail.isNotEmpty)) {
        _fittedParticipants = true;
        _fitMap();
      }
    } catch (_) {
      // Offline: keep the last known positions.
    }
  }

  /// Compact map label above a participant marker.
  Widget _personMarker(String name, IconData icon, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 140),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(999),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
          ),
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
          ),
        ),
        Icon(icon, color: color, size: 34),
      ],
    );
  }

  static String _ago(DateTime at) {
    final diff = DateTime.now().difference(at);
    if (diff.inSeconds < 15) return 'just now';
    if (diff.inMinutes < 1) return '${diff.inSeconds}s ago';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    final sharing = _others.values.toList();
    final markers = <Marker>[
      if (_origin != null)
        Marker(
          point: _origin!,
          width: 40,
          height: 40,
          child: const Icon(
            CupertinoIcons.circle_fill,
            color: Colors.green,
            size: 32,
          ),
        ),
      if (_destination != null)
        Marker(
          point: _destination!,
          width: 40,
          height: 40,
          child: const Icon(
            CupertinoIcons.location_fill,
            color: Colors.red,
            size: 36,
          ),
        ),
      if (_me != null)
        Marker(
          point: _me!,
          width: 140,
          height: 74,
          alignment: Alignment.bottomCenter,
          child: _personMarker('You', CupertinoIcons.location_fill, Colors.blue),
        ),
      for (final other in _others.values)
        Marker(
          point: LatLng(other.lat, other.lng),
          width: 150,
          height: 74,
          alignment: Alignment.bottomCenter,
          child: _personMarker(
            other.name,
            CupertinoIcons.car_fill,
            Colors.orange,
          ),
        ),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Live map')),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: const LatLng(30.3753, 69.3451),
              initialZoom: 5.5,
              cameraConstraint: pakistanCameraConstraint,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.haider.co_ride',
              ),
              if (_route.isNotEmpty)
                PolylineLayer(
                  polylines: [
                    Polyline(points: _route, strokeWidth: 4, color: p.primary),
                  ],
                ),
              // Live breadcrumb trails (blue = you, orange = the other
              // party), like the moving path in inDrive/Uber.
              if (_myTrail.length > 1 ||
                  _others.values.any((other) => other.trail.length > 1))
                PolylineLayer(
                  polylines: [
                    if (_myTrail.length > 1)
                      Polyline(
                        points: _myTrail
                            .map((point) => LatLng(point.lat, point.lng))
                            .toList(),
                        strokeWidth: 5,
                        color: Colors.blueAccent,
                        borderStrokeWidth: 1.5,
                        borderColor: Colors.white70,
                      ),
                    for (final other in _others.values)
                      if (other.trail.length > 1)
                        Polyline(
                          points: other.trail
                              .map((point) => LatLng(point.lat, point.lng))
                              .toList(),
                          strokeWidth: 5,
                          color: Colors.orange,
                          borderStrokeWidth: 1.5,
                          borderColor: Colors.white70,
                        ),
                  ],
                ),
              MarkerLayer(markers: markers),
            ],
          ),
          Positioned(
            left: HaiderSpacing.s16,
            right: HaiderSpacing.s16,
            bottom: HaiderSpacing.s16,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${widget.originText} → ${widget.destinationText}',
                      style: HaiderText.body,
                    ),
                    const SizedBox(height: HaiderSpacing.s4),
                    if (sharing.isEmpty)
                      Text(
                        _note ??
                            (_me == null
                                ? 'Waiting for your location…'
                                : 'Waiting for the other person to share their live location…'),
                        style: HaiderText.small.copyWith(color: p.inkMuted),
                      )
                    else ...[
                      for (final other in sharing)
                        Padding(
                          padding: const EdgeInsets.only(top: HaiderSpacing.s4),
                          child: Row(
                            children: [
                              const Icon(
                                CupertinoIcons.circle,
                                size: 10,
                                color: Colors.orange,
                              ),
                              const SizedBox(width: HaiderSpacing.s8),
                              Expanded(
                                child: Text(
                                  '${other.name} · live ${_ago(other.updatedAt)}',
                                  style: HaiderText.small.copyWith(
                                    color: p.ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (_me != null)
                        Padding(
                          padding: const EdgeInsets.only(top: HaiderSpacing.s4),
                          child: Row(
                            children: [
                              const Icon(
                                CupertinoIcons.circle,
                                size: 10,
                                color: Colors.blue,
                              ),
                              const SizedBox(width: HaiderSpacing.s8),
                              Expanded(
                                child: Text(
                                  'You · sharing live position',
                                  style: HaiderText.small.copyWith(
                                    color: p.inkMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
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
