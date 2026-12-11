# RutaClara

App de navegación GPS (Android primero, iOS después) que busca superar a Waze
en guía de carriles, control de velocidad y alertas de lugares cerrados.
Construida por un equipo senior simulado (arquitecto, dev móvil, UX) guiando a
un estudiante de 2do ciclo de Ingeniería de Sistemas — cada decisión técnica
se explica en términos simples en la conversación, no solo aquí.

**Este archivo se actualiza cada vez que termina una fase.** Antes de empezar
a trabajar, léelo para saber en qué fase vamos y qué reglas no romper.

## Regla de oro: CERO PAGOS MENSUALES

- Nada de suscripciones mensuales a herramientas, APIs, servidores o apps de
  diseño.
- Único gasto aceptado: pago único de Google Play (~$25) al publicar.
- Mapas, rutas, búsqueda y backend: solo opciones open source o planes
  gratis sin tarjeta de crédito. Nada de servidores propios de pago.
- Diseño: solo widgets de Flutter, Material Icons, Google Fonts, íconos open
  source.
- **Si algo puede llegar a costar dinero en algún momento, se avisa ANTES**,
  se explica por qué y se da una alternativa gratis. Ya avisado: publicar en
  iOS requerirá una Apple Developer Account (USD 99/año) — no es para ahora,
  es para cuando activemos la fase de iOS.

## Cómo se trabaja

- **100% en la nube.** El usuario no instala nada en su PC. El código vive en
  GitHub (`JoseLuisIY/rutaclara-app`, público) y el APK se compila con
  GitHub Actions en cada push a `main`.
- Primero una versión simple que funcione, después se mejora. Se avanza
  **fase por fase, en pasos chicos**, preguntando antes de pasar a la
  siguiente.
- Al terminar cada paso: decir exactamente qué probar en el celular y qué
  resultado se debería ver.
- Explicar cada decisión técnica de forma simple (el usuario es principiante).

## Celular de pruebas

**Xiaomi Redmi Note 15**, Android con HyperOS, gama media. Pero la app debe
funcionar en **cualquier Android 8+ (gama baja, media o alta)** y, más
adelante, en iPhone — no se programa nada "amarrado" solo a este celular.

Atención especial a HyperOS: cierra apps en segundo plano agresivamente →
cuando lleguemos a navegación en curso, hace falta foreground service +
notificación persistente, y explicarle al usuario qué permisos activar
(inicio automático, sin restricción de batería, ubicación "permitir siempre").

