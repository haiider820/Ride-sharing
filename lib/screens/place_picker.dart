import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:haider_ui/haider_ui.dart';
import 'package:latlong2/latlong.dart';

import '../core/geo_bounds.dart';
import '../core/location.dart';
import '../models/models.dart';
import '../providers.dart';
import '../widgets/pill.dart';

/// Full-screen OpenStreetMap picker.
///
/// The user can search a place, pan the map and confirm the centre pin, or
/// tap the map to move the pin. The confirmed point is reverse-geocoded
/// through OpenStreetMap (Nominatim) so the form gets a readable name plus
/// exact coordinates. No Google Maps anywhere.
class PlacePickerScreen extends ConsumerStatefulWidget {
  const PlacePickerScreen({
    super.key,
    required this.title,
    this.initial,
    this.fallbackCenter,
  });

  final String title;

  /// A place to start with (for example the value already in the field).
  final GeoPlace? initial;

  /// Bias the map here when there is no [initial] point (for example the
  /// confirmed "From" point when picking the destination).
  final LatLng? fallbackCenter;

  @override
  ConsumerState<PlacePickerScreen> createState() => _PlacePickerScreenState();
}

class _PlacePickerScreenState extends ConsumerState<PlacePickerScreen> {
  late final MapController _map;
  final _search = TextEditingController();

