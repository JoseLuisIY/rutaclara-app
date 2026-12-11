import 'package:maplibre_gl/maplibre_gl.dart';

/// Tipo de incidente que un usuario puede reportar, estilo Waze.
enum ReportType {
  traffic,
  accident,
  police,
  pothole,
  closedRoad,
  vehicleBreakdown,
  animalOnRoad,
  objectOnRoad,
}

extension ReportTypeLabel on ReportType {
  String get label => switch (this) {
    ReportType.traffic => 'Tráfico',
    ReportType.accident => 'Accidente',
    ReportType.police => 'Policía',
    ReportType.pothole => 'Hueco',
    ReportType.closedRoad => 'Vía cerrada',
    ReportType.vehicleBreakdown => 'Vehículo averiado',
    ReportType.animalOnRoad => 'Animal en la vía',
    ReportType.objectOnRoad => 'Objeto en la pista',
  };

  /// Texto que manda la app al backend (columna `type` en Supabase).
  String get apiValue => switch (this) {
    ReportType.traffic => 'traffic',
    ReportType.accident => 'accident',
    ReportType.police => 'police',
    ReportType.pothole => 'pothole',
    ReportType.closedRoad => 'closed_road',
    ReportType.vehicleBreakdown => 'vehicle_breakdown',
    ReportType.animalOnRoad => 'animal_on_road',
    ReportType.objectOnRoad => 'object_on_road',
  };

  /// Las vías cerradas se evitan al calcular rutas (ver
  /// [RoutingService.getRoutes]); las demás solo se muestran como aviso.
  bool get blocksRoutes => this == ReportType.closedRoad;
}

/// Un reporte de la comunidad ya guardado, tal como lo devuelve el backend.
class CommunityReport {
  const CommunityReport({
    required this.id,
    required this.type,
    required this.location,
    required this.confirmations,
  });

  final String id;
  final ReportType type;
  final LatLng location;
  final int confirmations;

  factory CommunityReport.fromJson(Map<String, dynamic> json) {
    return CommunityReport(
      id: json['id'] as String,
      type: ReportType.values.firstWhere(
        (t) => t.apiValue == json['type'],
        orElse: () => ReportType.traffic,
      ),
      location: LatLng(
        (json['lat'] as num).toDouble(),
        (json['lon'] as num).toDouble(),
      ),
      confirmations: json['confirmations'] as int? ?? 0,
    );
  }
}
