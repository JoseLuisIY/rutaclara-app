import 'package:maplibre_gl/maplibre_gl.dart';

/// Una ruta calculada entre dos puntos.
class RouteResult {
  const RouteResult({
    required this.points,
    required this.distanceKm,
    required this.duration,
  });

  final List<LatLng> points;
  final double distanceKm;
  final Duration duration;
}
