import 'dart:ui' show Brightness;

/// Estilos de mapa gratuitos, sin API key, provistos por OpenFreeMap.
/// https://openfreemap.org — sin límite de uso, ideal para la regla
/// "cero pagos" del proyecto. "bright" tiene colores más vivos (parecido
/// a Google Maps) que el "liberty" por defecto, más gris/neutro.
///
/// Se usan tanto para el mapa en vivo como para los mapas descargados sin
/// conexión: deben ser el mismo estilo para que coincidan las vías.
const mapStyleUrlLight = 'https://tiles.openfreemap.org/styles/bright';

/// Estilo oscuro (fondo casi negro), para el modo noche automático: así
/// no solo cambian los botones y tarjetas, también el mapa en sí.
const mapStyleUrlDark = 'https://tiles.openfreemap.org/styles/dark';

/// Elige el estilo según el modo claro/oscuro del celular (`ThemeMode.
/// system` en `main.dart` ya sigue el ajuste de "Tema oscuro" de Android,
/// que en HyperOS y la mayoría de Android puede además activarse solo de
/// noche): así el mapa cambia de color automáticamente con el resto de
/// la app, sin ningún ajuste nuevo que tocar.
String mapStyleUrlFor(Brightness brightness) =>
    brightness == Brightness.dark ? mapStyleUrlDark : mapStyleUrlLight;
