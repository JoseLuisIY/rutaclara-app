import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart' show SystemSound, SystemSoundType;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../models/community_report.dart';
import '../models/lane_guide.dart';
import '../models/maneuver_step.dart';
import '../models/route_result.dart';
import '../models/trip_summary.dart';
import '../services/live_trip_service.dart';
import '../services/route_progress.dart';
import '../services/routing_service.dart';
import '../services/speech_service.dart';
import 'lane_guide_bar.dart';

/// Cada cuánto se sube la posición a Supabase mientras se comparte un
/// viaje en vivo. Más seguido gastaría más batería y datos sin necesidad;
/// menos seguido se vería "a saltos" en el link compartido.
const _liveShareUpdateInterval = Duration(seconds: 15);

/// Distancias (en metros) a las que se avisa por voz la próxima maniobra,
/// de más lejos a más cerca, como pide la Fase 2 del proyecto.
const _voiceMilestonesMeters = [800, 400, 150];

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
    required this.onArrived,
    this.avoidLocations = const [],
    this.waypoints = const [],
    required this.onReportRequested,
    required this.destinationName,
  });

  final RouteResult initialRoute;
  final LatLng destination;

  /// Nombre del destino, para mostrarlo en el link de "Compartir viaje en
  /// vivo" (el mismo texto que ya se ve en la tarjeta de ruta).
  final String destinationName;
  final MapLibreMapController mapController;
  final VoidCallback onEnd;

  /// Se llama al llegar de verdad al destino (no al cancelar a mano), con
  /// el resumen del viaje (distancia, tiempo, velocidad promedio) para
  /// mostrarlo estilo Waze.
  final ValueChanged<TripSummary> onArrived;

  /// Vías cerradas (reportadas por la comunidad) a evitar si hay que
  /// recalcular la ruta en curso.
  final List<LatLng> avoidLocations;

  /// Paradas intermedias de la ruta, para no perderlas si hay que
  /// recalcular por salirse de la ruta. Simplificación: se mandan todas
  /// de nuevo aunque ya se haya pasado alguna (la ruta recalculada igual
  /// es válida, solo que podría no ser la más corta si eso pasa).
  final List<LatLng> waypoints;

  /// Se llama cuando un comando de voz pide reportar un incidente
  /// mientras se navega (ej. "reporta un hueco").
  final ValueChanged<ReportType> onReportRequested;

  @override
  State<NavigationOverlay> createState() => _NavigationOverlayState();
}

class _NavigationOverlayState extends State<NavigationOverlay> {
  static const _offRouteThresholdMeters = 60.0;
  static const _offRouteConfirmSeconds = 8;
  static const _arrivalThresholdMeters = 30.0;
  static const _nowThresholdMeters = 50.0;

  /// A esta distancia de un cruce complicado (óvalo, rampa, intercambio
  /// vial) la cámara se acerca y se inclina más, para que se vea mejor
  /// antes de llegar.
  static const _complexJunctionZoomInMeters = 180.0;

  final _routingService = RoutingService();
  final _tts = FlutterTts();
  final _speechService = SpeechService();
  final _liveTripService = LiveTripService();
  StreamSubscription<Position>? _positionSub;
  bool _listeningCommand = false;

  late RouteResult _route;
  late RouteProgressTracker _tracker;
  RouteProgress? _progress;
  DateTime? _offRouteSince;
  bool _rerouting = false;

  int? _announcedManeuverIndex;
  final Set<int> _announcedMilestones = {};
  bool _announcedNow = false;
  bool _complexJunctionAhead = false;

  /// Para el resumen del viaje al llegar (distancia recorrida y tiempo).
  final DateTime _tripStartedAt = DateTime.now();
  LatLng? _lastPosition;
  double _traveledMeters = 0;

  /// Compartir viaje en vivo: si está activo, se sube la posición a
  /// Supabase cada [_liveShareUpdateInterval] para que el link compartido
  /// muestre el punto moviéndose.
  bool _sharingLive = false;
  bool _publishingLive = false;
  String? _liveTripId;
  DateTime? _lastLivePublish;

  @override
  void initState() {
    super.initState();
    _route = widget.initialRoute;
    _tracker = RouteProgressTracker(_route);
    _tts.setLanguage('es-ES');
    // Esta transmisión de GPS es aparte de la compartida (LocationService):
    // solo mientras se navega necesita un servicio en primer plano con
    // notificación fija, para que HyperOS (y Android en general) no mate
    // la navegación al apagar la pantalla o cambiar de app.
    _positionSub = Geolocator.getPositionStream(
      locationSettings: _navigationLocationSettings(),
    ).listen(_onPosition);
  }

