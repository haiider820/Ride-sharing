import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// CO-Ride only serves rides inside Pakistan (including AJK and
/// Gilgit-Baltistan). Every map is clamped to this box and positions
/// outside it are ignored, so the map can never drift to another country.
const pakistanSouthWest = LatLng(23.35, 60.50);
const pakistanNorthEast = LatLng(37.15, 77.90);
const pakistanCenter = LatLng(30.3753, 69.3451);

final pakistanBounds = LatLngBounds(pakistanSouthWest, pakistanNorthEast);

/// Camera restriction for every in-app OpenStreetMap view.
final pakistanCameraConstraint = CameraConstraint.contain(
  bounds: pakistanBounds,
);

bool inPakistan(LatLng point) =>
    point.latitude >= pakistanSouthWest.latitude &&
    point.latitude <= pakistanNorthEast.latitude &&
    point.longitude >= pakistanSouthWest.longitude &&
    point.longitude <= pakistanNorthEast.longitude;
