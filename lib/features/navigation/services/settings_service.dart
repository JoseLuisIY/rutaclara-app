import 'package:material_ui/material_ui.dart' show ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';

/// Si el modo de alto contraste está activo ahora mismo. `main.dart` lo
/// escucha para redibujar el tema con más contraste; el menú de
/// RutaClara lo cambia al tocar la opción correspondiente.
final highContrastNotifier = ValueNotifier<bool>(false);

/// Preferencias de accesibilidad y apariencia, guardadas en el propio
/// celular con `shared_preferences` (sin servidor, sin costo), igual que
/// los favoritos.
class SettingsService {
  static const _highContrastKey = 'high_contrast_enabled';

  /// Carga el valor guardado y actualiza [highContrastNotifier]. Se
  /// llama una sola vez, al abrir la app.
  Future<void> loadHighContrast() async {
    final prefs = await SharedPreferences.getInstance();
    highContrastNotifier.value = prefs.getBool(_highContrastKey) ?? false;
  }

  Future<void> setHighContrast(bool enabled) async {
    highContrastNotifier.value = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_highContrastKey, enabled);
  }
}
