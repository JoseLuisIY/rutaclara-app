import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

/// Busca el límite de velocidad de la vía más cercana a un punto GPS,
/// usando el mismo servidor público de Valhalla que ya usamos para rutas
/// (gratis, sin API key). El dato viene del tag `maxspeed` de
/// OpenStreetMap: si la vía no lo tiene registrado, Valhalla devuelve 0 y
/// lo tratamos como "desconocido" — es el riesgo de datos incompletos en
/// Perú ya anotado en CLAUDE.md.
class SpeedLimitService {
  static const _baseUrl = 'https://valhalla1.openstreetmap.de/locate';

  Future<int?> getSpeedLimitKmh(LatLng point) async {
    final response = await http
        .post(
          Uri.parse(_baseUrl),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'locations': [
              {'lat': point.latitude, 'lon': point.longitude},
            ],
            'costing': 'auto',
            'verbose': true,
          }),
        )
        .timeout(const Duration(seconds: 6));

    if (response.statusCode != 200) return null;

    final locations = jsonDecode(response.body) as List;
    if (locations.isEmpty) return null;

    final edges = (locations.first as Map<String, dynamic>)['edges'] as List?;
    if (edges == null || edges.isEmpty) return null;

    final edgeInfo =
        (edges.first as Map<String, dynamic>)['edge_info']
            as Map<String, dynamic>?;
    final speedLimit = edgeInfo?['speed_limit'] as int?;
    return (speedLimit == null || speedLimit == 0) ? null : speedLimit;
  }
}
