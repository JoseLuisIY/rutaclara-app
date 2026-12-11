/// Categorías de lugares cercanos que se pueden buscar directo con un
/// toque, sin escribir nada, igual que los íconos rápidos de Waze/Google
/// Maps (gasolinera, comida, farmacia, cajero, parqueo).
enum PoiCategory { fuel, restaurant, pharmacy, atm, parking }

extension PoiCategoryInfo on PoiCategory {
  String get label => switch (this) {
    PoiCategory.fuel => 'Grifo',
    PoiCategory.restaurant => 'Comida',
    PoiCategory.pharmacy => 'Farmacia',
    PoiCategory.atm => 'Cajero',
    PoiCategory.parking => 'Parqueo',
  };

  /// Tag de OpenStreetMap que identifica esta categoría, usado para
  /// armar la consulta a Overpass.
  String get overpassFilter => switch (this) {
    PoiCategory.fuel => '"amenity"="fuel"',
    PoiCategory.restaurant => '"amenity"="restaurant"',
    PoiCategory.pharmacy => '"amenity"="pharmacy"',
    PoiCategory.atm => '"amenity"="atm"',
    PoiCategory.parking => '"amenity"="parking"',
  };
}
