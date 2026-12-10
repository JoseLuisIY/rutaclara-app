import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/community_report.dart';
import 'supabase_config.dart';

/// Guarda y lee los reportes de la comunidad (estilo Waze) usando Supabase
/// (Postgres gratis con API REST automática). No usa el SDK de Supabase
/// para mantener el proyecto liviano: son solo pedidos HTTP normales,
/// iguales a los que ya usamos para Nominatim/Valhalla/Overpass.
class ReportsService {
  static const _table = 'reports';

  bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  Map<String, String> get _headers => {
    'apikey': supabaseAnonKey,
    'Authorization': 'Bearer $supabaseAnonKey',
    'Content-Type': 'application/json',
  };

  /// Envía un nuevo reporte. No hace nada si todavía no se configuró
  /// Supabase (ver `supabase_config.dart`).
  Future<void> create(ReportType type, LatLng location) async {
    if (!isConfigured) return;

    final response = await http
        .post(
          Uri.parse('$supabaseUrl/rest/v1/$_table'),
          headers: _headers,
          body: jsonEncode({
            'type': type.apiValue,
            'lat': location.latitude,
            'lon': location.longitude,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 300) {
      throw Exception('Supabase respondió ${response.statusCode}');
    }
  }

  /// Reportes vigentes dentro de un cuadrado de ~[radiusDegrees] alrededor
  /// de [center] (igual de simple que el filtro que ya usamos para
  /// radares/peajes con Overpass).
  Future<List<CommunityReport>> nearby(
    LatLng center, {
    double radiusDegrees = 0.03,
  }) async {
    if (!isConfigured) return const [];

    final minLat = center.latitude - radiusDegrees;
    final maxLat = center.latitude + radiusDegrees;
    final minLon = center.longitude - radiusDegrees;
    final maxLon = center.longitude + radiusDegrees;

    final uri = Uri.parse('$supabaseUrl/rest/v1/$_table').replace(
      queryParameters: {
        'select': 'id,type,lat,lon,confirmations',
        'lat': 'gte.$minLat',
        'and': '(lat.lte.$maxLat,lon.gte.$minLon,lon.lte.$maxLon,expires_at.gte.${DateTime.now().toUtc().toIso8601String()})',
      },
    );

    final response = await http.get(uri, headers: _headers).timeout(
      const Duration(seconds: 10),
    );

    if (response.statusCode != 200) {
      throw Exception('Supabase respondió ${response.statusCode}');
    }

    final data = jsonDecode(response.body) as List;
    return data
        .map((e) => CommunityReport.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Confirma que un reporte sigue vigente (botón "sigue ahí").
  Future<void> confirm(String reportId) async {
    if (!isConfigured) return;
    final response = await http
        .post(
          Uri.parse('$supabaseUrl/rest/v1/rpc/confirm_report'),
          headers: _headers,
          body: jsonEncode({'report_id': reportId}),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 300) {
      throw Exception('Supabase respondió ${response.statusCode}');
    }
  }
}
