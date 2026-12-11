import 'package:geolocator/geolocator.dart';

/// Una sola transmisión de GPS compartida por toda la app (velocímetro,
/// aviso de radares/peajes, navegación en curso), en vez de que cada
/// función pida su propia posición al GPS por separado. Pedirla varias
/// veces no da datos distintos ni más rápidos, solo hace que el teléfono
/// despierte el chip de GPS más veces de las necesarias: gasta más
/// batería y procesador sin ninguna ventaja (Fase 4c, optimización de
/// rendimiento).
class LocationService {
  LocationService._();

  static final instance = LocationService._();

  Stream<Position>? _positionStream;

  /// Transmisión de posición GPS, compartida entre todos los que la
  /// escuchen (varios `listen()` no crean varias transmisiones de GPS).
  Stream<Position> get positionStream {
    return _positionStream ??= Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 5,
      ),
    ).asBroadcastStream();
  }
}
