import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/lane_guide.dart';
import '../models/maneuver_step.dart';
import '../models/route_result.dart';
import 'polyline_codec.dart';

/// Calcula rutas usando el servidor público de demostración de Valhalla
/// (proyecto FOSSGIS, gratis, sin API key). Valhalla fue elegido sobre
/// OSRM/GraphHopper porque es el único de los tres que da guía de carril a
/// partir de los tags `turn:lanes` de OpenStreetMap (lo necesitaremos en la
/// Fase 2). Si el servidor público se vuelve lento o inestable, se puede
/// autohospedar uno propio: sigue siendo gratis, solo requiere un servidor.
class RoutingService {
  static const _baseUrl = 'https://valhalla1.openstreetmap.de/route';

  /// Pide hasta 2 rutas alternativas además de la principal (la más
  /// rápida), y devuelve la lista ordenada de más rápida a más lenta.
  /// [excludeLocations] son puntos a evitar (vías cerradas reportadas por
  /// la comunidad): Valhalla los ubica en la vía más cercana y la excluye
  /// del cálculo. [waypoints] son paradas intermedias, en el orden en que
  /// se visitan: Valhalla no da rutas alternativas cuando hay paradas (solo
  /// sirven para una ruta de 2 puntos), así que con paradas siempre se
  /// devuelve una sola ruta.
  Future<List<RouteResult>> getRoutes(
    LatLng origin,
    LatLng destination, {
    List<LatLng> waypoints = const [],
    List<LatLng> excludeLocations = const [],
  }) async {
    final body = jsonEncode({
      'locations': [
        {'lat': origin.latitude, 'lon': origin.longitude},
        for (final stop in waypoints) {'lat': stop.latitude, 'lon': stop.longitude},
        {'lat': destination.latitude, 'lon': destination.longitude},
      ],
      'costing': 'auto',
      'units': 'kilometers',
      if (waypoints.isEmpty) 'alternates': 2,
      'language': 'es-ES',
      'turn_lanes': true,
      if (excludeLocations.isNotEmpty)
        'exclude_locations': [
          for (final p in excludeLocations) {'lat': p.latitude, 'lon': p.longitude},
        ],
    });

    final response = await http
        .post(
          Uri.parse(_baseUrl),
          headers: {'Content-Type': 'application/json'},
          body: body,
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      throw Exception('Valhalla respondió ${response.statusCode}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final trips = <Map<String, dynamic>>[
      data['trip'] as Map<String, dynamic>,
      for (final alt in (data['alternates'] as List? ?? const []))
        (alt as Map<String, dynamic>)['trip'] as Map<String, dynamic>,
    ];

    final routes = trips.map(_toRouteResult).toList()
      ..sort((a, b) => a.duration.compareTo(b.duration));
    return routes;
  }

  /// Con paradas intermedias, Valhalla devuelve un "leg" (tramo) separado
  /// por cada par de puntos consecutivos (origen→parada1, parada1→parada2,
  /// etc.). Aquí se unen todos en una sola lista de puntos y maniobras,
  /// para que el resto de la app (navegación, guía de carriles) siga
  /// funcionando igual que con una ruta de un solo tramo.
  RouteResult _toRouteResult(Map<String, dynamic> trip) {
    final legs = (trip['legs'] as List).cast<Map<String, dynamic>>();
    final summary = trip['summary'] as Map<String, dynamic>;

    final points = <LatLng>[];
    final maneuvers = <ManeuverStep>[];

    for (final leg in legs) {
      // El primer punto de cada tramo (salvo el primero) repite el
      // último punto del tramo anterior (el punto de la parada): se
      // descarta para no duplicarlo, y el índice de sus maniobras se
      // corrige para apuntar a la lista ya unida.
      final offset = points.isEmpty ? 0 : points.length - 1;
      final legPoints = decodePolyline(leg['shape'] as String);
      points.addAll(points.isEmpty ? legPoints : legPoints.skip(1));

      for (final m in (leg['maneuvers'] as List? ?? const [])) {
        final maneuver = m as Map<String, dynamic>;
        maneuvers.add(
          ManeuverStep(
            instruction: maneuver['instruction'] as String,
            beginShapeIndex: (maneuver['begin_shape_index'] as int) + offset,
            type: maneuver['type'] as int,
            streetNames: [
              for (final name in (maneuver['street_names'] as List? ?? const []))
                name as String,
            ],
            lengthKm: (maneuver['length'] as num? ?? 0).toDouble(),
            lanes: [
              for (final l in (maneuver['lanes'] as List? ?? const []))
                LaneGuide(
                  directions: (l as Map<String, dynamic>)['directions'] as int,
                  valid: l['valid'] as int?,
                  active: l['active'] as int?,
                ),
            ],
          ),
        );
      }
    }

    return RouteResult(
      points: points,
      distanceKm: (summary['length'] as num).toDouble(),
      duration: Duration(seconds: (summary['time'] as num).round()),
      maneuvers: maneuvers,
    );
  }
}
