import 'package:maplibre_gl/maplibre_gl.dart';

import 'maneuver_step.dart';

/// Una ruta calculada entre dos puntos.
class RouteResult {
  const RouteResult({
    required this.points,
    required this.distanceKm,
    required this.duration,
    this.maneuvers = const [],
  });

  final List<LatLng> points;
  final double distanceKm;
  final Duration duration;
  final List<ManeuverStep> maneuvers;
}
