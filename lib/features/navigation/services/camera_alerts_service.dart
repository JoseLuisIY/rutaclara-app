import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

import '../models/camera_alert.dart';

/// Busca radares de velocidad, cámaras de semáforo y peajes cerca de un
/// punto, usando Overpass (el buscador de datos de OpenStreetMap, gratis
/// y sin API key). Igual que con los carriles y límites de velocidad,
/// este dato depende de que la comunidad de OSM lo haya registrado — en
/// Perú puede estar incompleto o no existir en algunas vías (ver
/// CLAUDE.md, sección de riesgos).
///
/// Nota: no existe una forma gratis (ni de pago razonable) de detectar
/// "cámaras que te multan por pisar la línea del carril" — eso requeriría
/// visión por computadora en tiempo real sobre la cámara del celular, una
/// función totalmente distinta a leer datos de un mapa. No está en el
/// alcance de esta función.
class CameraAlertsService {
  static const _baseUrl = 'https://overpass-api.de/api/interpreter';

  /// ~1.5 km en grados de latitud/longitud, suficiente radio de búsqueda
  /// sin pedirle demasiado al servidor público y gratuito.
  static const _searchRadiusDegrees = 0.014;

  Future<List<CameraAlert>> nearby(LatLng center) async {
    final south = center.latitude - _searchRadiusDegrees;
    final north = center.latitude + _searchRadiusDegrees;
    final west = center.longitude - _searchRadiusDegrees;
    final east = center.longitude + _searchRadiusDegrees;
    final bbox = '$south,$west,$north,$east';

    final query =
        '[out:json][timeout:15];'
        '('
        'node["highway"="speed_camera"]($bbox);'
        'node["enforcement"="traffic_signals"]($bbox);'
        'node["barrier"="toll_booth"]($bbox);'
        'way["barrier"="toll_booth"]($bbox);'
        ');'
        'out center;';

    final response = await http
        .post(Uri.parse(_baseUrl), body: {'data': query})
        .timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) return const [];

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final elements = data['elements'] as List? ?? const [];

    return elements
        .map((raw) {
          final element = raw as Map<String, dynamic>;
          final tags =
              element['tags'] as Map<String, dynamic>? ?? const {};

          final lat =
              element['lat'] ?? (element['center'] as Map?)?['lat'];
          final lon =
              element['lon'] ?? (element['center'] as Map?)?['lon'];
          if (lat == null || lon == null) return null;

          final CameraAlertType type;
          if (tags['barrier'] == 'toll_booth') {
            type = CameraAlertType.toll;
          } else if (tags['enforcement'] == 'traffic_signals') {
            type = CameraAlertType.trafficLightCamera;
          } else {
            type = CameraAlertType.speedCamera;
          }

          return CameraAlert(
            type: type,
            location: LatLng((lat as num).toDouble(), (lon as num).toDouble()),
            name: tags['name'] as String?,
          );
        })
        .whereType<CameraAlert>()
        .toList();
  }
}
