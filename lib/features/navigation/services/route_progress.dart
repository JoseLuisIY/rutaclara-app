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

  /// Cuántos puntos hacia atrás/adelante del último encontrado se revisan
  /// primero, antes de buscar en toda la ruta. Mientras se avanza por la
  /// ruta normalmente, con esto alcanza de sobra y evita recorrer rutas
  /// largas completas en cada posición nueva del GPS.
  static const _searchWindowBehind = 20;
  static const _searchWindowAhead = 200;

  /// Si ni buscando en esa ventana se encuentra un punto razonablemente
  /// cerca, probablemente el usuario saltó de posición (recién empezó a
  /// navegar, o el GPS tuvo un salto raro): ahí sí se revisa toda la ruta.
  static const _windowMissThresholdMeters = 150.0;

  final RouteResult route;
  final List<double> _cumulativeMeters;
  int _lastIndex = 0;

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

  double _distanceToPoint(LatLng current, int index) {
    final point = route.points[index];
    return Geolocator.distanceBetween(
      current.latitude,
      current.longitude,
      point.latitude,
      point.longitude,
    );
  }

  (int, double) _nearestIndexInRange(LatLng current, int start, int end) {
    var bestIndex = start;
    var bestDistance = double.infinity;
    for (var i = start; i <= end; i++) {
      final distance = _distanceToPoint(current, i);
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = i;
      }
    }
    return (bestIndex, bestDistance);
  }

  RouteProgress locate(LatLng current) {
    final points = route.points;
    final windowStart = (_lastIndex - _searchWindowBehind).clamp(
      0,
      points.length - 1,
    );
    final windowEnd = (_lastIndex + _searchWindowAhead).clamp(
      0,
      points.length - 1,
    );

    var (bestIndex, bestDistance) = _nearestIndexInRange(
      current,
      windowStart,
      windowEnd,
    );

    if (bestDistance > _windowMissThresholdMeters) {
      (bestIndex, bestDistance) = _nearestIndexInRange(
        current,
        0,
        points.length - 1,
      );
    }
    _lastIndex = bestIndex;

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
