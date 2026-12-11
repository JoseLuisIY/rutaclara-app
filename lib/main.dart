import 'package:material_ui/material_ui.dart';

import 'features/navigation/map_screen.dart';
import 'features/navigation/services/settings_service.dart';

void main() {
  SettingsService().loadHighContrast();
  runApp(const RutaClaraApp());
}

class RutaClaraApp extends StatelessWidget {
  const RutaClaraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: highContrastNotifier,
      builder: (context, highContrast, _) {
        // `contrastLevel` en 1.0 genera una paleta de más contraste
        // (texto más oscuro/marcado, bordes más definidos) a partir del
        // mismo color base, para quien lo necesite (función de
        // accesibilidad del producto).
        final contrastLevel = highContrast ? 1.0 : 0.0;
        return MaterialApp(
          title: 'RutaClara',
          debugShowCheckedModeBanner: false,
          themeMode: ThemeMode.system,
          theme: ThemeData(
            colorScheme: .fromSeed(
              seedColor: const Color(0xFF1967D2),
              brightness: Brightness.light,
              contrastLevel: contrastLevel,
            ),
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            colorScheme: .fromSeed(
              seedColor: const Color(0xFF1967D2),
              brightness: Brightness.dark,
              contrastLevel: contrastLevel,
            ),
            useMaterial3: true,
          ),
          home: const MapScreen(),
        );
      },
    );
  }
}
