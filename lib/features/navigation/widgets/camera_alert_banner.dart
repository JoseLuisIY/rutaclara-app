import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:material_ui/material_ui.dart';

import '../models/camera_alert.dart';
import '../services/camera_alerts_service.dart';

/// Distancia a la que se avisa que hay un radar, cámara de semáforo o
/// peaje adelante.
const _alertThresholdMeters = 400.0;

/// Qué tan lejos o cada cuánto tiempo se vuelve a pedir la lista de
/// cámaras/peajes cercanos, para no saturar el servidor público de
/// Overpass (sus ubicaciones no cambian seguido, así que no hace falta
/// preguntar tan seguido como el límite de velocidad).
const _refreshDistanceMeters = 1000.0;
const _refreshSeconds = 45;

/// Aviso flotante de radares de velocidad, cámaras de semáforo y peajes
/// cercanos, usando datos de OpenStreetMap.
class CameraAlertBanner extends StatefulWidget {
  const CameraAlertBanner({super.key});

  @override
  State<CameraAlertBanner> createState() => _CameraAlertBannerState();
}

class _CameraAlertBannerState extends State<CameraAlertBanner> {
  final _service = CameraAlertsService();
  StreamSubscription<Position>? _positionSubscription;

  List<CameraAlert> _nearbyAlerts = const [];
  bool _querying = false;
  LatLng? _lastQueriedPoint;
  DateTime? _lastQueryTime;

  CameraAlert? _closest;
  double? _closestDistanceMeters;

  @override
  void initState() {
    super.initState();
    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 10,
      ),
    ).listen(_onPosition);
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    super.dispose();
  }

  void _onPosition(Position position) {
    final point = LatLng(position.latitude, position.longitude);
    _maybeRefresh(point);
    _updateClosest(point);
  }

  void _maybeRefresh(LatLng point) {
    if (_querying) return;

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
            _refreshDistanceMeters;
    final longEnough =
        lastTime == null ||
        now.difference(lastTime).inSeconds >= _refreshSeconds;

    if (!farEnough && !longEnough) return;

    _querying = true;
    _lastQueriedPoint = point;
    _lastQueryTime = now;

    _service
        .nearby(point)
        .then((alerts) {
          if (mounted) setState(() => _nearbyAlerts = alerts);
        })
        .catchError((_) {
          // Sin conexión o el servidor público no respondió: seguimos
          // con la última lista conocida en vez de borrar los avisos.
        })
        .whenComplete(() => _querying = false);
  }

  void _updateClosest(LatLng point) {
    CameraAlert? closest;
    double? closestDistance;

    for (final alert in _nearbyAlerts) {
      final distance = Geolocator.distanceBetween(
        point.latitude,
        point.longitude,
        alert.location.latitude,
        alert.location.longitude,
      );
      if (distance <= _alertThresholdMeters &&
          (closestDistance == null || distance < closestDistance)) {
        closest = alert;
        closestDistance = distance;
      }
    }

    if (mounted) {
      setState(() {
        _closest = closest;
        _closestDistanceMeters = closestDistance;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final alert = _closest;
    final distance = _closestDistanceMeters;
    if (alert == null || distance == null) return const SizedBox.shrink();

    final (icon, label) = switch (alert.type) {
      CameraAlertType.speedCamera => (
        Icons.speed_rounded,
        'Radar de velocidad',
      ),
      CameraAlertType.trafficLightCamera => (
        Icons.traffic_rounded,
        'Cámara de semáforo',
      ),
      CameraAlertType.toll => (Icons.toll_rounded, 'Peaje'),
    };

    return Material(
      color: Colors.amber.shade800,
      borderRadius: BorderRadius.circular(16),
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '$label a ${distance.round()} m',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
