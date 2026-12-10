/// Carril de una vía antes de un cruce, según el tag `turn:lanes` de
/// OpenStreetMap (lo entrega Valhalla cuando se pide `turn_lanes: true`).
/// `directions`, `valid` y `active` son máscaras de bits: cada bit marca
/// una dirección posible (ver `_directionIcons` en `lane_guide_bar.dart`).
class LaneGuide {
  const LaneGuide({required this.directions, this.valid, this.active});

  final int directions;

  /// Bits de las direcciones que sirven para esta maniobra (puede
  /// necesitar más cambios de carril después).
  final int? valid;

  /// Bits de las direcciones recomendadas: el carril ideal, sin más
  /// cambios necesarios.
  final int? active;
}
