import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';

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

  Future<RouteResult> getRoute(LatLng origin, LatLng destination) async {
    final body = jsonEncode({
      'locations': [
        {'lat': origin.latitude, 'lon': origin.longitude},
        {'lat': destination.latitude, 'lon': destination.longitude},
      ],
      'costing': 'auto',
      'units': 'kilometers',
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
    final trip = data['trip'] as Map<String, dynamic>;
    final leg = (trip['legs'] as List).first as Map<String, dynamic>;
    final summary = trip['summary'] as Map<String, dynamic>;

    return RouteResult(
      points: decodePolyline(leg['shape'] as String),
      distanceKm: (summary['length'] as num).toDouble(),
      duration: Duration(seconds: (summary['time'] as num).round()),
    );
  }
}
