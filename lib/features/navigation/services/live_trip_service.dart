import 'dart:convert';

import 'package:http/http.dart' as http;

import 'supabase_config.dart';

/// Guarda la posición actual en Supabase mientras se comparte un viaje en
/// vivo ("Compartir viaje en vivo" durante la navegación), para que quien
/// recibe el link vea el punto moverse en un mapa en su navegador, sin
/// tener que instalar la app.
///
/// Por privacidad, nadie puede leer ni escribir la tabla `live_trips`
/// directamente (ni con la "anon key" pública, que va en el código igual
/// que la de `reports`): solo se puede entrar o actualizar la posición a
/// través de dos funciones de Supabase que exigen el código del viaje
/// (un id al azar, imposible de adivinar). Así, aunque alguien tenga la
/// misma llave pública que usa esta app, no puede listar la ubicación en
/// vivo de otras personas — solo puede ver el viaje cuyo id ya tiene (el
/// del link que le compartieron). Ver CLAUDE.md, sección de Supabase,
/// para el SQL de esas funciones.
class LiveTripService {
  bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  Map<String, String> get _headers => {
    'apikey': supabaseAnonKey,
    'Authorization': 'Bearer $supabaseAnonKey',
    'Content-Type': 'application/json',
  };

  /// Crea (si [tripId] es null) o actualiza la posición de un viaje
  /// compartido. Devuelve el id del viaje (nuevo, o el mismo que se pasó),
  /// o null si Supabase no está configurado todavía.
  Future<String?> publishPosition({
    required String? tripId,
    required double lat,
    required double lon,
    required String destinationName,
  }) async {
    if (!isConfigured) return null;

    final response = await http
        .post(
          Uri.parse('$supabaseUrl/rest/v1/rpc/start_or_update_live_trip'),
          headers: _headers,
          body: jsonEncode({
            'trip_id': tripId,
            'trip_lat': lat,
            'trip_lon': lon,
            'trip_destination': destinationName,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 300) {
      throw Exception('Supabase respondió ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    return decoded is String ? decoded : decoded?.toString();
  }
}
