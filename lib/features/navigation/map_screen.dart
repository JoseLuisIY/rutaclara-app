import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart' show SystemNavigator;
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import 'map_style.dart';
import 'models/community_report.dart';
import 'models/place_suggestion.dart';
import 'models/poi_category.dart';
import 'models/route_result.dart';
import 'models/trip_summary.dart';
import 'services/favorites_service.dart';
import 'services/geocoding_service.dart';
import 'services/poi_search_service.dart';
import 'services/reports_service.dart';
import 'services/routing_service.dart';
import 'services/settings_service.dart';
import 'services/speech_service.dart';
import 'widgets/camera_alert_banner.dart';
import 'widgets/navigation_overlay.dart';
import 'widgets/offline_maps_sheet.dart';
import 'widgets/speedometer.dart';

/// Centro del Callao, usado como posición inicial mientras se obtiene el GPS.
const _callaoFallback = LatLng(-12.0565, -77.1181);

enum _PermissionState { checking, denied, deniedForever, serviceDisabled, granted }

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  _PermissionState _state = _PermissionState.checking;

  @override
  void initState() {
    super.initState();
    _ensureLocationPermission();
  }

  Future<void> _ensureLocationPermission() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) setState(() => _state = _PermissionState.serviceDisabled);
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (!mounted) return;

      switch (permission) {
        case LocationPermission.denied:
          setState(() => _state = _PermissionState.denied);
        case LocationPermission.deniedForever:
          setState(() => _state = _PermissionState.deniedForever);
        case LocationPermission.whileInUse:
        case LocationPermission.always:
          setState(() => _state = _PermissionState.granted);
        case LocationPermission.unableToDetermine:
          setState(() => _state = _PermissionState.denied);
      }
    } catch (_) {
      // Sin canal de plataforma disponible (p. ej. en tests) o error
      // inesperado del GPS: mostramos el mensaje de reintento en vez de
      // dejar la app colgada en "cargando".
      if (mounted) setState(() => _state = _PermissionState.denied);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: switch (_state) {
        _PermissionState.checking => const Center(
          child: CircularProgressIndicator(),
        ),
        _PermissionState.serviceDisabled => _PermissionMessage(
          icon: Icons.location_off_rounded,
          title: 'Activa la ubicación de tu celular',
          message:
              'RutaClara necesita el GPS encendido para mostrar tu posición.',
          onRetry: _ensureLocationPermission,
        ),
        _PermissionState.denied => _PermissionMessage(
          icon: Icons.location_disabled_rounded,
          title: 'Permiso de ubicación necesario',
          message:
              'Sin este permiso no podemos mostrar dónde estás ni navegar.',
          onRetry: _ensureLocationPermission,
        ),
        _PermissionState.deniedForever => _PermissionMessage(
          icon: Icons.settings_rounded,
          title: 'Habilita el permiso desde Ajustes',
          message:
              'Rechazaste el permiso permanentemente. Ábrelo en '
              'Ajustes > Apps > RutaClara > Permisos > Ubicación.',
          onRetry: Geolocator.openAppSettings,
        ),
        _PermissionState.granted => const _NavigationMap(),
      },
    );
  }
}

/// Las llaves de los 3 accesos rápidos del buscador, igual que "Casa" y
/// "Trabajo" en Waze. Se guardan en el celular con [FavoritesService].
enum _FavoriteKey { home, work, university }

class _NavigationMap extends StatefulWidget {
  const _NavigationMap();

  @override
  State<_NavigationMap> createState() => _NavigationMapState();
}

class _NavigationMapState extends State<_NavigationMap> {
  final _geocodingService = GeocodingService();
  final _routingService = RoutingService();
  final _favoritesService = FavoritesService();
  final _reportsService = ReportsService();
  final _poiSearchService = PoiSearchService();
  final _speechService = SpeechService();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  MapLibreMapController? _mapController;
  Timer? _debounce;
  List<PlaceSuggestion> _suggestions = const [];
  List<Circle> _suggestionCircles = const [];
  List<Symbol> _suggestionSymbols = const [];
  List<Circle> _reportCircles = const [];
  List<Symbol> _reportMarkerSymbols = const [];
  List<CommunityReport> _reports = const [];

  /// Tramos de la ruta pintados en rojo encima del azul, donde hay un
  /// reporte de "tráfico" de la comunidad cerca (ver [_trafficSegmentsFor]).
  List<Line> _trafficOverlayLines = const [];
  Timer? _reportsTimer;
  List<RouteResult> _routeOptions = const [];
  int _selectedRouteIndex = 0;
  LatLng? _destination;
  bool _loadingRoute = false;
  bool _navigating = false;
  bool _searching = false;
  bool _searchFailed = false;
  bool _noResults = false;
  String? _errorMessage;

  PlaceSuggestion? _home;
  PlaceSuggestion? _work;
  PlaceSuggestion? _university;
  List<PlaceSuggestion> _recents = const [];
  _FavoriteKey? _pickingFavorite;
  LatLng? _myLocation;

  /// Si no es null, la ruta se calcula desde aquí en vez de la posición
  /// GPS actual (punto de partida editable, función 9 del producto).
  PlaceSuggestion? _originOverride;
  bool _pickingOrigin = false;

  /// Paradas intermedias de la ruta en curso, en el orden en que se
  /// visitan (función 9 del producto).
  static const _maxStops = 3;
  List<PlaceSuggestion> _stops = const [];
  bool _pickingStop = false;

