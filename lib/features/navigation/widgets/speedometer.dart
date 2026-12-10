import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:material_ui/material_ui.dart';

import '../services/speed_limit_service.dart';

/// Margen sobre el límite antes de considerarlo exceso real: el GPS del
/// celular no es perfecto, un par de km/h de más no debería alarmar.
const _speedToleranceKmh = 5;

/// Qué tan lejos o cada cuánto tiempo se vuelve a preguntar el límite de
/// la vía, para no saturar el servidor público y gratuito de Valhalla.
const _minDistanceForNewQueryMeters = 40;
const _minSecondsBetweenQueries = 8;

/// Velocímetro flotante: muestra la velocidad actual (GPS) y el límite de
/// la vía (OpenStreetMap). Se pone rojo y vibra una vez si se excede.
class Speedometer extends StatefulWidget {
  const Speedometer({super.key});

  @override
  State<Speedometer> createState() => _SpeedometerState();
}

class _SpeedometerState extends State<Speedometer> {
  final _speedLimitService = SpeedLimitService();
  StreamSubscription<Position>? _positionSubscription;

  double _speedKmh = 0;
  int? _speedLimitKmh;
  bool _queryingLimit = false;
  bool _vibratedForCurrentExcess = false;
  LatLng? _lastQueriedPoint;
  DateTime? _lastQueryTime;

  @override
  void initState() {
    super.initState();
    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 5,
      ),
    ).listen(_onPosition);
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    super.dispose();
  }

  void _onPosition(Position position) {
    final speedKmh = (position.speed * 3.6).clamp(0.0, 300.0);
    if (mounted) setState(() => _speedKmh = speedKmh);

    final point = LatLng(position.latitude, position.longitude);
    _maybeQuerySpeedLimit(point);

    final limit = _speedLimitKmh;
    final exceeding = limit != null && speedKmh > limit + _speedToleranceKmh;
    if (exceeding && !_vibratedForCurrentExcess) {
      _vibratedForCurrentExcess = true;
      HapticFeedback.vibrate();
    } else if (!exceeding) {
      _vibratedForCurrentExcess = false;
    }
  }

  void _maybeQuerySpeedLimit(LatLng point) {
    if (_queryingLimit) return;

    final lastPoint = _lastQueriedPoint;
    final lastTime = _lastQueryTime;
    final now = DateTime.now();
    final farEnough =
        lastPoint == null ||
        Geolocator.distanceBetween(
              lastPoint.latitude,
              lastPoint.longitude,
              point.latitude,
              point.longitude,
            ) >=
            _minDistanceForNewQueryMeters;
    final longEnough =
        lastTime == null ||
        now.difference(lastTime).inSeconds >= _minSecondsBetweenQueries;

    if (!farEnough && !longEnough) return;

    _queryingLimit = true;
    _lastQueriedPoint = point;
    _lastQueryTime = now;

    _speedLimitService
        .getSpeedLimitKmh(point)
        .then((limit) {
          if (mounted) setState(() => _speedLimitKmh = limit);
        })
        .catchError((_) {
          // Sin conexión o el servidor público no respondió: mantenemos
          // el último límite conocido en vez de borrarlo.
        })
        .whenComplete(() => _queryingLimit = false);
  }

  @override
  Widget build(BuildContext context) {
    final limit = _speedLimitKmh;
    final exceeding = limit != null && _speedKmh > limit + _speedToleranceKmh;
    final colors = Theme.of(context).colorScheme;

    final background = exceeding ? colors.error : Colors.white;
    final foreground = exceeding ? colors.onError : Colors.black87;

    return Material(
      color: background,
      shape: const CircleBorder(),
      elevation: 4,
      child: SizedBox(
        width: 72,
        height: 72,
        child: Center(
          child: Column(
            mainAxisAlignment: .center,
            mainAxisSize: .min,
            children: [
              Text(
                _speedKmh.round().toString(),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: foreground,
                  height: 1,
                ),
              ),
              Text(
                limit == null ? 'km/h' : 'máx $limit',
                style: TextStyle(fontSize: 10, color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
