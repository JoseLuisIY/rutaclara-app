import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

/// Hoja para descargar el mapa de la zona que se está viendo, para usarla
/// sin conexión a internet (función 6 del proyecto). Usa el manejador de
/// mapas sin conexión que ya trae MapLibre, así que no hace falta ningún
/// servidor ni paquete nuevo: solo guarda en el teléfono los mismos tiles
/// gratis de OpenFreeMap que ya usa el mapa en vivo.
class OfflineMapsSheet extends StatefulWidget {
  const OfflineMapsSheet({
    super.key,
    required this.mapController,
    required this.styleUrl,
  });

  final MapLibreMapController mapController;

  /// El estilo que el mapa en vivo está usando ahora mismo (claro u
  /// oscuro, según el modo noche automático): debe coincidir para que
  /// las vías descargadas se vean igual que en el mapa en vivo.
  final String styleUrl;

  @override
  State<OfflineMapsSheet> createState() => _OfflineMapsSheetState();
}

class _OfflineMapsSheetState extends State<OfflineMapsSheet> {
  List<OfflineRegion> _regions = const [];
  bool _loading = true;
  bool _downloading = false;
  double _progress = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadRegions();
  }

  Future<void> _loadRegions() async {
    setState(() => _loading = true);
    try {
      final regions = await getListOfRegions();
      if (mounted) setState(() => _regions = regions);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo leer los mapas guardados');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _downloadVisibleArea() async {
    final name = await _askRegionName();
    if (name == null || name.trim().isEmpty) return;

    final bounds = await widget.mapController.getVisibleRegion();
    final zoom = widget.mapController.cameraPosition?.zoom ?? 14;

    setState(() {
      _downloading = true;
      _progress = 0;
      _error = null;
    });

    try {
      await downloadOfflineRegion(
        OfflineRegionDefinition(
          bounds: bounds,
          mapStyleUrl: widget.styleUrl,
          minZoom: (zoom - 2).clamp(0, 20),
          maxZoom: (zoom + 2).clamp(0, 20),
        ),
        metadata: {'name': name.trim()},
        onEvent: (status) {
          if (status is InProgress && mounted) {
            setState(() => _progress = status.progress);
          }
        },
      );
      await _loadRegions();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo descargar esta zona. Revisa tu conexión.');
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<String?> _askRegionName() async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nombre para esta zona'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ej. Callao centro'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Descargar'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteRegion(OfflineRegion region) async {
    try {
      await deleteOfflineRegion(region.id);
      await _loadRegions();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo borrar ese mapa');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              'Mapas sin conexión',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Descarga la zona que se ve ahora en el mapa para usarla '
              'sin internet (acércate o aléjate antes de descargar para '
              'elegir cuánta área guardar).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            if (_error != null) ...[
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 8),
            ],
            if (_downloading)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    LinearProgressIndicator(value: _progress),
                    const SizedBox(height: 4),
                    Text('Descargando… ${(_progress * 100).round()}%'),
                  ],
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _downloading ? null : _downloadVisibleArea,
                icon: const Icon(Icons.download_rounded),
                label: const Text('Descargar esta zona'),
              ),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_regions.isEmpty)
              const Text('Todavía no descargaste ninguna zona.')
            else
              ...[
                Text(
                  'Zonas guardadas',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final region in _regions)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.map_rounded),
                    title: Text(
                      (region.metadata['name'] as String?) ?? 'Zona sin nombre',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      tooltip: 'Borrar',
                      onPressed: () => _deleteRegion(region),
                    ),
                  ),
              ],
          ],
        ),
      ),
    );
  }
}
