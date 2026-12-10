import 'package:maplibre_gl/maplibre_gl.dart';

enum CameraAlertType { speedCamera, trafficLightCamera, toll }

/// Un radar, cámara de semáforo o peaje cercano, tomado de OpenStreetMap.
class CameraAlert {
  const CameraAlert({required this.type, required this.location, this.name});

  final CameraAlertType type;
  final LatLng location;
  final String? name;
}