  /// Si se está escuchando para buscar destino hablando en vez de
  /// escribir.
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    _loadFavorites();
    _loadMyLocationForDistances();
  }

  /// Posición aproximada del usuario, solo para mostrar "a cuántos km"
  /// está cada resultado de búsqueda (estilo Waze). Una sola lectura, no
  /// una transmisión en vivo: no hace falta más precisión para esto.
  Future<void> _loadMyLocationForDistances() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
        ),
      );
      if (mounted) {
        setState(
          () => _myLocation = LatLng(position.latitude, position.longitude),
        );
      }
    } catch (_) {
      // Sin ubicación todavía: la lista de búsqueda simplemente no
      // muestra distancia hasta que se consiga.
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _reportsTimer?.cancel();
    if (_listening) _speechService.stop();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    final home = await _favoritesService.getHome();
    final work = await _favoritesService.getWork();
    final university = await _favoritesService.getUniversity();
    final recents = await _favoritesService.getRecents();
    if (mounted) {
      setState(() {
        _home = home;
        _work = work;
        _university = university;
        _recents = recents;
      });
    }
  }

  void _onQueryChanged(String query) {
    _debounce?.cancel();
    setState(() {
      _suggestions = const [];
      _searchFailed = false;
      _noResults = false;
    });
    _clearSuggestionMarkers();

    if (query.trim().length < 3) return;

    _debounce = Timer(const Duration(milliseconds: 600), () async {
      if (mounted) setState(() => _searching = true);
      try {
        final results = await _geocodingService.search(query);
        if (mounted) {
          setState(() {
            _suggestions = results;
            _noResults = results.isEmpty;
          });
        }
        await _showSuggestionMarkers(results);
      } catch (_) {
        // Falla de red o límite de uso de Nominatim (gratis, ~1
        // consulta/segundo): mostramos un aviso en vez de dejar la lista
        // de sugerencias vacía sin ninguna explicación.
        if (mounted) setState(() => _searchFailed = true);
      } finally {
        if (mounted) setState(() => _searching = false);
      }
    });
  }

  /// Toca el ícono de micrófono del buscador: empieza (o detiene) a
  /// escuchar para buscar destino hablando en vez de escribir.
  Future<void> _toggleVoiceSearch() async {
    if (_listening) {
      await _speechService.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }

    final available = await _speechService.initialize();
    if (!available) {
      if (mounted) {
        setState(
          () => _errorMessage =
              'No se pudo activar el micrófono. Revisa el permiso de '
              'micrófono en Ajustes > Apps > RutaClara.',
        );
      }
      return;
    }

    if (mounted) setState(() => _listening = true);
    await _speechService.listen(
      onResult: (text) {
        _searchController.text = text;
        _onQueryChanged(text);
      },
      onDone: () {
        if (mounted) setState(() => _listening = false);
      },
    );
  }

  /// Toca un ícono de categoría (Grifo, Comida, Farmacia, Cajero, Parqueo):
  /// busca lo más cercano de ese tipo, sin tener que escribir nada. A
  /// diferencia del buscador de texto (que usa Nominatim, por nombre), esto
  /// usa Overpass (datos de OpenStreetMap por categoría), igual que los
  /// radares/peajes.
  Future<void> _searchCategory(PoiCategory category) async {
    final center = _myLocation;
    _searchController.clear();
    _searchFocusNode.unfocus();
    setState(() {
      _suggestions = const [];
      _searchFailed = false;
      _noResults = false;
    });
    await _clearSuggestionMarkers();

    if (center == null) {
      if (mounted) setState(() => _searchFailed = true);
      return;
    }

    if (mounted) setState(() => _searching = true);
    try {
      final results = await _poiSearchService.nearby(center, category);
      if (mounted) {
        setState(() {
          _suggestions = results;
          _noResults = results.isEmpty;
        });
      }
      await _showSuggestionMarkers(results);
    } catch (_) {
      if (mounted) setState(() => _searchFailed = true);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  /// Se llama al tocar una sugerencia de la búsqueda o un pin en el mapa.
  /// Si estábamos eligiendo un acceso rápido (Casa/Trabajo/Universidad),
  /// primero lo guarda y luego traza la ruta igual.
  Future<void> _onSuggestionTap(PlaceSuggestion suggestion) async {
    final pickingFavorite = _pickingFavorite;
    if (pickingFavorite != null) {
      setState(() => _pickingFavorite = null);
      await _saveFavorite(pickingFavorite, suggestion);
    }
    if (_pickingOrigin) {
      _searchController.clear();
      _searchFocusNode.unfocus();
      setState(() {
        _pickingOrigin = false;
        _originOverride = suggestion;
      });
      return;
    }
    if (_pickingStop) {
      _searchController.clear();
      _searchFocusNode.unfocus();
      setState(() {
        _pickingStop = false;
        _stops = [..._stops, suggestion];
      });
      return;
    }
    await _startRouteTo(suggestion);
  }

  /// Toca la fila "Desde: ..." arriba del buscador: abre la búsqueda para
  /// elegir un punto de partida distinto al GPS actual (o cancela si ya
  /// se estaba eligiendo uno).
  void _toggleOriginPicking() {
    if (_pickingOrigin) {
      setState(() => _pickingOrigin = false);
      return;
    }
    _searchController.clear();
    setState(() {
      _suggestions = const [];
      _pickingOrigin = true;
    });
    _searchFocusNode.requestFocus();
  }

  /// Vuelve a usar la posición GPS actual como punto de partida.
  void _resetOriginToGps() {
    setState(() {
      _originOverride = null;
      _pickingOrigin = false;
    });
  }

  /// Toca "Añadir parada": abre la búsqueda para elegir una parada
  /// intermedia (o cancela si ya se estaba eligiendo una).
  void _toggleStopPicking() {
    if (_pickingStop) {
      setState(() => _pickingStop = false);
      return;
    }
    _searchController.clear();
    setState(() {
      _suggestions = const [];
      _pickingStop = true;
    });
    _searchFocusNode.requestFocus();
  }

  void _removeStop(int index) {
    setState(() {
      final updated = [..._stops]..removeAt(index);
      _stops = updated;
    });
  }

  /// Se llama al tocar un acceso rápido ya guardado (va directo) o uno
  /// sin guardar (abre la búsqueda para elegir dónde queda).
  void _onFavoriteTap(_FavoriteKey key) {
    final place = switch (key) {
      _FavoriteKey.home => _home,
      _FavoriteKey.work => _work,
      _FavoriteKey.university => _university,
    };

    if (place != null) {
      _startRouteTo(place);
      return;
    }

    setState(() => _pickingFavorite = key);
    _searchFocusNode.requestFocus();
  }

  /// Menú (ícono de hamburguesa) → "Apagar": confirma antes de cerrar la
  /// app, igual que Waze. En Android cierra la app de verdad; en iPhone
  /// Apple no permite que una app se cierre a sí misma, así que ahí el
  /// botón no hará lo mismo (se lo explicamos al usuario aparte).
  Future<void> _confirmExit(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apagar'),
        content: const Text('¿Quieres apagar RutaClara?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      SystemNavigator.pop();
    }
  }

  /// Menú → "Mapas sin conexión": abre la hoja para descargar/borrar
  /// zonas del mapa para usarlas sin internet.
  void _openOfflineMapsSheet(BuildContext context) {
    final controller = _mapController;
    if (controller == null) return;
    final styleUrl = mapStyleUrlFor(Theme.of(context).brightness);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) =>
          OfflineMapsSheet(mapController: controller, styleUrl: styleUrl),
    );
  }

  /// Abre la hoja para reportar un incidente (tráfico, accidente, policía,
  /// hueco) en la posición actual del GPS, estilo Waze.
  Future<void> _openReportSheet(BuildContext context) async {
    final type = await showModalBottomSheet<ReportType>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: .min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  '¿Qué quieres reportar?',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: 8),
              for (final reportType in ReportType.values)
                ListTile(
                  leading: Icon(_reportIcon(reportType)),
                  title: Text(reportType.label),
                  onTap: () => Navigator.pop(context, reportType),
                ),
            ],
          ),
        ),
      ),
    );
    if (type == null) return;
    if (!context.mounted) return;
    await _createReport(type, context);
  }

  /// Crea un reporte del tipo [type] en la posición GPS actual. Lo usan
  /// tanto el botón de reportar como los comandos de voz durante la
  /// navegación.
  Future<void> _createReport(ReportType type, BuildContext context) async {
    try {
      final position = await Geolocator.getCurrentPosition();
      await _reportsService.create(
        type,
        LatLng(position.latitude, position.longitude),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Reporte de "${type.label}" enviado, gracias')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo enviar el reporte')),
        );
      }
    }
  }

  IconData _reportIcon(ReportType type) => switch (type) {
    ReportType.traffic => Icons.traffic_rounded,
    ReportType.accident => Icons.car_crash_rounded,
    ReportType.police => Icons.local_police_rounded,
    ReportType.pothole => Icons.report_problem_rounded,
    ReportType.closedRoad => Icons.block_rounded,
    ReportType.vehicleBreakdown => Icons.car_repair_rounded,
    ReportType.animalOnRoad => Icons.pets_rounded,
    ReportType.objectOnRoad => Icons.warning_amber_rounded,
  };

  Future<void> _saveFavorite(_FavoriteKey key, PlaceSuggestion place) async {
    switch (key) {
      case _FavoriteKey.home:
        await _favoritesService.setHome(place);
        if (mounted) setState(() => _home = place);
      case _FavoriteKey.work:
        await _favoritesService.setWork(place);
        if (mounted) setState(() => _work = place);
      case _FavoriteKey.university:
        await _favoritesService.setUniversity(place);
        if (mounted) setState(() => _university = place);
    }
  }

  Future<void> _startRouteTo(PlaceSuggestion destination) async {
    setState(() {
      _suggestions = const [];
      _loadingRoute = true;
      _errorMessage = null;
    });
    await _clearSuggestionMarkers();
    _searchController.text = destination.name;
    _searchFocusNode.unfocus();

    try {
      final overriddenOrigin = _originOverride;
      final LatLng origin;
      if (overriddenOrigin != null) {
        origin = overriddenOrigin.location;
      } else {
        final position = await Geolocator.getCurrentPosition();
        origin = LatLng(position.latitude, position.longitude);
      }
      final routes = await _routingService.getRoutes(
        origin,
        destination.location,
        waypoints: [for (final stop in _stops) stop.location],
        excludeLocations: _closedRoadLocations(),
      );
      await _drawRoutes(destination.location, routes, 0);
      if (mounted) {
        setState(() {
          _routeOptions = routes;
          _selectedRouteIndex = 0;
          _destination = destination.location;
        });
      }
      final updatedRecents = await _favoritesService.addRecent(destination);
      if (mounted) setState(() => _recents = updatedRecents);
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage = 'No se pudo calcular la ruta. Intenta de nuevo.',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingRoute = false);
    }
  }

  Future<void> _clearSuggestionMarkers() async {
    final controller = _mapController;
    final circles = _suggestionCircles;
    final symbols = _suggestionSymbols;
    _suggestionCircles = const [];
    _suggestionSymbols = const [];
    if (controller == null) return;

    try {
      if (circles.isNotEmpty) await controller.removeCircles(circles);
      if (symbols.isNotEmpty) await controller.removeSymbols(symbols);
    } catch (_) {
      // Ya pudieron haberse borrado (p. ej. por una búsqueda nueva
      // mientras esta llamada estaba en curso); no es un error real.
    }
  }

  /// Muestra cada sugerencia como un punto en el mapa (como en Google Maps),
  /// no solo en la lista de texto, para que se vea de una su ubicación real.
  Future<void> _showSuggestionMarkers(List<PlaceSuggestion> suggestions) async {
    final controller = _mapController;
    if (controller == null || suggestions.isEmpty) return;

    final circles = <Circle>[];
    final symbols = <Symbol>[];

    for (var i = 0; i < suggestions.length; i++) {
      final suggestion = suggestions[i];
      final data = {'suggestionIndex': i};
      circles.add(
        await controller.addCircle(
          CircleOptions(
            geometry: suggestion.location,
            circleColor: '#F9AB00',
            circleRadius: 7,
            circleStrokeColor: '#FFFFFF',
            circleStrokeWidth: 1.5,
          ),
          data,
        ),
      );
      symbols.add(
        await controller.addSymbol(
          SymbolOptions(
            geometry: suggestion.location,
            textField: suggestion.name.split(',').first,
            textSize: 12,
            textColor: '#202124',
            textHaloColor: '#FFFFFF',
            textHaloWidth: 1.4,
            textOffset: const Offset(0, 1.4),
            textAnchor: 'top',
          ),
          data,
        ),
      );
    }

    _suggestionCircles = circles;
    _suggestionSymbols = symbols;

    final bounds = _boundsFor(suggestions.map((s) => s.location).toList());
    await controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        bounds,
        left: 48,
        top: 160,
        right: 48,
        bottom: 160,
      ),
    );
  }

  void _handleMapMarkerTapped(Map<String, dynamic>? data) {
    final suggestionIndex = data?['suggestionIndex'] as int?;
    if (suggestionIndex != null && suggestionIndex < _suggestions.length) {
      _onSuggestionTap(_suggestions[suggestionIndex]);
      return;
    }
    final reportId = data?['reportId'] as String?;
    if (reportId != null) {
      _handleReportMarkerTapped(reportId);
    }
  }

  void _handleReportMarkerTapped(String reportId) {
    CommunityReport? report;
    for (final r in _reports) {
      if (r.id == reportId) {
        report = r;
        break;
      }
    }
    if (report == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${report.type.label} · ${report.confirmations} confirmaciones'),
        action: SnackBarAction(
          label: 'Sigue ahí',
          onPressed: () => _confirmReport(reportId),
        ),
      ),
    );
  }

  Future<void> _confirmReport(String reportId) async {
    try {
      await _reportsService.confirm(reportId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gracias por confirmar')),
        );
      }
      await _refreshReports();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo confirmar')),
        );
      }
    }
  }

  Future<void> _refreshReports() async {
    if (!_reportsService.isConfigured) return;
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
      );
      final center = LatLng(position.latitude, position.longitude);
      final reports = await _reportsService.nearby(center);
      if (mounted) setState(() => _reports = reports);
      await _drawReportMarkers(reports);
      if (_routeOptions.isNotEmpty) {
        await _drawTrafficOverlay(_routeOptions[_selectedRouteIndex]);
      }
    } catch (_) {
      // Sin conexión momentánea: se reintenta en el próximo ciclo.
    }
  }

  Future<void> _drawReportMarkers(List<CommunityReport> reports) async {
    final controller = _mapController;
    if (controller == null) return;

    if (_reportCircles.isNotEmpty) await controller.removeCircles(_reportCircles);
    if (_reportMarkerSymbols.isNotEmpty) {
      await controller.removeSymbols(_reportMarkerSymbols);
    }

    final circles = <Circle>[];
    final symbols = <Symbol>[];
    for (final report in reports) {
      final data = {'reportId': report.id};
      circles.add(
        await controller.addCircle(
          CircleOptions(
            geometry: report.location,
            circleColor: _reportColor(report.type),
            circleRadius: 8,
            circleStrokeColor: '#FFFFFF',
            circleStrokeWidth: 1.5,
          ),
          data,
        ),
      );
      symbols.add(
        await controller.addSymbol(
          SymbolOptions(
            geometry: report.location,
            textField: report.type.label,
            textSize: 11,
            textColor: '#202124',
            textHaloColor: '#FFFFFF',
            textHaloWidth: 1.2,
            textOffset: const Offset(0, 1.3),
            textAnchor: 'top',
          ),
          data,
        ),
      );
    }
    _reportCircles = circles;
    _reportMarkerSymbols = symbols;
  }

  List<LatLng> _closedRoadLocations() => [
    for (final report in _reports)
      if (report.type.blocksRoutes) report.location,
  ];

  String _reportColor(ReportType type) => switch (type) {
    ReportType.traffic => '#FB8C00',
    ReportType.accident => '#D93025',
    ReportType.police => '#1A73E8',
    ReportType.pothole => '#6D4C41',
    ReportType.closedRoad => '#B71C1C',
    ReportType.vehicleBreakdown => '#F9A825',
    ReportType.animalOnRoad => '#558B2F',
    ReportType.objectOnRoad => '#616161',
  };

  /// Dibuja todas las rutas calculadas: la elegida resaltada en azul
  /// (estilo Waze: una línea de borde más oscura debajo y una más clara
  /// encima, para que se vea "gruesa" y combine con avenidas anchas) y
  /// encima de las demás, las otras en gris más fino. Tocar una ruta gris
  /// en el mapa la selecciona (ver [_handleRouteLineTapped]).
  Future<void> _drawRoutes(
    LatLng destination,
    List<RouteResult> routes,
    int selectedIndex,
  ) async {
    final controller = _mapController;
    if (controller == null || routes.isEmpty) return;

    await controller.clearLines();
    await controller.clearCircles();
    // clearCircles() también borra los puntos de los reportes de la
    // comunidad; los volvemos a pedir y dibujar después.
    _reportCircles = const [];
    _reportMarkerSymbols = const [];
    _trafficOverlayLines = const [];

    for (var i = 0; i < routes.length; i++) {
      if (i == selectedIndex) continue;
      await controller.addLine(
        LineOptions(
          geometry: routes[i].points,
          lineColor: '#9AA0A6',
          lineWidth: 4,
          lineOpacity: 0.6,
        ),
        {'routeIndex': i},
      );
    }
    await controller.addLine(
      LineOptions(
        geometry: routes[selectedIndex].points,
        lineColor: '#0D47A1',
        lineWidth: 8,
        lineJoin: 'round',
      ),
      {'routeIndex': selectedIndex},
    );
    await controller.addLine(
      LineOptions(
        geometry: routes[selectedIndex].points,
        lineColor: '#2979FF',
        lineWidth: 5,
        lineJoin: 'round',
      ),
      {'routeIndex': selectedIndex},
    );
    await _drawTrafficOverlay(routes[selectedIndex]);

    await controller.addCircle(
      CircleOptions(
        geometry: destination,
        circleColor: '#D93025',
        circleRadius: 8,
      ),
    );

    final bounds = _boundsFor(routes[selectedIndex].points);
    await controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        bounds,
        left: 48,
        top: 160,
        right: 48,
        bottom: 220,
      ),
    );
    await _drawReportMarkers(_reports);
  }

  /// Tramos de [route] que pasan cerca (menos de 200 m) de un reporte de
  /// "tráfico" de la comunidad vigente, para pintarlos en rojo encima del
  /// azul — el reemplazo gratis de "tráfico en vivo" de Waze: en vez de
  /// datos de millones de usuarios (que no tenemos), usa los reportes
  /// propios de la app.
  List<List<LatLng>> _trafficSegmentsFor(RouteResult route) {
    final points = route.points;
    if (points.isEmpty) return const [];

    final segments = <List<LatLng>>[];
    for (final report in _reports) {
      if (report.type != ReportType.traffic) continue;

      var closestIndex = 0;
      var closestDistance = double.infinity;
      for (var i = 0; i < points.length; i++) {
        final distance = Geolocator.distanceBetween(
          report.location.latitude,
          report.location.longitude,
          points[i].latitude,
          points[i].longitude,
        );
        if (distance < closestDistance) {
          closestDistance = distance;
          closestIndex = i;
        }
      }
      if (closestDistance > 200) continue;

      final start = (closestIndex - 4).clamp(0, points.length - 1);
      final end = (closestIndex + 4).clamp(0, points.length - 1);
      if (end > start) segments.add(points.sublist(start, end + 1));
    }
    return segments;
  }

  Future<void> _drawTrafficOverlay(RouteResult route) async {
    final controller = _mapController;
    if (controller == null) return;
    if (_trafficOverlayLines.isNotEmpty) {
      try {
        await controller.removeLines(_trafficOverlayLines);
      } catch (_) {
        // Ya pudieron haberse borrado (p. ej. por clearLines() en un
        // redibujado en curso); no es un error real.
      }
    }

    final overlay = <Line>[];
    for (final segment in _trafficSegmentsFor(route)) {
      overlay.add(
        await controller.addLine(
          LineOptions(
            geometry: segment,
            lineColor: '#EA4335',
            lineWidth: 6,
            lineJoin: 'round',
          ),
        ),
      );
    }
    _trafficOverlayLines = overlay;
  }

  void _handleRouteLineTapped(Map<String, dynamic>? data) {
    final index = data?['routeIndex'] as int?;
    final destination = _destination;
    if (index == null || destination == null || index == _selectedRouteIndex) {
      return;
    }
    setState(() => _selectedRouteIndex = index);
    _drawRoutes(destination, _routeOptions, index);
  }

  void _selectRoute(int index) {
    final destination = _destination;
    if (destination == null || index == _selectedRouteIndex) return;
    setState(() => _selectedRouteIndex = index);
    _drawRoutes(destination, _routeOptions, index);
  }

  Future<void> _startNavigation() async {
    if (_destination == null || _routeOptions.isEmpty) return;
    // En Android 13+ hace falta este permiso para que se vea la
    // notificación fija del servicio en primer plano (sin eso, HyperOS y
    // otros Android pueden matar la navegación al apagar la pantalla).
    if (Platform.isAndroid) {
      await Permission.notification.request();
    }
    setState(() => _navigating = true);
  }

  Future<void> _stopNavigation() async {
    setState(() => _navigating = false);
    final controller = _mapController;
    final destination = _destination;
    if (controller == null || destination == null) return;
    await controller.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: _routeOptions[_selectedRouteIndex].points.first,
          bearing: 0,
          tilt: 0,
        ),
      ),
    );
    await _drawRoutes(destination, _routeOptions, _selectedRouteIndex);
  }

  /// Se llama al llegar de verdad al destino (no al cancelar a mano):
  /// termina la navegación igual que [_stopNavigation] y además muestra
  /// el resumen del viaje, estilo Waze.
  Future<void> _onArrived(TripSummary summary) async {
    await _stopNavigation();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => _TripSummarySheet(summary: summary),
    );
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchController.clear();
    setState(() {
      _suggestions = const [];
      _searchFailed = false;
      _noResults = false;
      _routeOptions = const [];
      _selectedRouteIndex = 0;
      _destination = null;
      _navigating = false;
      _errorMessage = null;
      _pickingFavorite = null;
      _stops = const [];
      _pickingStop = false;
    });
    _clearSuggestionMarkers();
    _mapController?.clearLines();
    _mapController?.clearCircles();
    _reportCircles = const [];
    _reportMarkerSymbols = const [];
    _trafficOverlayLines = const [];
    _drawReportMarkers(_reports);
  }

  LatLngBounds _boundsFor(List<LatLng> points) {
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;

    for (final point in points) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude < minLng) minLng = point.longitude;
      if (point.longitude > maxLng) maxLng = point.longitude;
    }

    return LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        MapLibreMap(
          styleString: mapStyleUrlFor(Theme.of(context).brightness),
          initialCameraPosition: const CameraPosition(
            target: _callaoFallback,
            zoom: 16,
            tilt: 55,
          ),
          myLocationEnabled: true,
          myLocationTrackingMode: MyLocationTrackingMode.trackingGps,
          myLocationRenderMode: MyLocationRenderMode.gps,
          compassEnabled: true,
          trackCameraPosition: true,
          onMapCreated: (controller) {
            _mapController = controller;
            controller.onCircleTapped.add(
              (circle) => _handleMapMarkerTapped(circle.data),
            );
            controller.onSymbolTapped.add(
              (symbol) => _handleMapMarkerTapped(symbol.data),
            );
            controller.onLineTapped.add(
              (line) => _handleRouteLineTapped(line.data),
            );
            _refreshReports();
            _reportsTimer = Timer.periodic(
              const Duration(seconds: 45),
              (_) => _refreshReports(),
            );
          },
        ),
        if (!_navigating)
          Positioned(
            top: 0,
            left: 12,
            right: 12,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Material(
                      color: Theme.of(context).colorScheme.surface,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: PopupMenuButton<String>(
                        icon: Icon(
                          Icons.menu_rounded,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                        onSelected: (value) {
                          switch (value) {
                            case 'offline':
                              _openOfflineMapsSheet(context);
                            case 'contraste':
                              SettingsService().setHighContrast(
                                !highContrastNotifier.value,
                              );
                            case 'apagar':
                              _confirmExit(context);
                          }
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: 'offline',
                            child: Text('Mapas sin conexión'),
                          ),
                          CheckedPopupMenuItem(
                            value: 'contraste',
                            checked: highContrastNotifier.value,
                            child: const Text('Alto contraste'),
                          ),
                          const PopupMenuItem(
                            value: 'apagar',
                            child: Text('Apagar'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(child: CameraAlertBanner()),
                  ],
                ),
              ),
            ),
          ),
        Positioned(
          left: 12,
          bottom: _navigating
              ? 24
              : (_routeOptions.isEmpty ? 200 : 150),
          child: SafeArea(child: const Speedometer()),
        ),
        if (!_navigating)
          Positioned(
            right: 16,
            bottom: _routeOptions.isEmpty ? 200 : 150,
            child: SafeArea(
              child: FloatingActionButton(
                heroTag: 'report',
                onPressed: () => _openReportSheet(context),
                child: const Icon(Icons.add_alert_rounded),
              ),
            ),
          ),
        if (_loadingRoute)
          const Positioned(
            top: 80,
            left: 0,
            right: 0,
            child: Center(child: CircularProgressIndicator()),
          ),
        if (_errorMessage != null && !_navigating)
          Positioned(
            bottom: 170,
            left: 24,
            right: 24,
            child: _ErrorBanner(message: _errorMessage!),
          ),
        if (_navigating)
          NavigationOverlay(
            key: ValueKey(_destination),
            initialRoute: _routeOptions[_selectedRouteIndex],
            destination: _destination!,
            destinationName: _searchController.text,
            mapController: _mapController!,
            onEnd: _stopNavigation,
            onArrived: _onArrived,
            avoidLocations: _closedRoadLocations(),
            waypoints: [for (final stop in _stops) stop.location],
            onReportRequested: (type) => _createReport(type, context),
          )
        else if (_routeOptions.isNotEmpty)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: _EtaCard(
              routes: _routeOptions,
              selectedIndex: _selectedRouteIndex,
              onSelect: _selectRoute,
              onStartNavigation: _startNavigation,
              onClose: _clearSearch,
              destinationName: _searchController.text,
              destination: _destination!,
              previewFromOtherOrigin: _originOverride != null,
              stopNames: [for (final stop in _stops) stop.name],
            ),
          )
        else
          _SearchSheet(
            controller: _searchController,
            focusNode: _searchFocusNode,
            onChanged: _onQueryChanged,
            onClear: _clearSearch,
            searching: _searching,
            listening: _listening,
            onToggleVoice: _toggleVoiceSearch,
            suggestions: _suggestions,
            searchFailed: _searchFailed,
            noResults: _noResults,
            onSuggestionTap: _onSuggestionTap,
            originName: _originOverride?.name,
            pickingOrigin: _pickingOrigin,
            onEditOrigin: _toggleOriginPicking,
            onResetOrigin: _resetOriginToGps,
            stops: _stops,
            pickingStop: _pickingStop,
            canAddStop: _stops.length < _maxStops,
            onAddStop: _toggleStopPicking,
            onRemoveStop: _removeStop,
            home: _home,
            work: _work,
            university: _university,
            pickingFavorite: _pickingFavorite,
            onFavoriteTap: _onFavoriteTap,
            recents: _recents,
            myLocation: _myLocation,
            onCategoryTap: _searchCategory,
          ),
      ],
    );
  }
}