  LatLng _center = const LatLng(30.3753, 69.3451);
  late final ValueNotifier<LatLng> _centreNotifier;
  GeoPlace? _selected;
  List<GeoPlace> _results = const [];
  bool _searching = false;
  bool _confirming = false;
  bool _locating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _map = MapController();
    final initial = widget.initial;
    if (initial != null && initial.lat != 0 && initial.lon != 0) {
      final point = LatLng(initial.lat, initial.lon);
      _center = inPakistan(point) ? point : pakistanCenter;
      _selected = initial.name.isEmpty ? null : initial;
    } else if (widget.fallbackCenter != null &&
        inPakistan(widget.fallbackCenter!)) {
      _center = widget.fallbackCenter!;
    }
    _centreNotifier = ValueNotifier<LatLng>(_center);
  }

  @override
  void dispose() {
    _search.dispose();
    _centreNotifier.dispose();
    _map.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final query = _search.text.trim();
    if (query.length < 2) {
      setState(() => _error = 'Type at least 2 characters to search.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final found = await ref.read(extrasRepoProvider).searchPlaces(query);
      if (!mounted) return;
      // Only Pakistan: a search for "Lahore" must never suggest Lahore,
      // Pakistan's namesake elsewhere, and the map cannot leave the country.
      final local = found
          .where((place) => inPakistan(LatLng(place.lat, place.lon)))
          .toList();
      setState(() {
        _results = local;
        _searching = false;
        if (local.isEmpty) {
          _error = 'No places in Pakistan found. Try a nearby landmark.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = e.toString().replaceFirst('ApiException: ', '');
      });
    }
  }

  void _choose(GeoPlace place) {
    final chosen = GeoPlace(
      name: _shortName(place.name),
      lat: place.lat,
      lon: place.lon,
    );
    final point = LatLng(chosen.lat, chosen.lon);
    setState(() {
      _selected = chosen;
      _results = const [];
      _center = point;
      _error = null;
    });
    _centreNotifier.value = point;
    _moveMap(point, 15);
    FocusScope.of(context).unfocus();
  }

  /// Building names are long; the form fields want a short landmark + city.
  static String _shortName(String name) {
    final parts = name
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    var short = parts.take(3).join(', ');
    if (short.length > 80) {
      short = short.substring(0, 80);
      final cut = short.lastIndexOf(' ');
      if (cut > 40) short = short.substring(0, cut);
    }
    return short.isEmpty ? name : short.trim();
  }

  Future<void> _useCurrentLocation() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      final pos = await currentPosition();
      if (!mounted) return;
      if (pos == null) {
        setState(() => _error =
            'Could not get your position. Turn on GPS, or move the pin by hand.');
        return;
      }
      final point = LatLng(pos.latitude, pos.longitude);
      if (!inPakistan(point)) {
        setState(() => _error = 'Safar only covers locations inside Pakistan.');
        return;
      }
      setState(() {
        _selected = null;
        _center = point;
      });
      _centreNotifier.value = point;
      _moveMap(point, 16);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// Moving the map is cosmetic: before the map is laid out there is no
  /// camera yet, and that must never break the picker.
  void _moveMap(LatLng point, double zoom) {
    try {
      _map.move(point, zoom);
    } catch (_) {
      // The initialCenter already points there.
    }
  }

  /// Name the centre point (reverse geocode) and return it to the form.
  Future<void> _confirm() async {
    if (_confirming) return;
    // The notifier is the source of truth (the camera may not exist yet on
    // the very first frame).
    final centre = _centreNotifier.value;
    if (!inPakistan(centre)) {
      setState(() =>
          _error = 'Safar only covers locations inside Pakistan.');
      return;
    }
    setState(() {
      _confirming = true;
      _error = null;
    });

    // If the point came from a search result and the map was not moved
    // since, keep the exact name without spending another lookup.
    final selected = _selected;
    if (selected != null &&
        (selected.lat - centre.latitude).abs() < 0.0004 &&
        (selected.lon - centre.longitude).abs() < 0.0004) {
      if (mounted) Navigator.of(context).pop(selected);
      return;
    }

    GeoPlace place;
    try {
      final named = await ref.read(extrasRepoProvider).reverseGeocode(
            lat: centre.latitude,
            lon: centre.longitude,
          );
      place = named != null && named.name.trim().isNotEmpty
          ? GeoPlace(
              name: _shortName(named.name),
              lat: centre.latitude,
              lon: centre.longitude,
            )
          : GeoPlace(
              name: '${centre.latitude.toStringAsFixed(5)}, '
                  '${centre.longitude.toStringAsFixed(5)}',
              lat: centre.latitude,
              lon: centre.longitude,
            );
    } catch (_) {
      // A readable name is best effort; the coordinates always work.
      place = GeoPlace(
        name: '${centre.latitude.toStringAsFixed(5)}, '
            '${centre.longitude.toStringAsFixed(5)}',
        lat: centre.latitude,
        lon: centre.longitude,
      );
    }
    if (!mounted) return;
    Navigator.of(context).pop(place);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.haider;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _center,
              initialZoom: widget.initial != null ? 15 : 13,
              cameraConstraint: pakistanCameraConstraint,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onMapReady: () => _center = _map.camera.center,
              onPositionChanged: (camera, hasGesture) {
                _center = camera.center;
                _centreNotifier.value = camera.center;
                if (hasGesture && _selected != null) {
                  setState(() => _selected = null);
                }
              },
              onTap: (_, point) {
                setState(() {
                  _center = point;
                  _selected = null;
                });
                _centreNotifier.value = point;
                var zoom = 15.0;
                try {
                  zoom = _map.camera.zoom;
                } catch (_) {
                  // Map not laid out yet: keep the default zoom.
                }
                _moveMap(point, zoom);
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.haider.co_ride',
              ),
            ],
          ),

          // Search card over the map.
          Positioned(
            top: HaiderSpacing.s8,
            left: HaiderSpacing.s8,
            right: HaiderSpacing.s8,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(HaiderRadius.r12),
              color: Theme.of(context).colorScheme.surface,
              child: Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _search,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) => _runSearch(),
                            decoration: const InputDecoration(
                              isDense: true,
                              prefixIcon: Icon(CupertinoIcons.search),
                              hintText: 'Search a place, or tap the map',
                            ),
                          ),
                        ),
                        const SizedBox(width: HaiderSpacing.s8),
                        IconButton(
                          tooltip: 'Search',
                          onPressed: _searching ? null : _runSearch,
                          icon: _searching
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(CupertinoIcons.arrow_right),
                        ),
                      ],
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: HaiderSpacing.s4),
                      Text(
                        _error!,
                        style: HaiderText.small.copyWith(
                          color: HaiderStatus.of(
                            HaiderStatusKind.danger,
                            p,
                          ),
                        ),
                      ),
                    ],
                    if (_results.isNotEmpty) ...[
                      const SizedBox(height: HaiderSpacing.s4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _results.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1),
                          itemBuilder: (context, i) {
                            final place = _results[i];
                            return ListTile(
                              dense: true,
                              leading:
                                  const Icon(CupertinoIcons.location),
                              title: Text(
                                place.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => _choose(place),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // Centre pin: whatever is under it is what you pick.
          const IgnorePointer(
            child: Center(
              child: Padding(
                padding: EdgeInsets.only(bottom: 34),
                child: Icon(
                  CupertinoIcons.location_fill,
                  size: 46,
                  color: Colors.red,
                ),
              ),
            ),
          ),

          Positioned(
            right: HaiderSpacing.s12,
            // Above the confirmation card: the card is ~210 dp tall, and a
            // button hidden underneath it looks like the app ignores taps.
            bottom: 260,
            child: FloatingActionButton.small(
              heroTag: 'picker_location',
              tooltip: 'Go to my current location',
              onPressed: _locating ? null : _useCurrentLocation,
              child: _locating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(CupertinoIcons.location_fill),
            ),
          ),

          // Confirmation card.
          Positioned(
            left: HaiderSpacing.s12,
            right: HaiderSpacing.s12,
            bottom: HaiderSpacing.s12,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(HaiderSpacing.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Selected point',
                      style:
                          HaiderText.small.copyWith(color: p.inkMuted),
                    ),
                    const SizedBox(height: HaiderSpacing.s4),
                    ValueListenableBuilder<LatLng>(
                      valueListenable: _centreNotifier,
                      builder: (context, centre, _) => Text(
                        _selected?.name ??
                            '${centre.latitude.toStringAsFixed(5)}, '
                                '${centre.longitude.toStringAsFixed(5)}',
                        style: HaiderText.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      'Move the map to adjust the pin.',
                      style:
                          HaiderText.small.copyWith(color: p.inkMuted),
                    ),
                    const SizedBox(height: HaiderSpacing.s12),
                    Pill(
                      label: 'Use this location',
                      icon: CupertinoIcons.checkmark,
                      loading: _confirming,
                      onPressed: _confirming ? null : _confirm,
                    ),
                    const SizedBox(height: HaiderSpacing.s4),
                    Text(
                      '© OpenStreetMap contributors',
                      textAlign: TextAlign.center,
                      style: HaiderText.small.copyWith(
                        fontSize: 10,
                        color: p.inkMuted,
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
