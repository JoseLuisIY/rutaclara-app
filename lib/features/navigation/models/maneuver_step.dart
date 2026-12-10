/// Una instrucción de giro dentro de una ruta (ej. "Gira a la derecha en
/// Av. Argentina"), tal como la devuelve Valhalla.
class ManeuverStep {
  const ManeuverStep({
    required this.instruction,
    required this.beginShapeIndex,
  });

  final String instruction;

  /// Índice (dentro de [RouteResult.points]) donde empieza esta maniobra.
  final int beginShapeIndex;
}
