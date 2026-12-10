import 'package:maplibre_gl/maplibre_gl.dart';

/// Un resultado de búsqueda de dirección/lugar.
class PlaceSuggestion {
  const PlaceSuggestion({required this.name, required this.location});

  final String name;
  final LatLng location;
}
