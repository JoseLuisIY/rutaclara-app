import 'dart:convert';

import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/place_suggestion.dart';

/// Guarda Casa, Trabajo y el historial de búsquedas en el propio
/// celular (sin servidor, sin costo), usando `shared_preferences`.
class FavoritesService {
  static const _homeKey = 'favorite_home';
  static const _workKey = 'favorite_work';
  static const _universityKey = 'favorite_university';
  static const _recentsKey = 'recent_searches';
  static const _maxRecents = 8;

  Future<PlaceSuggestion?> getHome() => _read(_homeKey);
  Future<PlaceSuggestion?> getWork() => _read(_workKey);
  Future<PlaceSuggestion?> getUniversity() => _read(_universityKey);

  Future<void> setHome(PlaceSuggestion place) => _write(_homeKey, place);
  Future<void> setWork(PlaceSuggestion place) => _write(_workKey, place);
  Future<void> setUniversity(PlaceSuggestion place) =>
      _write(_universityKey, place);

  Future<List<PlaceSuggestion>> getRecents() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_recentsKey) ?? const [];
    return raw.map(_decode).toList();
  }

  /// Agrega una búsqueda al historial, sin duplicarla, la más reciente
  /// primero.
  Future<List<PlaceSuggestion>> addRecent(PlaceSuggestion place) async {
    final prefs = await SharedPreferences.getInstance();
    final current = await getRecents();

    final updated = [
      place,
      ...current.where((p) => p.name != place.name),
    ].take(_maxRecents).toList();

    await prefs.setStringList(
      _recentsKey,
      updated.map(_encode).toList(),
    );
    return updated;
  }

  Future<PlaceSuggestion?> _read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    return raw == null ? null : _decode(raw);
  }

  Future<void> _write(String key, PlaceSuggestion place) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, _encode(place));
  }

  String _encode(PlaceSuggestion place) => jsonEncode({
    'name': place.name,
    'lat': place.location.latitude,
    'lon': place.location.longitude,
  });

  PlaceSuggestion _decode(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return PlaceSuggestion(
      name: map['name'] as String,
      location: LatLng(
        (map['lat'] as num).toDouble(),
        (map['lon'] as num).toDouble(),
      ),
    );
  }
}
