import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import 'models/place_suggestion.dart';
import 'models/route_result.dart';
import 'services/geocoding_service.dart';
import 'services/routing_service.dart';
import 'widgets/camera_alert_banner.dart';
import 'widgets/speedometer.dart';

/// Estilo de mapa gratuito, sin API key, provisto por OpenFreeMap.
/// https://openfreemap.org — sin límite de uso, ideal para la regla
/// "cero pagos" del proyecto. "bright" tiene colores más vivos (parecido
/// a Google Maps) que el "liberty" por defecto, más gris/neutro.
const _mapStyleUrl = 'https://tiles.openfreemap.org/styles/bright';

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

class _NavigationMap extends StatefulWidget {
  const _NavigationMap();

  @override
  State<_NavigationMap> createState() => _NavigationMapState();
}

class _NavigationMapState extends State<_NavigationMap> {
  final _geocodingService = GeocodingService();
  final _routingService = RoutingService();
  final _searchController = TextEditingController();

  MapLibreMapController? _mapController;
  Timer? _debounce;
  List<PlaceSuggestion> _suggestions = const [];
  List<Circle> _suggestionCircles = const [];
  List<Symbol> _suggestionSymbols = const [];
  List<RouteResult> _routeOptions = const [];
  int _selectedRouteIndex = 0;
  LatLng? _destination;
  bool _loadingRoute = false;
  bool _searching = false;
  bool _searchFailed = false;
  bool _noResults = false;
  String? _errorMessage;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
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

  Future<void> _onSuggestionTap(PlaceSuggestion suggestion) async {
    setState(() {
      _suggestions = const [];
      _loadingRoute = true;
      _errorMessage = null;
    });
    await _clearSuggestionMarkers();
    _searchController.text = suggestion.name;

    try {
      final position = await Geolocator.getCurrentPosition();
      final origin = LatLng(position.latitude, position.longitude);
      final routes = await _routingService.getRoutes(
        origin,
        suggestion.location,
      );
      await _drawRoutes(suggestion.location, routes, 0);
      if (mounted) {
        setState(() {
          _routeOptions = routes;
          _selectedRouteIndex = 0;
          _destination = suggestion.location;
        });
      }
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

  void _handleSuggestionMarkerTapped(Map<String, dynamic>? data) {
    final index = data?['suggestionIndex'] as int?;
    if (index != null && index < _suggestions.length) {
      _onSuggestionTap(_suggestions[index]);
    }
  }

  /// Dibuja todas las rutas calculadas: la elegida resaltada en azul y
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
        lineColor: '#1A73E8',
        lineWidth: 5,
      ),
      {'routeIndex': selectedIndex},
    );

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
      _errorMessage = null;
    });
    _clearSuggestionMarkers();
    _mapController?.clearLines();
    _mapController?.clearCircles();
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
          styleString: _mapStyleUrl,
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
              (circle) => _handleSuggestionMarkerTapped(circle.data),
            );
            controller.onSymbolTapped.add(
              (symbol) => _handleSuggestionMarkerTapped(symbol.data),
            );
            controller.onLineTapped.add(
              (line) => _handleRouteLineTapped(line.data),
            );
          },
        ),
        Positioned(
          left: 12,
          bottom: _routeOptions.isEmpty ? 24 : 150,
          child: SafeArea(child: const Speedometer()),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                _SearchBar(
                  controller: _searchController,
                  onChanged: _onQueryChanged,
                  onClear: _clearSearch,
                  searching: _searching,
                ),
                const SizedBox(height: 8),
                const CameraAlertBanner(),
                if (_suggestions.isNotEmpty)
                  _SuggestionsList(
                    suggestions: _suggestions,
                    onTap: _onSuggestionTap,
                  )
                else if (_searchFailed)
                  const _SearchHint(
                    message:
                        'No se pudo buscar. Revisa tu conexión e intenta '
                        'de nuevo.',
                  )
                else if (_noResults)
                  const _SearchHint(
                    message:
                        'Sin resultados. Prueba con menos palabras o el '
                        'nombre oficial del lugar.',
                  ),
              ],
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
        if (_errorMessage != null)
          Positioned(
            bottom: 24,
            left: 24,
            right: 24,
            child: _ErrorBanner(message: _errorMessage!),
          ),
        if (_routeOptions.isNotEmpty)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: _EtaCard(
              routes: _routeOptions,
              selectedIndex: _selectedRouteIndex,
              onSelect: _selectRoute,
            ),
          ),
      ],
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.onChanged,
    required this.onClear,
    required this.searching,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final showClear = !searching && controller.text.isNotEmpty;

    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(16),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        decoration: InputDecoration(
          hintText: '¿A dónde quieres ir?',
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
              : null,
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
    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(message, style: Theme.of(context).textTheme.bodySmall),
      ),
    );
  }
}

class _SuggestionsList extends StatelessWidget {
  const _SuggestionsList({required this.suggestions, required this.onTap});

  final List<PlaceSuggestion> suggestions;
  final ValueChanged<PlaceSuggestion> onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 240),
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: suggestions.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final suggestion = suggestions[index];
            return ListTile(
              leading: const Icon(Icons.place_outlined),
              title: Text(suggestion.name, maxLines: 2),
              onTap: () => onTap(suggestion),
            );
          },
        ),
      ),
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

class _EtaCard extends StatelessWidget {
  const _EtaCard({
    required this.routes,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<RouteResult> routes;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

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
              if (routes.length > 1) ...[
                _RouteOptionsRow(
                  routes: routes,
                  selectedIndex: selectedIndex,
                  onSelect: onSelect,
                ),
                const SizedBox(height: 12),
              ],
              Row(
                mainAxisAlignment: .spaceBetween,
                children: [
                  _EtaStat(label: 'Llegada', value: '$hh:$mm'),
                  _EtaStat(label: 'Duración', value: '$minutes min'),
                  _EtaStat(
                    label: 'Distancia',
                    value: '${route.distanceKm.toStringAsFixed(1)} km',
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

class _EtaStat extends StatelessWidget {
  const _EtaStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value, style: Theme.of(context).textTheme.titleMedium),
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
