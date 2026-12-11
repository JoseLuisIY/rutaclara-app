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

  /// Las vías por las que más se avanza en esta ruta, de mayor a menor
  /// tramo recorrido (ej. "Av. Néstor Gambetta", "Cartagena"), para
  /// mostrar un resumen corto tipo "Por X, Y" como hace Waze.
  List<String> get mainRoadNames {
    final lengthByName = <String, double>{};
    for (final maneuver in maneuvers) {
      if (maneuver.streetNames.isEmpty) continue;
      final name = maneuver.streetNames.first;
      lengthByName[name] = (lengthByName[name] ?? 0) + maneuver.lengthKm;
    }
    final sorted = lengthByName.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [for (final entry in sorted.take(2)) entry.key];
  }
}
