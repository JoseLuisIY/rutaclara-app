import 'lane_guide.dart';

/// Una instrucción de giro dentro de una ruta (ej. "Gira a la derecha en
/// Av. Argentina"), tal como la devuelve Valhalla.
class ManeuverStep {
  const ManeuverStep({
    required this.instruction,
    required this.beginShapeIndex,
    required this.type,
    this.lanes = const [],
    this.streetNames = const [],
    this.lengthKm = 0,
  });

  final String instruction;

  /// Índice (dentro de [RouteResult.points]) donde empieza esta maniobra.
  final int beginShapeIndex;

  /// Código numérico del tipo de maniobra, tal como lo manda Valhalla
  /// (ver `maneuver.type` en su documentación). Sirve para detectar
  /// cruces complicados sin tener que adivinar a partir del texto.
  final int type;

  /// Carriles de la vía justo antes de esta maniobra (vacío si OSM no
  /// tiene `turn:lanes` etiquetado en esa vía).
  final List<LaneGuide> lanes;

  /// Nombre(s) de la vía por la que se avanza en esta maniobra (vacío si
  /// OSM no tiene nombre en ese tramo).
  final List<String> streetNames;

  /// Qué tan largo es este tramo de la ruta, en kilómetros.
  final double lengthKm;
}

/// Tipos de maniobra de Valhalla que corresponden a cruces complicados:
/// rampas y salidas de autopista, "mantente a la derecha/izquierda" en
/// intercambios viales con varios carriles, fusiones, y entradas/salidas
/// de rotonda u óvalo.
const _complexJunctionTypes = {
  17, 18, 19, // rampa recta / derecha / izquierda
  20, 21, // salida de autopista derecha / izquierda
  22, 23, 24, // mantente recto / derecha / izquierda
  25, 37, 38, // fusión de carril
  26, 27, // entrada / salida de rotonda u óvalo
};

extension ManeuverStepComplexity on ManeuverStep {
  /// Si esta maniobra es un cruce que conviene mostrar con la cámara más
  /// cerca y más inclinada (Fase 2d).
  bool get isComplexJunction => _complexJunctionTypes.contains(type);
}