  LocationSettings _navigationLocationSettings() {
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 5,
        intervalDuration: const Duration(seconds: 2),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'RutaClara está navegando',
          notificationText: 'Toca para volver a la navegación',
          notificationChannelName: 'Navegación en curso',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.best,
      distanceFilter: 5,
    );
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _tts.stop();
    if (_listeningCommand) _speechService.stop();
    super.dispose();
  }

  /// Toca "Compartir viaje en vivo": la primera vez crea el viaje en
  /// Supabase y comparte el link por el menú nativo (WhatsApp, etc.); si
  /// ya se estaba compartiendo, solo lo apaga (deja de subir la posición;
  /// el link sigue sirviendo hasta que venza solo, unas horas después).
  Future<void> _toggleLiveShare() async {
    if (_sharingLive) {
      setState(() => _sharingLive = false);
      return;
    }

    if (!_liveTripService.isConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Compartir en vivo todavía no está disponible: falta conectar '
            'Supabase.',
          ),
        ),
      );
      return;
    }

    setState(() => _sharingLive = true);
    final currentPosition = _lastPosition ?? widget.initialRoute.points.first;
    await _publishLivePosition(position: currentPosition, force: true);
    final tripId = _liveTripId;
    if (tripId == null) {
      if (mounted) setState(() => _sharingLive = false);
      return;
    }
    if (mounted) {
      await SharePlus.instance.share(
        ShareParams(
          text:
              'Voy en camino a ${widget.destinationName} con RutaClara, '
              'sigue mi ubicación en vivo: '
              'https://joseluisiy.github.io/rutaclara-app/live/?id=$tripId',
        ),
      );
    }
  }

  /// Sube la posición actual a Supabase si se está compartiendo en vivo,
  /// respetando [_liveShareUpdateInterval] salvo que [force] sea true (al
  /// activar el compartir, para tener de una un link que ya funcione).
  Future<void> _publishLivePosition({
    required LatLng position,
    bool force = false,
  }) async {
    if (!_sharingLive || _publishingLive) return;
    final last = _lastLivePublish;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < _liveShareUpdateInterval) {
      return;
    }
    _publishingLive = true;
    try {
      final id = await _liveTripService.publishPosition(
        tripId: _liveTripId,
        lat: position.latitude,
        lon: position.longitude,
        destinationName: widget.destinationName,
      );
      _liveTripId = id;
      _lastLivePublish = DateTime.now();
    } catch (_) {
      // Sin conexión momentánea: se reintenta en el próximo ciclo, sin
      // interrumpir la navegación por esto.
    } finally {
      _publishingLive = false;
    }
  }

  /// Toca el micrófono de comandos de voz: empieza (o detiene) a
  /// escuchar una orden corta como "cancela ruta" o "reporta un hueco",
  /// para no tener que tocar la pantalla mientras se maneja.
  Future<void> _toggleVoiceCommand() async {
    if (_listeningCommand) {
      await _speechService.stop();
      if (mounted) setState(() => _listeningCommand = false);
      return;
    }

    final available = await _speechService.initialize();
    if (!available) return;

    if (mounted) setState(() => _listeningCommand = true);
    var heard = '';
    await _speechService.listen(
      onResult: (text) => heard = text,
      onDone: () {
        if (mounted) setState(() => _listeningCommand = false);
        _handleVoiceCommand(heard);
      },
    );
  }

  bool _containsAny(String text, List<String> keywords) =>
      keywords.any((keyword) => text.contains(keyword));

  /// Pasa a minúsculas y quita tildes, para no tener que repetir cada
  /// palabra clave dos veces ("trafico" y "tráfico") y entender mejor lo
  /// que dice el reconocimiento de voz, que no siempre pone tildes.
  String _normalize(String text) => text
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ñ', 'n')
      .trim();

  static const _cancelKeywords = [
    'cancela',
    'cancelar',
    'termina',
    'terminar',
    'detener',
    'para la navegacion',
    'ya no quiero',
    'ya no sigas',
    'sal de aqui',
    'salir',
  ];

  static const _reportTriggerKeywords = [
    'reporta',
    'reportar',
    'avisa',
    'avisar',
    'hay',
    'cuidado',
    'ojo',
    'alerta',
  ];

  ReportType? _matchReportType(String text) {
    if (!_containsAny(text, _reportTriggerKeywords)) return null;
    if (text.contains('hueco')) return ReportType.pothole;
    if (text.contains('trafico') || text.contains('congestion')) {
      return ReportType.traffic;
    }
    if (text.contains('accidente') || text.contains('choque')) {
      return ReportType.accident;
    }
    if (text.contains('policia')) return ReportType.police;
    if (text.contains('cerrada') || text.contains('cerrado') || text.contains('bloqueada')) {
      return ReportType.closedRoad;
    }
    if (text.contains('averiado') || text.contains('varado') || text.contains('malogrado')) {
      return ReportType.vehicleBreakdown;
    }
    if (text.contains('animal') || text.contains('perro')) {
      return ReportType.animalOnRoad;
    }
    if (text.contains('objeto') || text.contains('obstaculo')) {
      return ReportType.objectOnRoad;
    }
    return null;
  }

  /// Responde en voz lo que entendió, para no tener que mirar la pantalla
  /// mientras se maneja — igual que confirmaría un asistente de voz.
  void _handleVoiceCommand(String text) {
    final normalized = _normalize(text);
    if (normalized.isEmpty) return;

    if (_containsAny(normalized, _cancelKeywords)) {
      _tts.speak('Cancelando la navegación.');
      widget.onEnd();
      return;
    }

    final reportType = _matchReportType(normalized);
    if (reportType != null) {
      _tts.speak('Reportando ${reportType.label.toLowerCase()}. Gracias por avisar.');
      widget.onReportRequested(reportType);
      return;
    }

    _tts.speak(
      'No entendí. Puedes decir, por ejemplo, cancela ruta, o reporta un hueco.',
    );
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('No entendí: "$text"')));
    }
  }

  Future<void> _onPosition(Position position) async {
    final current = LatLng(position.latitude, position.longitude);

    final previous = _lastPosition;
    if (previous != null) {
      _traveledMeters += Geolocator.distanceBetween(
        previous.latitude,
        previous.longitude,
        current.latitude,
        current.longitude,
      );
    }
    _lastPosition = current;
    unawaited(_publishLivePosition(position: current));

    final progress = _tracker.locate(current);
    final maneuvers = _route.maneuvers;
    final complexJunctionAhead = maneuvers.isNotEmpty &&
        maneuvers[progress.currentManeuverIndex].isComplexJunction &&
        progress.distanceToManeuverMeters <= _complexJunctionZoomInMeters;
    if (mounted) {
      setState(() {
        _progress = progress;
        _complexJunctionAhead = complexJunctionAhead;
      });
    }

    final distanceToDestination = Geolocator.distanceBetween(
      current.latitude,
      current.longitude,
      widget.destination.latitude,
      widget.destination.longitude,
    );
    if (distanceToDestination < _arrivalThresholdMeters) {
      widget.onArrived(
        TripSummary(
          distanceMeters: _traveledMeters,
          duration: DateTime.now().difference(_tripStartedAt),
        ),
      );
      return;
    }

    _trackOffRoute(progress, current);
    _announceIfNeeded(progress);

    final heading = position.heading;
    final bearing = (position.speed > 1 && heading >= 0)
        ? heading
        : progress.bearingToNextPoint;
    await widget.mapController.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: current,
          zoom: complexJunctionAhead ? 19.3 : 18,
          tilt: complexJunctionAhead ? 68 : 55,
          bearing: bearing,
        ),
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

  /// Un tono corto (el sonido de "clic" que ya trae el sistema, gratis y
  /// sin agregar ningún archivo de audio) justo antes de cada aviso
  /// hablado, para no perderlo si el volumen de voz estaba bajo o había
  /// radio puesta. Puede no sonar en algunos celulares si el fabricante
  /// desactivó ese sonido del sistema — es una limitación del propio
  /// Android, no de la app.
  void _announce(String text) {
    SystemSound.play(SystemSoundType.click);
    _tts.speak(text);
  }

  void _announceIfNeeded(RouteProgress progress) {
    final maneuvers = _route.maneuvers;
    if (maneuvers.isEmpty) return;
    final index = progress.currentManeuverIndex;

    if (index != _announcedManeuverIndex) {
      _announcedManeuverIndex = index;
      _announcedMilestones.clear();
      _announcedNow = false;
    }

    final instruction = maneuvers[index].instruction;
    final distance = progress.distanceToManeuverMeters;

    if (distance <= _nowThresholdMeters) {
      if (!_announcedNow) {
        _announcedNow = true;
        _announce(instruction);
      }
      return;
    }

    for (final milestone in _voiceMilestonesMeters) {
      if (distance <= milestone && !_announcedMilestones.contains(milestone)) {
        _announcedMilestones.add(milestone);
        _announce('En $milestone metros, $instruction');
        break;
      }
    }
  }

  Future<void> _reroute(LatLng current) async {
    setState(() => _rerouting = true);
    try {
      final routes = await _routingService.getRoutes(
        current,
        widget.destination,
        waypoints: widget.waypoints,
        excludeLocations: widget.avoidLocations,
      );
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

  List<LaneGuide> _currentLanes() {
    final progress = _progress;
    final maneuvers = _route.maneuvers;
    if (progress == null || maneuvers.isEmpty) return const [];
    return maneuvers[progress.currentManeuverIndex].lanes;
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
    final lanes = _currentLanes();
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
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Row(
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
                    if (lanes.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      LaneGuideBar(lanes: lanes),
                    ],
                    if (_complexJunctionAhead) ...[
                      const SizedBox(height: 10),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.roundabout_left_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'Cruce complicado: vista acercada',
                            style: TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          right: 12,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: FloatingActionButton.small(
                heroTag: 'live_share',
                onPressed: _toggleLiveShare,
                backgroundColor: _sharingLive ? Colors.green : null,
                tooltip: _sharingLive
                    ? 'Dejar de compartir viaje en vivo'
                    : 'Compartir viaje en vivo',
                child: Icon(
                  _sharingLive
                      ? Icons.wifi_tethering_rounded
                      : Icons.share_location_rounded,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 24,
          left: 16,
          child: SafeArea(
            child: FloatingActionButton(
              heroTag: 'voice_command',
              onPressed: _toggleVoiceCommand,
              backgroundColor: _listeningCommand ? Colors.red : null,
              tooltip: 'Decir un comando (ej. "reporta un hueco")',
              child: Icon(
                _listeningCommand ? Icons.mic_rounded : Icons.mic_none_rounded,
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
