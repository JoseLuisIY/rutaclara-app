import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/place_suggestion.dart';

/// Busca direcciones y lugares usando Nominatim (OpenStreetMap), gratis y
/// sin API key. Nominatim pide un User-Agent identificable y no admite
/// más de ~1 consulta por segundo: suficiente para desarrollo, pero si la
/// app crece habrá que auto-hospedar una instancia propia (sigue siendo
/// gratis, solo que con servidor propio) — ver CLAUDE.md, sección riesgos.
class GeocodingService {
  static const _baseUrl = 'https://nominatim.openstreetmap.org/search';
  static const _userAgent =
      'RutaClaraApp/0.1 (https://github.com/JoseLuisIY/rutaclara-app)';

  Future<List<PlaceSuggestion>> search(String query) async {
    if (query.trim().length < 3) return const [];

    final uri = Uri.parse(_baseUrl).replace(
      queryParameters: {
        'format': 'jsonv2',
        'q': query,
        'limit': '10',
        'countrycodes': 'pe',
        'accept-language': 'es',
      },
    );

    final response = await http
        .get(uri, headers: {'User-Agent': _userAgent})
        .timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) {
      throw Exception('Nominatim respondió ${response.statusCode}');
    }

    final results = jsonDecode(response.body) as List;
    return results.map((raw) {
      final item = raw as Map<String, dynamic>;
      return PlaceSuggestion(
        name: item['display_name'] as String,
        location: LatLng(
          double.parse(item['lat'] as String),
          double.parse(item['lon'] as String),
        ),
      );
    }).toList();
  }
}
