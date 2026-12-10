import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/route_result.dart';

/// Resultado de ubicar al usuario dentro de una ruta en curso.
class RouteProgress {
  const RouteProgress({
    required this.distanceToRouteMeters,
    required this.nearestPointIndex,
    required this.currentManeuverIndex,
    required this.distanceToManeuverMeters,
    required this.bearingToNextPoint,
  });

  /// Qué tan lejos está el usuario de la línea de la ruta (para saber si
  /// se salió y hay que recalcular).
  final double distanceToRouteMeters;
  final int nearestPointIndex;
  final int currentManeuverIndex;
  final double distanceToManeuverMeters;
  final double bearingToNextPoint;
}

/// Calcula en qué parte de la ruta va el usuario, comparando su posición
/// GPS contra los puntos de la ruta ya trazada. Todo en el teléfono, sin
/// llamadas de red adicionales (el cálculo de ruta ya nos dio los puntos).
class RouteProgressTracker {
  RouteProgressTracker(this.route) : _cumulativeMeters = _buildCumulative(route.points);

  final RouteResult route;
  final List<double> _cumulativeMeters;

  static List<double> _buildCumulative(List<LatLng> points) {
    final cumulative = List<double>.filled(points.length, 0);
    for (var i = 1; i < points.length; i++) {
      final segment = Geolocator.distanceBetween(
        points[i - 1].latitude,
        points[i - 1].longitude,
        points[i].latitude,
        points[i].longitude,
      );
      cumulative[i] = cumulative[i - 1] + segment;
    }
    return cumulative;
  }

  RouteProgress locate(LatLng current) {
    final points = route.points;
    var bestIndex = 0;
    var bestDistance = double.infinity;
    for (var i = 0; i < points.length; i++) {
      final distance = Geolocator.distanceBetween(
        current.latitude,
        current.longitude,
        points[i].latitude,
        points[i].longitude,
      );
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = i;
      }
    }

    final maneuvers = route.maneuvers;
    var maneuverIndex = 0;
    for (var i = 0; i < maneuvers.length; i++) {
      if (maneuvers[i].beginShapeIndex > bestIndex) {
        maneuverIndex = i;
        break;
      }
      maneuverIndex = i;
    }

    double distanceToManeuver = 0;
    if (maneuvers.isNotEmpty) {
      final targetIndex = maneuvers[maneuverIndex].beginShapeIndex
          .clamp(0, points.length - 1);
      distanceToManeuver =
          _cumulativeMeters[targetIndex] - _cumulativeMeters[bestIndex];
      if (distanceToManeuver < 0) distanceToManeuver = 0;
    }

    final aheadIndex = (bestIndex + 1 < points.length) ? bestIndex + 1 : bestIndex;
    final bearing = Geolocator.bearingBetween(
      current.latitude,
      current.longitude,
      points[aheadIndex].latitude,
      points[aheadIndex].longitude,
    );

    return RouteProgress(
      distanceToRouteMeters: bestDistance,
      nearestPointIndex: bestIndex,
      currentManeuverIndex: maneuverIndex,
      distanceToManeuverMeters: distanceToManeuver,
      bearingToNextPoint: bearing,
    );
  }
}
