import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

import '../models/place_suggestion.dart';
import '../models/poi_category.dart';

/// Busca lugares cercanos por categoría (grifo, comida, farmacia, cajero,
/// parqueo) usando Overpass (datos de OpenStreetMap), igual que los
/// radares/peajes de [CameraAlertsService] — gratis y sin API key. Al ser
/// por categoría y no por nombre, no sirve el buscador de Nominatim (ese
/// busca texto, no "lo más cercano de este tipo").
class PoiSearchService {
  static const _baseUrl = 'https://overpass-api.de/api/interpreter';

  /// ~5 km en grados de latitud/longitud: un grifo o farmacia puede estar
  /// más lejos que un radar, así que el radio es mayor que el de
  /// [CameraAlertsService].
  static const _searchRadiusDegrees = 0.045;

  Future<List<PlaceSuggestion>> nearby(LatLng center, PoiCategory category) async {
    final south = center.latitude - _searchRadiusDegrees;
    final north = center.latitude + _searchRadiusDegrees;
    final west = center.longitude - _searchRadiusDegrees;
    final east = center.longitude + _searchRadiusDegrees;
    final bbox = '$south,$west,$north,$east';
    final filter = category.overpassFilter;

    final query =
        '[out:json][timeout:15];'
        '('
        'node[$filter]($bbox);'
        'way[$filter]($bbox);'
        ');'
        'out center;';

    final response = await http
        .post(Uri.parse(_baseUrl), body: {'data': query})
        .timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) {
      throw Exception('Overpass respondió ${response.statusCode}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final elements = data['elements'] as List? ?? const [];

    final results = elements
        .map((raw) {
          final element = raw as Map<String, dynamic>;
          final tags = element['tags'] as Map<String, dynamic>? ?? const {};
          final lat = element['lat'] ?? (element['center'] as Map?)?['lat'];
          final lon = element['lon'] ?? (element['center'] as Map?)?['lon'];
          if (lat == null || lon == null) return null;

          return PlaceSuggestion(
            name: (tags['name'] as String?) ?? category.label,
            location: LatLng((lat as num).toDouble(), (lon as num).toDouble()),
          );
        })
        .whereType<PlaceSuggestion>()
        .toList();

    results.sort((a, b) {
      final distanceA = Geolocator.distanceBetween(
        center.latitude,
        center.longitude,
        a.location.latitude,
        a.location.longitude,
      );
      final distanceB = Geolocator.distanceBetween(
        center.latitude,
        center.longitude,
        b.location.latitude,
        b.location.longitude,
      );
      return distanceA.compareTo(distanceB);
    });

    return results.take(15).toList();
  }
}
