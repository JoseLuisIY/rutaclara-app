import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/route_result.dart';
import '../services/route_progress.dart';
import '../services/routing_service.dart';

/// Vista de navegación en curso: cámara en 3D siguiendo al usuario y
/// girando hacia donde avanza, con la próxima maniobra arriba. Si el
/// usuario se sale de la ruta (más de 60 m), la recalcula sola.
class NavigationOverlay extends StatefulWidget {
  const NavigationOverlay({
    super.key,
    required this.initialRoute,
    required this.destination,
    required this.mapController,
    required this.onEnd,
  });

  final RouteResult initialRoute;
  final LatLng destination;
  final MapLibreMapController mapController;
  final VoidCallback onEnd;

  @override
  State<NavigationOverlay> createState() => _NavigationOverlayState();
}

class _NavigationOverlayState extends State<NavigationOverlay> {
  static const _offRouteThresholdMeters = 60.0;
  static const _offRouteConfirmSeconds = 8;
  static const _arrivalThresholdMeters = 30.0;

  final _routingService = RoutingService();
  StreamSubscription<Position>? _positionSub;

  late RouteResult _route;
  late RouteProgressTracker _tracker;
  RouteProgress? _progress;
  DateTime? _offRouteSince;
  bool _rerouting = false;

  @override
  void initState() {
    super.initState();
    _route = widget.initialRoute;
    _tracker = RouteProgressTracker(_route);
    _positionSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 5,
      ),
    ).listen(_onPosition);
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    super.dispose();
  }

  Future<void> _onPosition(Position position) async {
    final current = LatLng(position.latitude, position.longitude);
    final progress = _tracker.locate(current);
    if (mounted) setState(() => _progress = progress);

    final distanceToDestination = Geolocator.distanceBetween(
      current.latitude,
      current.longitude,
      widget.destination.latitude,
      widget.destination.longitude,
    );
    if (distanceToDestination < _arrivalThresholdMeters) {
      widget.onEnd();
      return;
    }

    _trackOffRoute(progress, current);

    final heading = position.heading;
    final bearing = (position.speed > 1 && heading >= 0)
        ? heading
        : progress.bearingToNextPoint;
    await widget.mapController.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: current, zoom: 18, tilt: 55, bearing: bearing),
      ),
    );
  }

  void _trackOffRoute(RouteProgress progress, LatLng current) {
    if (progress.distanceToRouteMeters <= _offRouteThresholdMeters) {
      _offRouteSince = null;
      return;
    }
    _offRouteSince ??= DateTime.now();
    final seconds = DateTime.now().difference(_offRouteSince!).inSeconds;
    if (seconds >= _offRouteConfirmSeconds && !_rerouting) {
      _reroute(current);
    }
  }

  Future<void> _reroute(LatLng current) async {
    setState(() => _rerouting = true);
    try {
      final routes = await _routingService.getRoutes(current, widget.destination);
      if (routes.isNotEmpty && mounted) {
        setState(() {
          _route = routes.first;
          _tracker = RouteProgressTracker(_route);
          _offRouteSince = null;
        });
      }
    } catch (_) {
      // Sin conexión momentánea: seguimos con la ruta anterior y lo
      // reintentamos la próxima vez que se detecte fuera de ruta.
    } finally {
      if (mounted) setState(() => _rerouting = false);
    }
  }

  String _maneuverText() {
    final progress = _progress;
    final maneuvers = _route.maneuvers;
    if (progress == null || maneuvers.isEmpty) {
      return maneuvers.isNotEmpty ? maneuvers.first.instruction : 'Siguiendo ruta…';
    }
    return maneuvers[progress.currentManeuverIndex].instruction;
  }

  String _maneuverDistanceText() {
    final progress = _progress;
    if (progress == null) return '';
    final meters = progress.distanceToManeuverMeters;
    if (meters < 50) return 'Ahora';
    if (meters < 1000) return 'En ${(meters / 10).round() * 10} m';
    return 'En ${(meters / 1000).toStringAsFixed(1)} km';
  }

  @override
  Widget build(BuildContext context) {
    final distanceText = _maneuverDistanceText();
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 12,
          right: 12,
          child: SafeArea(
            child: Material(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(16),
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Icon(Icons.turn_right_rounded, color: Colors.white, size: 32),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        children: [
                          if (distanceText.isNotEmpty)
                            Text(
                              distanceText,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                              ),
                            ),
                          Text(
                            _maneuverText(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (_rerouting)
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Text(
                                'Recalculando ruta…',
                                style: TextStyle(color: Colors.white70, fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 24,
          right: 16,
          child: SafeArea(
            child: FloatingActionButton.extended(
              onPressed: widget.onEnd,
              backgroundColor: Theme.of(context).colorScheme.error,
              icon: const Icon(Icons.close_rounded),
              label: const Text('Terminar'),
            ),
          ),
        ),
      ],
    );
  }
}
