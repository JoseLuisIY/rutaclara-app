/// Resumen de un viaje al llegar al destino: distancia recorrida, tiempo
/// que tomó y velocidad promedio (estilo "resumen de viaje" de Waze).
class TripSummary {
  const TripSummary({required this.distanceMeters, required this.duration});

  final double distanceMeters;
  final Duration duration;

  double get distanceKm => distanceMeters / 1000;

  double get averageSpeedKmh {
    final hours = duration.inSeconds / 3600;
    if (hours <= 0) return 0;
    return distanceKm / hours;
  }
}