**[x] Ya construido** (Fase 4c): mientras se navega, el GPS corre como
servicio en primer plano con una notificación fija ("RutaClara está
navegando"), para que Android (y HyperOS en particular) no mate la
navegación al apagar la pantalla o cambiar de app. Esto solo se activa
durante la navegación — el resto del tiempo (solo viendo el mapa) no hay
servicio en primer plano ni notificación. Pendiente de confirmar en el
Redmi: que la navegación (voz, cámara, carriles) siga funcionando con la
pantalla apagada. Si en HyperOS se sigue cortando, falta explicarle al
usuario cómo activar "inicio automático" y quitarle la restricción de
batería a RutaClara (eso ya no se puede hacer solo con código, es un
ajuste manual del celular).

## Zona piloto y expansión

Callao → Lima Metropolitana → todo Perú → internacional.

- Al inicio, datos de OpenStreetMap acotados a Lima + Callao (liviano).
- Diseño desde el día 1 pensado para multi-región: nada de datos "amarrados"
  a Lima en el código — configuración por región (idioma, moneda, unidades,
  límites de velocidad y reglas de tránsito por país).
- Textos en español primero, preparados para i18n (traducir después).
- Vías clave del Callao a revisar en OSM (`turn:lanes`, `maxspeed`): Av.
  Faucett, Av. Colonial, Av. Argentina, Av. La Marina, Av. Gambetta, Costa
  Verde, salida al aeropuerto.

## Stack técnico (y por qué)

| Pieza | Elegido | Por qué |
|---|---|---|
| Framework | Flutter (Android + iOS desde el día 1 en el código, Android primero en builds) | Un solo código, motor propio (Impeller) para fps estables en gama media |
| Mapa 3D | MapLibre GL (`maplibre_gl`) | Motor nativo real, edificios 3D, sin API key, open source |
| Tiles | OpenFreeMap (`tiles.openfreemap.org`) | Gratis sin límite, sin key, sin tarjeta |
| Datos de carriles/velocidad | Tags de OpenStreetMap (`lanes`, `turn:lanes`, `maxspeed`), entregados por Valhalla (`turn_lanes: true`) | Única fuente abierta y gratis con ese detalle |
| Ruteo | Valhalla (demo público al inicio, autohospedado gratis más adelante) | Único de los 3 motores libres con guía nativa a nivel de carril |
| Búsqueda/geocoding | Nominatim | Gratis, basado en OSM |
| Radares/cámaras/peajes | Overpass API (consulta de datos de OSM) | Gratis, sin key; mismos tags que usa toda la comunidad OSM |
| Backend de reportes | Supabase (plan gratis) | Postgres con API REST automática, sin SDK ni servidor propio |
| GPS | `geolocator` | Multiplataforma, maneja permisos Android/iOS |
| Permiso de notificaciones (Android 13+) | `permission_handler` | Para que se vea la notificación fija del servicio en primer plano durante la navegación |
| Compartir viaje | `share_plus` | Abre el menú nativo de compartir (WhatsApp y otros), sin integrarse a ningún servicio de pago |
| Voz (guía de carriles/maniobras) | `flutter_tts` | Usa el motor de texto a voz que ya trae el teléfono, sin servidor ni costo |
| Buscar hablando (micrófono) | `speech_to_text` | Usa el reconocimiento de voz que ya trae el teléfono, sin servidor ni costo |
| Página de "viaje en vivo" (web, sin la app) | HTML/JS estático + MapLibre GL JS + GitHub Pages | Gratis, sin servidor propio; lee la posición directo de Supabase |
| CI/CD | GitHub Actions (`build-apk.yml`) | Compila, analiza, testea y publica el APK en cada push |

Firma de los APK: fija y guardada en 4 GitHub Secrets (`ANDROID_KEYSTORE_*`),
para que las actualizaciones instalen encima sin pedir desinstalar. Si no
hay secrets configurados, cae de vuelta a la firma de debug (para builds
locales).

minSdk Android: 24 (lo exige `maplibre_gl`; igual cubre Android 8+ de sobra).
JDK 21, Flutter 3.50.2 (stable).

## Backend de reportes (Supabase) — pendiente de crear

Los reportes de la comunidad (función 5) necesitan guardarse en un solo
lugar compartido por todos los que usan la app (no solo en tu celular).
Para eso usamos **Supabase**, que tiene un plan gratis para siempre (sin
tarjeta de crédito) con una base de datos Postgres y una API lista para
usar. Esto hay que crearlo una sola vez:

1. Entra a **supabase.com** → "Start your project" → crea una cuenta
   gratis (con Google o con correo).
2. "New project": nombre `rutaclara`, elige una contraseña para la base de
   datos (guárdala, no se la pases a Claude) y la región más cercana a
   Perú que ofrezca. Espera ~2 minutos a que se cree.
3. En el menú lateral, entra a **SQL Editor** → "New query", pega esto y
   dale "Run":

   ```sql
   create extension if not exists pgcrypto;

   create table public.reports (
     id uuid primary key default gen_random_uuid(),
     type text not null check (type in ('traffic','accident','police','pothole','closed_road','vehicle_breakdown','animal_on_road','object_on_road')),
     lat double precision not null,
     lon double precision not null,
     confirmations int not null default 0,
     created_at timestamptz not null default now(),
     expires_at timestamptz not null default (now() + interval '3 hours')
   );

   alter table public.reports enable row level security;

   create policy "Cualquiera puede ver reportes vigentes"
     on public.reports for select
     using (expires_at > now());

   create policy "Cualquiera puede crear reportes"
     on public.reports for insert
     with check (true);

   create or replace function public.confirm_report(report_id uuid)
   returns void
   language sql
   security definer
   as $$
     update public.reports
     set confirmations = confirmations + 1,
         expires_at = greatest(expires_at, now() + interval '30 minutes')
     where id = report_id;
   $$;

   grant execute on function public.confirm_report(uuid) to anon;

   create table public.live_trips (
     id uuid primary key default gen_random_uuid(),
     lat double precision not null,
     lon double precision not null,
     destination_name text,
     updated_at timestamptz not null default now(),
     expires_at timestamptz not null default (now() + interval '4 hours')
   );

   alter table public.live_trips enable row level security;
   -- A propósito, sin ninguna política de lectura/escritura directa:
   -- nadie puede leer ni escribir esta tabla por la API normal, ni con
   -- la "anon key" pública (eso evitaría que cualquiera con esa llave
   -- liste la ubicación en vivo de todas las personas). Solo se puede
   -- entrar por las dos funciones de abajo, que exigen el id exacto del
   -- viaje (un código al azar, imposible de adivinar).

   create or replace function public.start_or_update_live_trip(
     trip_id uuid,
     trip_lat double precision,
     trip_lon double precision,
     trip_destination text
   )
   returns uuid
   language plpgsql
   security definer
   as $$
   declare
     resolved_id uuid;
   begin
     if trip_id is null then
       resolved_id := gen_random_uuid();
       insert into public.live_trips (id, lat, lon, destination_name)
       values (resolved_id, trip_lat, trip_lon, trip_destination);
     else
       resolved_id := trip_id;
       insert into public.live_trips (id, lat, lon, destination_name)
       values (resolved_id, trip_lat, trip_lon, trip_destination)
       on conflict (id) do update
         set lat = trip_lat, lon = trip_lon, destination_name = trip_destination,
             updated_at = now(), expires_at = now() + interval '4 hours';
     end if;
     return resolved_id;
   end;
   $$;

   grant execute on function public.start_or_update_live_trip(
     uuid, double precision, double precision, text
   ) to anon;

   create or replace function public.get_live_trip(trip_id uuid)
   returns table (
     lat double precision,
     lon double precision,
     destination_name text,
     updated_at timestamptz
   )
   language sql
   security definer
   as $$
     select lat, lon, destination_name, updated_at
     from public.live_trips
     where id = trip_id and expires_at > now();
   $$;

   grant execute on function public.get_live_trip(uuid) to anon;
   ```

4. Ve a **Settings → API**. Copia dos cosas: **Project URL** (algo como
   `https://xxxxx.supabase.co`) y la **anon public key** (una clave
   larga). Esto **no es una contraseña secreta** — está hecho para ir
   dentro de apps de celular, la seguridad real la dan las reglas que
   acabamos de crear — así que se puede pasar por chat sin problema.
5. Pásame esos dos datos y yo los conecto en el código
   (`lib/features/navigation/services/supabase_config.dart`) y en la
   página de "viaje en vivo" (`docs/live/index.html`, ver más abajo).

Mientras esto no esté hecho, el botón de reportar funciona en la app pero
no guarda nada (no se pierde información, solo falta conectarlo); lo
mismo pasa con "Compartir viaje en vivo" (Fase 4, más abajo).

### Página "viaje en vivo" — pendiente de activar GitHub Pages

"Compartir viaje en vivo" manda un link que cualquiera puede abrir en su
navegador (sin instalar la app) para ver el punto moverse en un mapa. Esa
página ya está lista en el repo (`docs/live/index.html`), pero para que
el link funcione hace falta prender **GitHub Pages** una sola vez (gratis,
sin tarjeta): yo no puedo activarlo por ti porque el proxy que uso para
GitHub no deja tocar los ajustes del repositorio (como pasa también con
los Secrets). Son 3 clics:

1. En el repo, **Settings → Pages**.
2. En "Build and deployment", en "Source" elige **Deploy from a branch**.
3. En "Branch" elige **main** y la carpeta **/docs**, y le das **Save**.

GitHub tarda 1-2 minutos en publicarla. Después de eso (y de conectar
Supabase), el link que comparte la app
(`https://joseluisiy.github.io/rutaclara-app/live/?id=...`) ya funciona
solo.

## Las 9 funciones del producto (se construyen por fases, no todas juntas)

1. Navegación turn-by-turn con vista 3D real del cruce (carriles en
   perspectiva, flecha que "pinta" el carril correcto).
2. Guía de carriles anticipada (avisos a 800 m, 400 m y 150 m, por voz y en
   pantalla).
3. Velocímetro con límite de la vía (rojo + vibración si te pasas; radares y
   zonas escolares).
4. Modo "cruce complicado" (vista ampliada 3D de intercambios viales tipo
   Vía Expresa / óvalos de Lima).
5. Reportes de la comunidad estilo Waze (tráfico, accidente, policía, hueco)
   con confirmación de otros usuarios.
6. Mapas offline de la ciudad.
7. Rendimiento: 60 fps en gama media, bajo consumo de batería, <100 MB.
8. Alertas de lugares cerrados en tiempo real:
   - Vías cerradas (obras, accidentes, marchas) con recálculo automático.
   - Negocios cerrados o por cerrar antes de la hora estimada de llegada.
   - Íconos de "cerrado" (rojo) y "cierra pronto" (naranja) con hora y fuente.
   - Nivel de confianza del dato (oficial / 5+ confirmaciones / un solo
     reporte); reportes viejos expiran solos.
9. Destino, ruta y hora de llegada:
   - Buscador con autocompletado de direcciones/lugares.
   - Punto de partida automático por GPS (editable).
   - Favoritos (Casa, Trabajo, Universidad) e historial.
   - 2-3 rutas alternativas con tiempo, distancia, tráfico y peajes.
   - Paradas intermedias; modo auto/moto/taxi.
   - ETA en vivo, aviso de retrasos o rutas más rápidas, compartir viaje por
     WhatsApp.

## Reglas de producto

- Sin anuncios que tapen la navegación, sin pedir reseñas antes de usar la
  app, sin registro obligatorio.
- Gratis lo básico, **incluida** la guía de carriles 3D. Premium opcional
  más adelante (no en el MVP): S/ 4.90/mes o S/ 49/año, solo para extras
  (mapas offline avanzados, realidad aumentada).
- Accesible: textos grandes, alto contraste, modo noche automático.
  **[x] Construido**: textos grandes ya funciona solo (la app respeta el
  tamaño de letra que el usuario tenga puesto en Ajustes > Pantalla de su
  celular, sin nada que programar aparte). Modo noche automático: la app
  ya sigue el tema oscuro del sistema (`ThemeMode.system`), y ahora
  también el mapa en sí cambia a un estilo oscuro (no solo los botones y
  tarjetas). **Corregido**: la primera versión usaba el estilo "dark" de
  OpenFreeMap tal cual, y se probó en el Redmi que se veía casi todo
  negro — calles, edificios y nombres de calle en gris casi invisible
  sobre fondo casi negro (ese estilo está pensado como mapa decorativo,
  no para manejar de noche). Se reemplazó por una copia local
  retocada (`assets/map_styles/dark.json`, mismos tiles/letras gratis de
  OpenFreeMap, solo con más contraste: vías principales en ámbar/dorado
  como el modo noche de Google Maps, edificios en gris claro, nombres de
  calle y de lugar legibles) — ver `map_style.dart` para el detalle. Se
  elige según el tema del celular al abrir la app o reabrir el mapa; si el
  cambio automático de modo oscuro de Android se dispara mientras la app
  ya está abierta, el mapa (no así el resto de la pantalla) recién se
  pone oscuro la próxima vez que se reabra la app o se recalcule una
  ruta (limitación conocida, por lo delicado que es cambiarle el estilo
  a un mapa ya cargado sin perder los puntos y rutas dibujados). Alto
  contraste: nuevo interruptor en el menú (☰ → "Alto contraste"), que
  genera una paleta de colores de más contraste a partir del mismo color
  base de RutaClara (texto más marcado, bordes más definidos); se guarda
  en el celular y queda activado hasta que se vuelva a tocar.
- Privacidad: ubicación anonimizada, nunca se vende.

## Marca visual (ícono, pantalla de carga, colores)

**[x] Construido.** Hasta ahora la app se instalaba con el ícono por
defecto de Flutter (el logo azul de Flutter) y una pantalla de carga en
blanco — se veía como un proyecto de prueba, no como una app terminada.
Se reemplazó por una identidad propia, simple y gratis (sin diseñador
ni herramienta de pago):

- **Ícono de la app**: una flecha de navegación blanca sobre un cuadrado
  azul con esquinas redondeadas (el mismo azul de la ruta en el mapa),
  en `assets/icon/`. Es un ícono adaptativo de Android de verdad (fondo
  y flecha por separado), así que se ve bien recortado en cualquier
  forma que use el celular (círculo, cuadrado redondeado, gota, etc.),
  no solo en la forma cuadrada de antes.
- **Pantalla de carga**: en vez de la pantalla blanca en blanco de
  Flutter, ahora muestra el mismo azul de marca (y un azul más oscuro en
  modo noche) con la flecha al centro, mientras la app termina de abrir.
- **Un solo azul de marca** (`#1967D2`) usado de forma consistente: el
  ícono, la pantalla de carga, el color base de toda la paleta de la app
  (`ColorScheme.fromSeed`) y el borde de la línea de ruta en el mapa.
- De paso, se corrigieron 3 lugares que tenían colores fijos (blanco/gris
  oscuro) en vez de seguir el tema: el botón de menú (☰) y el texto de
  distancias/resúmenes se veían mal en modo noche (gris oscuro casi
  invisible sobre fondo oscuro) — ahora usan los colores del tema, igual
  en modo claro y oscuro.

Se generan con dos herramientas gratis de línea de comandos
(`flutter_launcher_icons` y `flutter_native_splash`, ya en
`pubspec.yaml` como dependencias de desarrollo, no van dentro del APK
final): si el ícono cambia más adelante, se edita el PNG en
`assets/icon/` y se corre de nuevo
`dart run flutter_launcher_icons` y `dart run flutter_native_splash:create`.
*Compilado y firmado correctamente; pendiente de ver cómo se ve de
verdad en el Redmi (ícono en el cajón de apps y pantalla de carga al
abrir).*

## Orden de fases

- [x] **Fase 0** — Repositorio + proyecto Flutter + workflow de GitHub
  Actions que genera el APK. App vacía instalable.
- [~] **Fase 1** — Mapa 3D + GPS + buscador + ruta básica + ETA + velocímetro
  con límite de la vía. Dividida en sub-fases:
  - [x] **1a** — Mapa 3D (MapLibre + OpenFreeMap, estilo "bright") + posición
    GPS en vivo. *Probado y confirmado en el Redmi.*
  - [x] **1b** — Buscador de destino (Nominatim) + ruta básica (Valhalla) +
    hora de llegada. Cada sugerencia se ve como un pin en el mapa (no solo
    en una lista), con botón "x" para borrar rápido. Hasta 3 rutas
    alternativas (la más rápida resaltada), se puede elegir otra tocando
    su chip o su línea gris en el mapa. Rediseño del buscador como hoja
    deslizable (estilo Waze) con accesos rápidos **Casa / Trabajo /
    Universidad** (se guardan en el celular, sin servidor) e historial de
    **Recientes**. Ajustes para acercarse más a Waze (comparando
    capturas reales de la app): cada sugerencia y cada reciente muestra
    la distancia en línea recta hasta ahí ("850 m" / "6.4 km", usando una
    sola lectura de GPS de baja precisión, sin gastar batería de más); la
    tarjeta de ruta ahora muestra la duración bien grande con la
    distancia al costado, la etiqueta "Mejor ruta" en la más rápida, y el
    resumen "Por Av. X, Av. Y" con las vías por donde más se avanza
    (viene del mismo dato de Valhalla que ya se pedía, sin llamadas de
    red nuevas). Quedan pendientes de Waze, porque necesitan datos o
    funciones que aún no existen: el tag "Peligro" (requiere tráfico en
    vivo, que Waze tiene porque usa la posición de millones de usuarios;
    nosotros no tenemos ese dato todavía) y "Salir más tarde" (programar
    una salida futura con aviso, no construido). *Probado y confirmado
    en el Redmi (falta reprobar el rediseño del buscador y estos
    últimos ajustes).*

    Además, de la función 9: **punto de partida editable**. Arriba del
    buscador hay una fila "Tu ubicación" (como en Waze/Google Maps); al
    tocarla se puede buscar y elegir otro punto de partida en vez del
    GPS actual, útil para planear una ruta sin estar ahí todavía. Si se
    elige otro punto, la tarjeta de ruta queda en modo "vista previa"
    (no deja tocar "Iniciar", porque navegar de verdad necesita que el
    usuario esté parado en el punto de partida) hasta que se vuelva a
    "Tu ubicación" con la "x". Se probó también **modo auto/moto/taxi**
    (Valhalla sí tiene esos 3 perfiles de ruteo) contra rutas reales en
    Lima y dan exactamente el mismo resultado: OpenStreetMap en Perú
    todavía no tiene etiquetado qué vías prohíben motos o cuáles tienen
    reglas distintas para taxis, así que un selector de modo no
    cambiaría nada en la práctica todavía — mismo patrón de vacío de
    datos que ya vimos con `turn:lanes`/`maxspeed`/`opening_hours`; se
    retoma si la comunidad de OSM completa esos tags.

    Y, cerrando la función 9: **paradas intermedias**. Debajo de "Tu
    ubicación" se puede tocar "Añadir parada" (hasta 3), buscar y elegir
    cada una; aparecen como chips con una "x" para quitarlas. Valhalla ya
    soporta varios puntos en una sola ruta (devuelve un tramo por cada
    par de puntos); el código los une en una sola ruta antes de
    pasársela al resto de la app, así que la navegación, voz, guía de
    carriles y cruces complicados funcionan igual con o sin paradas, sin
    tocar esa parte. Con paradas, Valhalla no da rutas alternativas (solo
    sirve para 2 puntos), así que ahí solo se ve una ruta. Si el usuario
    se desvía durante la navegación con paradas y hay que recalcular, se
    manda la lista completa de paradas otra vez (no se marca cuáles ya
    se visitaron): en el caso raro de desviarse después de ya haber
    pasado una parada, la ruta recalculada puede no ser la más corta
    (pero sigue siendo válida). *Compilado y firmado correctamente;
    pendiente de prueba real en el Redmi.*

    Con esto, las 3 funciones que faltaban de la función 9 (punto de
    partida editable, modo de vehículo, paradas) quedan resueltas —
    **punto de partida** y **paradas** construidos, **modo auto/moto/
    taxi** probado y pausado por falta de datos en OSM Perú (ver
    arriba). La función 9 queda completa dentro de lo que los datos
    disponibles permiten hacer hoy.

    Además: **buscar hablando** (micrófono). Al lado del buscador hay un
    ícono de micrófono; al tocarlo, se puede decir el destino en vez de
    escribirlo, y el texto reconocido se busca solo (igual que si se
    hubiera escrito a mano). Usa el reconocimiento de voz que ya trae el
    celular (`speech_to_text`, mismo tipo de motor del sistema que usa
    `flutter_tts` para hablar, sin servidor ni costo). Busca algún
    idioma español instalado en el celular (es_PE, es_ES, etc.); si no
    encuentra ninguno, usa el idioma por defecto del teléfono. Pide
    permiso de micrófono la primera vez. *Compilado y firmado
    correctamente; pendiente de prueba real en el Redmi.*

    Además: **búsqueda por categoría** (estilo Waze/Google Maps). Debajo
    de Casa/Trabajo/Universidad hay una fila de íconos — **Grifo,
    Comida, Farmacia, Cajero, Parqueo** — que al tocarlos buscan lo más
    cercano de ese tipo (hasta 5 km), sin escribir nada. Es distinto del
    buscador de texto: Nominatim (el buscador de Waze) busca por
    *nombre*, no por "lo más cercano de este tipo", así que esto usa
    **Overpass** (igual que los radares/peajes de la 1c) para encontrar
    todos los lugares con esa etiqueta de OpenStreetMap cerca del
    usuario, ordenados por distancia. *Compilado y firmado
    correctamente; pendiente de prueba real en el Redmi.*

    Además: **la línea de la ruta se ve más parecida a Waze**. Antes era
    una sola línea azul delgada; ahora tiene un borde azul oscuro debajo
    y encima un azul más vivo (el mismo truco visual de Waze/Google Maps
    para que la ruta se note bien incluso sobre avenidas anchas dibujadas
    gruesas en el mapa). Y, donde haya un **reporte de "tráfico" de la
    comunidad vigente cerca de la ruta**, ese tramo se pinta en rojo
    encima del azul — el reemplazo gratis del "tráfico en vivo" real de
    Waze: Waze sabe dónde hay congestión porque mira la velocidad de
    millones de celulares a la vez; nosotros no tenemos ese dato, así que
    usamos los reportes propios de la app (el mismo "Tráfico" de la
    Fase 3a) en vez de inventar un dato que no existe. Por eso, *mientras
    no esté conectado Supabase (ver Fase 3), nunca se va a ver nada en
    rojo* — no es un error, es la misma dependencia de siempre.
    *Compilado y firmado correctamente; pendiente de prueba real en el
    Redmi, con reportes de tráfico ya guardándose de verdad.*
  - [~] **1c** — Velocímetro con límite de la vía (maxspeed de OSM, vía
    `/locate` de Valhalla). Rojo + vibración si se excede. Además, aviso
    de radares de velocidad, cámaras de semáforo y peajes cercanos (datos
    de OSM vía Overpass). *Compilado y firmado correctamente; pendiente
    de confirmación de prueba en el Redmi (requiere moverse en auto o
    moto para ver la velocidad real).*
  - [x] **1d** — Menú (ícono de hamburguesa, arriba a la izquierda) con la
    opción **Apagar**, estilo Waze: confirma con un diálogo
    ("¿Quieres apagar RutaClara?", Cancelar/Apagar) antes de cerrar la
    app. Solo se construyó esta opción (no las demás del menú de Waze,
    como Ajustes o Viajes planeados, porque aún no existen funciones reales
    detrás de ellas). En Android cierra la app de verdad; en iPhone no se
    podrá replicar igual porque Apple no deja que una app se cierre sola
    (se avisa al usuario cuando construyamos la versión iOS).
- [~] **Fase 2** — Guía de carriles con voz + vista de cruces complicados.
  - [x] **2a** — Navegación en curso: botón "Iniciar" en la tarjeta de ETA
    activa un modo de navegación con cámara 3D (inclinada, zoom cercano)
    que sigue al usuario y gira hacia donde avanza, con un banner arriba
    mostrando la próxima maniobra (texto en español, pedido a Valhalla)
    y la distancia hasta ella. Si el usuario se desvía más de 60 m de la
    ruta por más de 8 segundos, se recalcula sola. Botón "Terminar" para
    salir. Avisa solo al llegar (menos de 30 m del destino). *Compilado y
    firmado correctamente; pendiente de prueba real en el Redmi
    (requiere moverse en auto o moto).*
  - [x] **2b** — Avisos por voz de cada maniobra, a 800 m, 400 m y 150 m
    (voz nativa del teléfono vía `flutter_tts`, sin servidor ni costo) y un
    último aviso justo antes de girar. Antes de cada aviso hablado suena
    un "clic" corto (el sonido de sistema que ya trae el celular, sin
    agregar ningún archivo de audio), para no perderlo si el volumen de
    voz estaba bajo o había radio puesta; puede no sonar en algunos
    celulares si el fabricante desactivó ese sonido del sistema (eso ya
    no depende del código). *Compilado y firmado correctamente; pendiente
    de prueba real en el Redmi.*
  - [x] **2c** — Guía de carriles en pantalla: debajo del aviso de la
    próxima maniobra aparecen los carriles de la vía (tag `turn:lanes` de
    OSM, vía `turn_lanes: true` de Valhalla), resaltando cuál conviene
    tomar y apagando los demás. Solo aparece cuando esa vía sí tiene el
    dato en OpenStreetMap (verificado con una ruta real en Lima: 2 de 13
    maniobras lo tenían). *Compilado y firmado correctamente; pendiente
    de prueba real en el Redmi, en una vía que sí tenga el dato.*
  - [x] **2d** — Vista ampliada 3D de cruces complicados (óvalos,
    intercambios viales): Valhalla marca cada maniobra con un tipo
    (`type`); cuando la próxima es una rampa, "mantente a la
    derecha/izquierda", fusión de carril, o entrada/salida de rotonda u
    óvalo, y falta menos de 180 m, la cámara se acerca más (zoom 19.3) y
    se inclina más (tilt 68° en vez de 55°) para ver mejor el cruce, con
    un aviso chico ("Cruce complicado: vista acercada") debajo de la
    maniobra. Al pasar el cruce, la cámara vuelve sola a la vista normal.
    No agrega ninguna llamada de red nueva: usa el mismo dato de Valhalla
    que ya se pedía para el texto de la maniobra. *Compilado y firmado
    correctamente; pendiente de prueba real en el Redmi, en una zona con
    óvalo o intercambio vial (ej. óvalos de Lima, intercambios de la Vía
    Expresa).*

    Además: **comandos de voz durante la navegación**. Mientras se
    navega aparece un ícono de micrófono (abajo a la izquierda, al lado
    de "Terminar"); al tocarlo y decir una orden corta, la app la
    ejecuta sin tocar la pantalla más: "cancela ruta" / "termina" /
    "salir" termina la navegación igual que el botón rojo; "reporta un
    hueco" / "reporta tráfico" / "reporta accidente" / "reporta
    policía" / "reporta vía cerrada" / "reporta vehículo averiado" /
    "reporta animal" / "reporta objeto" manda ese reporte con la
    posición GPS actual, igual que el botón de reportar (que mientras se
    navega estaba oculto, porque tocar la pantalla manejando no es
    seguro). Reconoce frases con esas palabras clave en cualquier orden,
    no una frase exacta, ignora tildes (para que "tráfico" y "trafico"
    cuenten igual) y acepta varias formas de decir lo mismo ("para la
    navegación", "ya no quiero", "choque", "malogrado", etc.). Y, para
    no tener que mirar la pantalla mientras se maneja, **responde en voz
    lo que entendió** (usando el mismo motor de texto a voz de los
    avisos de maniobra): "Cancelando la navegación", "Reportando un
    hueco. Gracias por avisar", o si no reconoció nada, un aviso con
    ejemplos de qué decir. No es un micrófono "siempre escuchando" (eso
    gastaría mucha batería y podría confundir conversaciones o la radio
    del auto con comandos): hay que tocar el ícono cada vez antes de
    hablar, igual que el buscador por voz. Esto no es un asistente con
    inteligencia artificial de verdad (eso tendría costo por cada
    consulta): es reconocimiento de palabras clave, gratis y en el
    celular, pero cubre bien las órdenes cortas que de verdad se
    necesitan manejando.
- [~] **Fase 3** — Reportes de la comunidad + alertas de lugares cerrados.
  - [~] **3a** — Botón de reportar (ícono de alerta, estilo Waze) abre una
    hoja para elegir Tráfico / Accidente / Policía / Hueco / Vía cerrada /
    Vehículo averiado / Animal en la vía / Objeto en la pista, y lo manda
    con tu posición GPS actual al backend. *Construido y compilando bien,
    pero por ahora no guarda nada de verdad*: falta crear el proyecto
    gratis de Supabase (ver sección nueva "Backend de reportes (Supabase)"
    más abajo) y pasarme la URL y la llave para conectarlo. Sin eso, el
    botón funciona pero no pasa nada (no se pierde ningún reporte,
    simplemente no hay dónde guardarlo todavía).
  - [~] **3b** — Los reportes de otros aparecen como puntos de color en el
    mapa (naranja tráfico, rojo accidente, azul policía, marrón hueco), se
    actualizan solos cada 45 s, y al tocar uno sale un botón **"Sigue
    ahí"** para confirmarlo (eso además le da 30 minutos más de vida al
    reporte). *Construido y compilando bien; depende de lo mismo que 3a*
    (necesita el proyecto de Supabase conectado para tener datos que
    mostrar).
  - [~] **3c** — Vías cerradas: se reportan con el mismo botón de arriba
    (nueva opción "Vía cerrada", ícono rojo de prohibido) y la app las
    evita solas al calcular cualquier ruta nueva o al recalcular en plena
    navegación (`exclude_locations` de Valhalla). *Construido y
    compilando bien; depende de Supabase igual que 3a/3b.* Negocios
    cerrados (con horario de OpenStreetMap) queda pausado: se probó en
    vivo contra Nominatim (Inkafarma, KFC, bancos en Lima) y casi ningún
    lugar tiene el horario (`opening_hours`) etiquetado en Perú todavía —
    igual que pasó con `maxspeed`/`turn:lanes`/radares. Construirlo ahora
    no mostraría nada en la práctica; se retoma si la comunidad de OSM
    completa más esos datos, o se resuelve con los reportes propios de
    la app (reportar "negocio cerrado" como un tipo más, igual que "vía
    cerrada").
- [~] **Fase 4** — Mapas offline, optimización de rendimiento, compartir
  viaje por WhatsApp.
  - [x] **4a** — Botón "Compartir" en la tarjeta de ruta: abre el menú
    nativo de compartir del teléfono (WhatsApp, SMS, correo, lo que el
    usuario tenga) con el destino, la hora estimada de llegada y un link
    de Google Maps al punto. *Compilado y firmado correctamente;
    pendiente de prueba real en el Redmi.*
  - [x] **4b** — Mapas offline: en el menú (☰) → "Mapas sin conexión" se
    puede descargar la zona que se ve en ese momento en el mapa (acercando
    o alejando antes de descargar para elegir cuánta área guardar), con
    nombre y barra de progreso, y borrar zonas ya guardadas. Usa el
    manejador de mapas sin conexión que ya trae MapLibre (mismos tiles
    gratis de OpenFreeMap, guardados en el teléfono). *Compilado y
    firmado correctamente; pendiente de prueba real en el Redmi
    (descargar una zona, poner el celular en modo avión y ver que el
    mapa de esa zona siga apareciendo).*
  - [~] **4c** — Optimización de rendimiento (60 fps, batería, <100 MB).
    Primer paso: el velocímetro, el aviso de radares/peajes y la
    navegación en curso pedían cada uno su propia transmisión de GPS por
    separado (3 veces el mismo trabajo). Ahora comparten una sola
    (`LocationService`), así el GPS del teléfono se despierta menos veces
    — menos batería y procesador gastados sin necesidad. Segundo paso:
    durante la navegación, cada posición nueva del GPS comparaba tu
    ubicación contra *todos* los puntos de la ruta para saber dónde ibas;
    ahora primero busca solo cerca de dónde estabas la última vez (mucho
    menos cálculo en rutas largas), y solo revisa toda la ruta si hace
    falta (por ejemplo, al empezar a navegar o si el GPS da un salto
    raro). *Compilado y firmado correctamente; pendiente de notar la
    diferencia real en el Redmi.*

    Queda pendiente "aligerar el mapa en 3D": no se toca todavía porque
    bajar la inclinación o el detalle del mapa sin medir antes podría
    verse peor sin realmente mejorar nada — antes de tocar eso hace falta
    medir fps/batería de verdad en el Redmi para saber si el mapa es
    realmente el cuello de botella o si ya alcanzó con estos dos pasos.
  - [~] **4d** — Dos funciones más, estilo Waze Premium:
    - **Resumen al llegar**: al llegar de verdad al destino (no al
      cancelar a mano con "Terminar" o por voz) aparece una hoja con
      "¡Llegaste!", la distancia recorrida, el tiempo que tomó y la
      velocidad promedio del viaje. *Compilado y firmado correctamente;
      pendiente de prueba real en el Redmi (llegar de verdad a un
      destino navegando).*
    - **Compartir viaje en vivo**: nuevo ícono (arriba a la derecha,
      durante la navegación) que, a diferencia del botón "Compartir" de
      la 4a (manda un mensaje fijo con la hora estimada), manda un link
      que **se actualiza solo** mientras se viaja — quien lo abre ve tu
      punto moviéndose en un mapa en su navegador, sin instalar la app,
      como el "viaje en vivo" de Waze. La app sube tu posición a
      Supabase cada 15 segundos (nada más seguido, para no gastar batería
      ni datos de más) mientras el ícono esté activado; al tocarlo de
      nuevo, deja de subirla (el link sigue funcionando hasta que vence
      solo, 4 horas después). La página que ve quien recibe el link ya
      está lista en el repo (`docs/live/index.html`) pero depende de
      **dos cosas pendientes, las dos de una sola vez y gratis**: crear
      el proyecto de Supabase (igual que 3a/3b/3c, con una tabla nueva
      `live_trips` pensada para que nadie más que quien tiene el link
      pueda ver esa ubicación — ver sección de Supabase arriba) y
      **activar GitHub Pages** (ver la sección nueva justo debajo de la
      de Supabase). Mientras falte cualquiera de las dos, el botón avisa
      que no está disponible en vez de fallar en silencio. *Compilado y
      firmado correctamente; sin poder probarse de punta a punta todavía
      porque depende de esos dos pasos pendientes del usuario.*
- [ ] **Fase 5** — Pruebas en pistas reales del Callao y Lima, publicación
  en Google Play.

## Dónde estamos ahora

**Fase 1 completa y Fase 2 completa (a, b, c, d), construidas y
compilando bien en CI.** Fase 3 (reportes) y Fase 4 (offline, rendimiento,
compartir, resumen al llegar, viaje en vivo) también construidas, pero
3a/3b/3c y 4d (viaje en vivo) necesitan que el usuario cree el proyecto
gratis de Supabase (ver sección de arriba) para empezar a guardar datos
de verdad; 4d además necesita **activar GitHub Pages** una sola vez (ver
la sección nueva de abajo de Supabase) para que el link que se comparte
funcione. Varias cosas están pendientes de probarse en movimiento real
(auto/moto) en el Redmi: velocímetro y radares/peajes (1c), navegación en
curso con voz, carriles y cruces complicados (2a/2b/2c/2d), compartir
viaje, mapas offline y resumen al llegar (4a/4b/4d). Queda por hacer:
terminar Supabase (3a/3b/3c) y GitHub Pages (4d), medir rendimiento real
antes de aligerar el mapa 3D (resto de 4c), y la Fase 5 (pruebas en
pistas reales + publicación en Google Play).

## Cómo descargar el APK

- Pestaña **Actions** del repo → run más reciente → sección Artifacts →
  `rutaclara-apk`.
- O directo, sin entrar a Actions: **Releases → "Último build (automático)"**
  (link fijo, siempre el build más reciente de `main`):
  `https://github.com/JoseLuisIY/rutaclara-app/releases/download/ultimo-build/app-release.apk`