/// Hoja inferior arrastrable con el buscador, los accesos rápidos
/// (Casa/Trabajo/Universidad) y el historial — como en Waze.
class _SearchSheet extends StatelessWidget {
  const _SearchSheet({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
    required this.searching,
    required this.listening,
    required this.onToggleVoice,
    required this.suggestions,
    required this.searchFailed,
    required this.noResults,
    required this.onSuggestionTap,
    required this.home,
    required this.work,
    required this.university,
    required this.pickingFavorite,
    required this.onFavoriteTap,
    required this.recents,
    required this.myLocation,
    required this.originName,
    required this.pickingOrigin,
    required this.onEditOrigin,
    required this.onResetOrigin,
    required this.stops,
    required this.pickingStop,
    required this.canAddStop,
    required this.onAddStop,
    required this.onRemoveStop,
    required this.onCategoryTap,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final bool searching;

  /// Si se está escuchando para buscar hablando (micrófono activo).
  final bool listening;
  final VoidCallback onToggleVoice;
  final List<PlaceSuggestion> suggestions;
  final bool searchFailed;
  final bool noResults;
  final ValueChanged<PlaceSuggestion> onSuggestionTap;
  final PlaceSuggestion? home;
  final PlaceSuggestion? work;
  final PlaceSuggestion? university;
  final _FavoriteKey? pickingFavorite;
  final ValueChanged<_FavoriteKey> onFavoriteTap;
  final List<PlaceSuggestion> recents;

  /// Posición aproximada del usuario, para mostrar a cuántos km está cada
  /// resultado (null si todavía no se consiguió).
  final LatLng? myLocation;

  /// Nombre del punto de partida elegido a mano, o null si se usa la
  /// posición GPS actual (punto de partida editable, función 9).
  final String? originName;
  final bool pickingOrigin;
  final VoidCallback onEditOrigin;
  final VoidCallback onResetOrigin;

  /// Paradas intermedias ya elegidas, en el orden en que se visitan
  /// (función 9).
  final List<PlaceSuggestion> stops;
  final bool pickingStop;
  final bool canAddStop;
  final VoidCallback onAddStop;
  final ValueChanged<int> onRemoveStop;

  /// Toca un ícono de categoría (Grifo, Comida, Farmacia, Cajero, Parqueo):
  /// busca lo más cercano de ese tipo.
  final ValueChanged<PoiCategory> onCategoryTap;

  /// Distancia en línea recta hasta [place], formateada como Waze
  /// ("850 m" o "6.4 km"), o null si no hay posición del usuario aún.
  String? _distanceTo(PlaceSuggestion place) {
    final from = myLocation;
    if (from == null) return null;
    final meters = Geolocator.distanceBetween(
      from.latitude,
      from.longitude,
      place.location.latitude,
      place.location.longitude,
    );
    if (meters < 1000) return '${meters.round()} m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.24,
      minChildSize: 0.16,
      maxChildSize: 0.68,
      snap: true,
      snapSizes: const [0.16, 0.24, 0.68],
      builder: (context, scrollController) {
        return Material(
          elevation: 8,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.onSurfaceVariant
                        .withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              if (pickingFavorite != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Busca y elige la ubicación para '
                    '"${_favoriteLabel(pickingFavorite!)}"',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (pickingOrigin)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Busca y elige tu punto de partida',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              else
                _OriginRow(
                  originName: originName,
                  onTap: onEditOrigin,
                  onReset: onResetOrigin,
                ),
              if (pickingStop)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Busca y elige una parada',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              else if (!pickingOrigin)
                _StopsRow(
                  stops: stops,
                  canAddStop: canAddStop,
                  onAdd: onAddStop,
                  onRemove: onRemoveStop,
                ),
              _SearchBar(
                controller: controller,
                focusNode: focusNode,
                onChanged: onChanged,
                onClear: onClear,
                searching: searching,
                listening: listening,
                onToggleVoice: onToggleVoice,
              ),
              const SizedBox(height: 16),
              if (suggestions.isNotEmpty)
                ...suggestions.map(
                  (suggestion) => ListTile(
                    leading: const Icon(Icons.place_outlined),
                    title: Text(suggestion.name, maxLines: 2),
                    trailing: _buildDistanceLabel(context, suggestion),
                    onTap: () => onSuggestionTap(suggestion),
                  ),
                )
              else if (searchFailed)
                const _SearchHint(
                  message:
                      'No se pudo buscar. Revisa tu conexión e intenta '
                      'de nuevo.',
                )
              else if (noResults)
                const _SearchHint(
                  message:
                      'Sin resultados. Prueba con menos palabras o el '
                      'nombre oficial del lugar.',
                )
              else ...[
                _FavoritesRow(
                  home: home,
                  work: work,
                  university: university,
                  onTap: onFavoriteTap,
                ),
                const SizedBox(height: 16),
                _CategoryRow(onTap: onCategoryTap),
                if (recents.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text(
                    'Recientes',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  ...recents.map(
                    (recent) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.history_rounded),
                      title: Text(
                        recent.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: _buildDistanceLabel(context, recent),
                      onTap: () => onSuggestionTap(recent),
                    ),
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }

  String _favoriteLabel(_FavoriteKey key) => switch (key) {
    _FavoriteKey.home => 'Casa',
    _FavoriteKey.work => 'Trabajo',
    _FavoriteKey.university => 'Universidad',
  };

  Widget? _buildDistanceLabel(BuildContext context, PlaceSuggestion place) {
    final distance = _distanceTo(place);
    if (distance == null) return null;
    return Text(
      distance,
      style: Theme.of(
        context,
      ).textTheme.bodyMedium?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Fila "Desde: ..." arriba del buscador, para elegir un punto de partida
/// distinto a la posición GPS actual (editable, estilo Waze/Google Maps).
class _OriginRow extends StatelessWidget {
  const _OriginRow({
    required this.originName,
    required this.onTap,
    required this.onReset,
  });

  final String? originName;
  final VoidCallback onTap;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              const Icon(
                Icons.radio_button_checked_rounded,
                size: 16,
                color: Colors.blue,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  originName ?? 'Tu ubicación',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              if (originName != null)
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  tooltip: 'Usar mi ubicación actual',
                  onPressed: onReset,
                )
              else
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Icon(
                    Icons.edit_outlined,
                    size: 16,
                    color: Colors.black45,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lista de paradas intermedias (si hay) + botón para añadir una más,
/// debajo de "Tu ubicación" (función 9: paradas intermedias).
class _StopsRow extends StatelessWidget {
  const _StopsRow({
    required this.stops,
    required this.canAddStop,
    required this.onAdd,
    required this.onRemove,
  });

  final List<PlaceSuggestion> stops;
  final bool canAddStop;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: .start,
      children: [
        if (stops.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (var i = 0; i < stops.length; i++)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.more_vert_rounded, size: 16),
                    label: Text(
                      stops[i].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onDeleted: () => onRemove(i),
                  ),
              ],
            ),
          ),
        if (canAddStop)
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onAdd,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.add_circle_outline_rounded,
                      size: 18,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Añadir parada',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _FavoritesRow extends StatelessWidget {
  const _FavoritesRow({
    required this.home,
    required this.work,
    required this.university,
    required this.onTap,
  });

  final PlaceSuggestion? home;
  final PlaceSuggestion? work;
  final PlaceSuggestion? university;
  final ValueChanged<_FavoriteKey> onTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _FavoriteButton(
            icon: Icons.home_rounded,
            label: 'Casa',
            color: const Color(0xFFF4511E),
            isSet: home != null,
            onTap: () => onTap(_FavoriteKey.home),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _FavoriteButton(
            icon: Icons.work_rounded,
            label: 'Trabajo',
            color: const Color(0xFF1A73E8),
            isSet: work != null,
            onTap: () => onTap(_FavoriteKey.work),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _FavoriteButton(
            icon: Icons.school_rounded,
            label: 'Universidad',
            color: const Color(0xFF8E24AA),
            isSet: university != null,
            onTap: () => onTap(_FavoriteKey.university),
          ),
        ),
      ],
    );
  }
}

class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.isSet,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool isSet;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: .min,
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(height: 4),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                isSet ? 'Ir' : 'Elegir',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fila de íconos de categoría (Grifo, Comida, Farmacia, Cajero, Parqueo),
/// estilo Waze/Google Maps: buscan lo más cercano de ese tipo con un solo
/// toque, sin escribir nada.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.onTap});

  final ValueChanged<PoiCategory> onTap;

  static const _icons = {
    PoiCategory.fuel: Icons.local_gas_station_rounded,
    PoiCategory.restaurant: Icons.restaurant_rounded,
    PoiCategory.pharmacy: Icons.local_pharmacy_rounded,
    PoiCategory.atm: Icons.local_atm_rounded,
    PoiCategory.parking: Icons.local_parking_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final category in PoiCategory.values)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: _CategoryButton(
                icon: _icons[category]!,
                label: category.label,
                onTap: () => onTap(category),
              ),
            ),
        ],
      ),
    );
  }
}

class _CategoryButton extends StatelessWidget {
  const _CategoryButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Material(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            mainAxisSize: .min,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 4),
              Text(
                label,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
    required this.searching,
    required this.listening,
    required this.onToggleVoice,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final bool searching;
  final bool listening;
  final VoidCallback onToggleVoice;

  @override
  Widget build(BuildContext context) {
    final showClear = !searching && controller.text.isNotEmpty;

    return Material(
      color: Theme.of(context).colorScheme.primaryContainer.withValues(
        alpha: 0.4,
      ),
      borderRadius: BorderRadius.circular(16),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: listening ? 'Escuchando…' : '¿A dónde quieres ir?',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: searching
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : showClear
              ? IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: onClear,
                )
              : IconButton(
                  icon: Icon(
                    listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                    color: listening ? Colors.red : null,
                  ),
                  tooltip: listening
                      ? 'Detener micrófono'
                      : 'Buscar hablando',
                  onPressed: onToggleVoice,
                ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
      ),
    );
  }
}

class _SearchHint extends StatelessWidget {
  const _SearchHint({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(message, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          message,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onErrorContainer,
          ),
        ),
      ),
    );
  }
}

/// Comparte el destino y la hora estimada de llegada (por ejemplo, por
/// WhatsApp) usando el menú nativo de compartir del teléfono.
void _shareTrip(String destinationName, LatLng destination, Duration duration) {
  final arrival = DateTime.now().add(duration);
  final hh = arrival.hour.toString().padLeft(2, '0');
  final mm = arrival.minute.toString().padLeft(2, '0');
  final mapsUrl =
      'https://www.google.com/maps/search/?api=1&query=${destination.latitude},${destination.longitude}';
  SharePlus.instance.share(
    ShareParams(
      text:
          'Voy en camino a $destinationName con RutaClara. '
          'Llego aprox. a las $hh:$mm.\n$mapsUrl',
    ),
  );
}

class _EtaCard extends StatelessWidget {
  const _EtaCard({
    required this.routes,
    required this.selectedIndex,
    required this.onSelect,
    required this.onStartNavigation,
    required this.onClose,
    required this.destinationName,
    required this.destination,
    required this.previewFromOtherOrigin,
    required this.stopNames,
  });

