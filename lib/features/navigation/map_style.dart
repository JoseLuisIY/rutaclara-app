import 'dart:ui' show Brightness;

/// Estilos de mapa gratuitos, sin API key, provistos por OpenFreeMap.
/// https://openfreemap.org — sin límite de uso, ideal para la regla
/// "cero pagos" del proyecto. "bright" tiene colores más vivos (parecido
/// a Google Maps) que el "liberty" por defecto, más gris/neutro.
///
/// Se usan tanto para el mapa en vivo como para los mapas descargados sin
/// conexión: deben ser el mismo estilo para que coincidan las vías.
const mapStyleUrlLight = 'https://tiles.openfreemap.org/styles/bright';

/// Estilo oscuro, para el modo noche automático: así no solo cambian los
/// botones y tarjetas, también el mapa en sí.
///
/// No es el estilo "dark" de OpenFreeMap tal cual (`assets/map_styles/
/// dark.json` es una copia local, con 24 colores de ese mismo estilo
/// retocados): el original usa gris casi negro para todo (calles,
/// edificios, nombres de calle) sobre un fondo casi negro, pensado como
/// un mapa decorativo, no para manejar de noche — en la práctica se veía
/// casi todo negro, sin poder leer nombres de calles ni distinguir
/// edificios de la nada. Se le subió el contraste a lo importante para
/// navegar (vías principales en ámbar/dorado, como Google Maps de noche,
/// edificios en gris claro, nombres de calle y de lugar legibles) y se
/// dejó todo lo demás igual (mismos tiles, sprite y letras gratis de
/// OpenFreeMap — sigue sin costar nada ni necesitar API key). Al ser un
/// archivo local, si OpenFreeMap cambia su estilo "dark" más adelante,
/// el nuestro no cambia solo; si algún día no se ve bien, hay que volver
/// a ajustarlo a mano.
const mapStyleUrlDark = 'assets/map_styles/dark.json';

/// Elige el estilo según el modo claro/oscuro del celular (`ThemeMode.
/// system` en `main.dart` ya sigue el ajuste de "Tema oscuro" de Android,
/// que en HyperOS y la mayoría de Android puede además activarse solo de
/// noche): así el mapa cambia de color automáticamente con el resto de
/// la app, sin ningún ajuste nuevo que tocar.
String mapStyleUrlFor(Brightness brightness) =>
    brightness == Brightness.dark ? mapStyleUrlDark : mapStyleUrlLight;
