import 'lane_guide.dart';

/// Una instrucción de giro dentro de una ruta (ej. "Gira a la derecha en
/// Av. Argentina"), tal como la devuelve Valhalla.
class ManeuverStep {
  const ManeuverStep({
    required this.instruction,
    required this.beginShapeIndex,
    this.lanes = const [],
  });

  final String instruction;

  /// Índice (dentro de [RouteResult.points]) donde empieza esta maniobra.
  final int beginShapeIndex;

  /// Carriles de la vía justo antes de esta maniobra (vacío si OSM no
  /// tiene `turn:lanes` etiquetado en esa vía).
  final List<LaneGuide> lanes;
}
