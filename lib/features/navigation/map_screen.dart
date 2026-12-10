import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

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
        _PermissionState.granted => const _Map3D(),
      },
    );
  }
}

class _Map3D extends StatelessWidget {
  const _Map3D();

  @override
  Widget build(BuildContext context) {
    return MapLibreMap(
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