  final List<RouteResult> routes;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onStartNavigation;
  final VoidCallback onClose;
  final String destinationName;
  final LatLng destination;

  /// Si la ruta se calculó desde un punto de partida elegido a mano (no
  /// desde el GPS actual): ahí solo mostramos una vista previa, no se
  /// puede "Iniciar" navegación porque el usuario no está parado ahí.
  final bool previewFromOtherOrigin;

  /// Nombres de las paradas intermedias, en el orden en que se visitan.
  final List<String> stopNames;

  @override
  Widget build(BuildContext context) {
    final route = routes[selectedIndex];
    final arrival = DateTime.now().add(route.duration);
    final minutes = route.duration.inMinutes;
    final hh = arrival.hour.toString().padLeft(2, '0');
    final mm = arrival.minute.toString().padLeft(2, '0');

    return SafeArea(
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: .min,
            children: [
              Row(
                mainAxisAlignment: .spaceBetween,
                children: [
                  Text(
                    'Tu ruta',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Elegir otro destino',
                    onPressed: onClose,
                  ),
                ],
              ),
              if (stopNames.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final name in stopNames)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.more_vert_rounded, size: 14),
                        label: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ],
              if (routes.length > 1) ...[
                _RouteOptionsRow(
                  routes: routes,
                  selectedIndex: selectedIndex,
                  onSelect: onSelect,
                ),
                const SizedBox(height: 12),
              ],
              Row(
                crossAxisAlignment: .start,
                mainAxisAlignment: .spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '$minutes min',
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            if (routes.length > 1 && selectedIndex == 0) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'Mejor ruta',
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onPrimaryContainer,
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (route.mainRoadNames.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              'Por ${route.mainRoadNames.join(", ")}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: .end,
                    children: [
                      Text(
                        '${route.distanceKm.toStringAsFixed(1)} km',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        'Llega $hh:$mm',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (previewFromOtherOrigin)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Vista previa desde otro punto de partida: '
                          'vuelve a "Tu ubicación" para poder navegar.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                        ),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: previewFromOtherOrigin
                          ? null
                          : onStartNavigation,
                      icon: const Icon(Icons.navigation_rounded),
                      label: const Text('Iniciar'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    onPressed: () => _shareTrip(
                      destinationName,
                      destination,
                      route.duration,
                    ),
                    tooltip: 'Compartir viaje',
                    icon: const Icon(Icons.share_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteOptionsRow extends StatelessWidget {
  const _RouteOptionsRow({
    required this.routes,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<RouteResult> routes;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: routes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final selected = index == selectedIndex;
          final minutes = routes[index].duration.inMinutes;
          return ChoiceChip(
            label: Text(
              index == 0 ? 'Más rápida · $minutes min' : '$minutes min',
            ),
            selected: selected,
            onSelected: (_) => onSelect(index),
          );
        },
      ),
    );
  }
}

/// Hoja que aparece al llegar de verdad al destino (no al cancelar a
/// mano), con el resumen del viaje, estilo Waze.
class _TripSummarySheet extends StatelessWidget {
  const _TripSummarySheet({required this.summary});

  final TripSummary summary;

  @override
  Widget build(BuildContext context) {
    final minutes = summary.duration.inMinutes;
    final distanceText = summary.distanceKm < 1
        ? '${summary.distanceMeters.round()} m'
        : '${summary.distanceKm.toStringAsFixed(1)} km';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          mainAxisSize: .min,
          children: [
            Icon(
              Icons.flag_circle_rounded,
              size: 48,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 8),
            Text('¡Llegaste!', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: .spaceAround,
              children: [
                _TripStat(label: 'Distancia', value: distanceText),
                _TripStat(label: 'Tiempo', value: '$minutes min'),
                _TripStat(
                  label: 'Vel. promedio',
                  value: '${summary.averageSpeedKmh.round()} km/h',
                ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TripStat extends StatelessWidget {
  const _TripStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _PermissionMessage extends StatelessWidget {
  const _PermissionMessage({
    required this.icon,
    required this.title,
    required this.message,
    required this.onRetry,
  });

  final IconData icon;
  final String title;
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: .center,
          children: [
            Icon(icon, size: 64, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 16),
            Text(
              title,
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton(onPressed: onRetry, child: const Text('Reintentar')),
          ],
        ),
      ),
    );
  }
}
