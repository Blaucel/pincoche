# Historial de cambios (`pinCoche`)

Todos los cambios relevantes de este proyecto se documentan aquí siguiendo [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/) y [Semantic Versioning](https://semver.org/lang/es/).

## [0.5.2] - 2026-12-24

### Mejorado
- **Umbral de precisión GPS endurecido para iniciar `driving`:**
  - Nuevo límite `maxDrivingStartAccuracyM = 35.0` en `ParkingDetectorConfig` para la transición `nearVehicle -> driving`, evitando falsos arranques cerca de casa provocados por picos de velocidad con precisión pobre (`±100 m` o `±50 m` y `act=unknown`).
  - `nearVehicle` ya no abre la ventana de conducción ni acepta muestras imprecisas mediante la excepción `maxIdleAccuracyM`, manteniendo la compatibilidad con el despertar al salir de garaje cuando `ActivityRecognition` confirma `IN_VEHICLE`.
- **Modal de confirmación más limpio:**
  - Mientras está visible el aviso de confirmación de aparcamiento (1, 2 o varios vehículos, real o de prueba), se oculta la tarjeta inferior de ubicación/ruta del vehículo para dejar más espacio al mapa y al propio modal, recuperándola automáticamente al confirmar, descartar o ajustar el punto.

## [0.5.1] - 2026-12-24

### Corregido
- **Pérdidas frecuentes de sesión (solicitudes continuas de login con Google):**
  - El servicio en segundo plano tenía `autoRefreshToken: false` y llamaba a `recoverSession()` al caducar el `access_token` de 1 hora; internamente `gotrue` ejecutaba un cierre local (`sessionExpired`) y borraba el `refresh_token` válido de `SharedPreferences`.
  - Ahora `SupabaseService.ensureFreshSession()` utiliza `setInitialSession()` para sesiones vigentes en disco y `refreshSession(refreshToken)` para renovarlas, coordina el refresco entre *isolates* con un bloqueo (`pincoche_auth_refresh_lock_ms`), tolera errores temporales de red (`AuthRetryableFetchException`), recupera tokens recién rotados en caso de colisión y bloquea `removePersistedSession()` desde el *isolate* secundario salvo cierre explícito del usuario.
  - Al volver a primer plano (`onAppResumed()`), la interfaz sincroniza de nuevo la sesión con disco.
- **Error `ACTIVITY_NOT_ATTACHED` en segundo plano:**
  - `background_tracking_service.dart` evita llamar a `FlutterActivityRecognition.checkPermission()` sin `Activity` cuando el permiso ya está en caché y `MapViewModel.refreshPermissionState()` guarda dicho estado desde el primer arranque.
- **Desbordamiento visual de `1.3 px` en confirmación de 3 vehículos:**
  - `ParkingDisambiguationBanner` queda limitado a `56%` de la altura de pantalla con desplazamiento vertical (`SingleChildScrollView`).

### Añadido
- **Logs de diagnóstico de sesión y ciclo de vida:**
  - Registro de eventos de autenticación (`initialSession`, `signedIn`, `signedOut` explícito vs involuntario, `tokenRefreshed`, `userUpdated`, errores de flujo y resultado del login con Google) sin exponer nunca tokens.
  - Registro de arranque de la app (`App iniciada`), actualizaciones de versión (`App actualizada: vPrev -> vNew`) y transiciones a primer/segundo plano (`resumed` / `paused`).
- **Tests:** pruebas unitarias de `decideSessionRecoveryAction` y prueba de compactación del banner de confirmación con 3 vehículos sin overflow.

## [0.5.0] - 2026-12-22

### Añadido
- **Privacidad, licencia y preparación para Google Play:**
  - Botón **«Eliminar cuenta y datos»** con doble confirmación (`ELIMINAR`) y RPC seguro `public.delete_my_account()` ([007_account_deletion_and_group_admin.sql](supabase/migrations/007_account_deletion_and_group_admin.sql)) que transfiere automáticamente la administración si quedan otros familiares en el grupo.
  - [PRIVACY.md](PRIVACY.md) y diálogo legible de **Política de privacidad** accesible desde Login y *Acerca de*.
  - [LICENSE](LICENSE) (MIT), [TODO.md](TODO.md) (firma `release`, logs alfa, Supabase gratuito y requisitos de Play Store) y limpieza del `TODO` de plantilla en `android/app/build.gradle.kts`.
- **Estabilidad y avisos:**
  - Captura global de errores no controlados (`GlobalErrorHandler`: `FlutterError.onError`, `PlatformDispatcher.instance.onError` y `ErrorWidget.builder` amable) registrándolos automáticamente en los logs con prefijo `[ERROR GLOBAL]`.
  - Aviso visual flotante **«Sin conexión / cola pendiente»** (`OfflineQueueBanner`) con botón de reintento, también testable desde el Menú de desarrollador.
- **Modo oscuro completo:** tema Material 3 oscuro (`AppTheme.dark()`), mapa nocturno de OpenFreeMap (`styles/dark`) y selector **Auto / Claro / Oscuro** persistente en el menú lateral.
- **Gestión avanzada del grupo familiar:** **renombrar grupo** y **transferir rol de administrador** mediante el RPC atómico `public.transfer_group_admin()`.
- **Aviso opcional de versión nueva:** `UpdateAvailableDialog` con enlace a GitHub Releases y acceso de prueba en el **Menú de desarrollador**.
- **Accesibilidad:** test automatizado con fuente ampliada (`1.6x`) en modo oscuro verificando ausencia de desbordamientos en las tarjetas principales.

## [0.4.0] - 2026-12-22

### Añadido
- **Menú de desarrollador para probar todos los modales** (reemplaza el antiguo *Panel de pruebas GPS*):
  - Permite disparar confirmación de 1 vehículo, varios vehículos, aviso automático, guardado manual, pulsación larga, divulgación GPS y comprobación de pérdida de sesión.
  - Todas las pruebas se etiquetan como `[TEST MODALES]` en el registro de logs y el conmutador *Guardar cambios reales en BD* viene desactivado por defecto.
- **Pantalla «Estado de permisos y GPS»:**
  - Comprobación detallada de GPS del teléfono encendido, ubicación precisa/exacta, segundo plano, optimización de batería, actividad física, notificaciones, Bluetooth opcional y servicio en segundo plano, con accesos directos a cada ajuste y resumen visual en el menú lateral.
- **Confirmación de aparcamiento mejorada:**
  - Botón **«Ajustar punto»** y **«Centrar»** dentro del modal de confirmación para mover el marcador unos metros si hiciera falta antes de guardar.
  - Centrado automático en el nuevo punto pendiente con **aura pulsante ámbar** destacada sobre el mapa.
- **Logs alfa ilimitados:**
  - Eliminado el tope de 300 líneas en local y el límite de 120 KB en Supabase (migración [006_unlimited_alpha_logs.sql](supabase/migrations/006_unlimited_alpha_logs.sql)).
  - Resumen automático de bloques consecutivos de *Sincronización en segundo plano* en una sola línea (`desde [...] hasta [...]`).

### Corregido
- **Detección más precisa al aparcar cerca de casa:**
  - Histéresis automática desde `parkingCandidate` hacia `driving` (exige movimiento sostenido, distancia `>= 35 m` o velocidad clara `>= 20 km/h` con buena precisión) para no reiniciar paradas por un único pico GPS.
  - Protección del ancla de aparcamiento precisa (`±4 m`) frente a rebotes imprecisos (`±21 m`) al entrar en casa o edificios.
  - Caché y comprobación nativa del permiso `ACTIVITY_RECOGNITION` para evitar `act=unavailable` en segundo plano.
- **Estabilidad de sesión Google / Supabase entre *isolates*:**
  - Recarga de `SharedPreferences` antes de leer el token, bloqueo coordinado de refresco y `autoRefreshToken: false` en el servicio secundario para evitar colisiones de *refresh tokens*.
  - En pérdidas involuntarias de sesión **no se borran** la confirmación pendiente, los logs ni los ajustes locales (solo se borran al pulsar *Cerrar sesión*).
- **Botones del modal de confirmación rediseñados:**
  - Botón principal **«Confirmar: <Vehículo>»** a ancho completo con el color de marca de pinCoche (nunca negro según la pintura del coche), dejando *«No he cogido ningún vehículo»* como acción secundaria compacta.

## [0.3.0] - 2026-12-17

### Añadido
- **Iconos personalizados coloreables de 2 capas para vehículos:**
  - 9 diseños propios procesados en `resources/vehicles/` (*Compacto*, *SUV / Familiar*, *Monovolumen*, *Furgoneta*, *Camión*, *Moto*, *Scooter*, *Patinete* y *Bicicleta*), cuya carrocería adopta el color elegido manteniendo ruedas y detalles fijos tanto en los menús como en los pines del mapa (`MapMarkerPainter`).
  - Migración [005_alpha_logs_and_vehicle_icons.sql](supabase/migrations/005_alpha_logs_and_vehicle_icons.sql) ampliando las claves de icono permitidas en Supabase.
- **Supervivencia en segundo plano (OnePlus / OxygenOS / Doze):**
  - `android:stopWithTask="false"` en el servicio de ubicación para seguir activo al deslizar la app desde Recientes.
  - `PARTIAL_WAKE_LOCK` dinámico nativo (`PincocheApplication.kt`) activo exclusivamente mientras conduces (`driving` / `parkingCandidate` / Bluetooth), liberado en reposo.
  - Acceso directo a **Ajustes de segundo plano** en el menú lateral para facilitar activar *"Permitir actividad en segundo plano"* y batería *"Sin restricciones"*.
- **Sistema de logs de fase alfa con exportación y sincronización:**
  - Marca de tiempo completa (`YYYY-MM-DD HH:mm:ss`), historial ampliado de `50` a `300` líneas, latidos cada 5 min en conducción, distancia al coche, velocidad en `km/h`, cambios de `ActivityRecognition` y permisos al arrancar.
  - Sincronización en tabla privada `device_debug_logs` (Supabase con RLS por usuario) para consultar desde **pinCoche Web** los registros reales del móvil Android.
  - Botones **«Copiar»**, **«Sincronizar»** y **«Exportar .txt»** en *Historial → Registro detección*.
- **Edición y gestión flexible de vehículos:**
  - Botón para **editar vehículo** (nombre, icono y color) manteniendo su historial de aparcamientos y vinculación Bluetooth local.
  - Posibilidad de eliminar vehículos incluso cuando solo queda uno en el grupo, con estado vacío y acceso directo a **Añadir vehículo** en la tarjeta inferior del mapa.
- **Archivado automático de APKs por versión:** generación de `releases/pinCoche-v<version>-debug.apk` en cada compilación debug para conservar las versiones anteriores.

### Corregido
- Despertar del temporizador de vigilancia cuando hay vehículos vinculados por Bluetooth aunque el motor esté en `idleAway`.
- Seguimiento más fluido en primer plano (`distanceFilter: 3 m`) y mensaje diferenciado cuando un aparcamiento manual reciente omite un aviso automático duplicado.

## [0.2.0] - 2026-12-15

### Añadido
- **Detección automática en segundo plano reforzada:**
  - Tolerancias adaptadas para fijaciones de bajo consumo (`150 m` cerca del coche, `250 m` al salir de garaje en vehículo).
  - Cálculo híbrido de velocidad cuando el sensor no informa `speedMps` al arrancar, respetando frenadas Doppler al parar.
  - Temporizador de vigilancia cada `15 s` que confirma tras `5 min` quieto o ante pérdida de señal GPS en garaje/interior (`3 min`, o `75 s` si hay movimiento peatonal).
  - Ventana urbana de `30 s` para trayectos cortos con semáforos y umbral de paradas breves/recados (`60 s` si caminas `>= 50 m`, `100 s` si caminas cerca).
  - Rastro breve en memoria (3 min en RAM) para enganchar relevos de conductor tras actualizar ubicaciones desde Supabase.
  - Ventana de reanudación de `15 min` que cancela automáticamente notificaciones/avisos provisionales si vuelves a circular.
- **Vinculación Bluetooth opcional por vehículo (Android):**
  - Receptor nativo en segundo plano (`PincocheApplication.kt` + `MainActivity.kt`) que detecta conexión/desconexión del manos libres o radio del coche.
  - Identificación sin ambigüedad entre varios coches en casa y confirmación rápida a los `15 s` al desconectar en garajes sin GPS.
  - Botón de vinculación por vehículo en *Gestionar grupo y vehículos*.
- **Marcado manual flexible en el mapa:**
  - Selector *«Elegir punto en el mapa»* con marcador central arrastrable y pulsación larga sobre cualquier calle (*«¿Situar [Coche] aquí?»*).
  - Cola offline también para aparcamientos manuales sin cobertura.
- **Direcciones legibles y hora en avisos:** geocodificación inversa gratuita con OpenStreetMap Nominatim, hora de detección (`HH:mm`), caducidad automática a las 3 horas y pin provisional ámbar en el mapa.
- **Viajes compartidos sin conflictos:**
  - Deduplicación automática en cliente (`10 min` / `120 m`), descarte de coches movidos por otro familiar (`> 150 m`), autocancelación de notificación pendiente y trigger SQL `BEFORE INSERT` en servidor ([003](supabase/migrations/003_deduplicate_cotravel_parking.sql), [004](supabase/migrations/004_expand_cotravel_dedup_window.sql)).
- **Estabilidad Android:** acceso directo a optimización de batería (*Sin restricciones*), recarga automática al volver a primer plano (`WidgetsBindingObserver`) y canal de servicio en segundo plano silencioso (`Importance.min`).

### Cambiado
- La cámara inicial se centra ahora en la ubicación real del usuario al abrir la app.
- Renombrado el modo privado a **«De viaje (pausado)»** (chip *«De viaje · GPS pausado»*).
- Eliminadas las actualizaciones continuas de la notificación de estado (*"Cerca del coche · esperando inicio de marcha"*).

## [0.1.0] - 2026-12-13

### Añadido
- Aplicación multiplataforma **pinCoche** (Android + Web) desarrollada por **Blaucel** con Flutter, MapLibre GL y mapas vectoriales/raster open-source (OpenFreeMap / OpenStreetMap).
- Autenticación con Google OAuth / Google Identity Services en Web y grupos familiares privados sobre Supabase con políticas RLS e invitaciones temporales por QR ([schema.sql](supabase/schema.sql), [001](supabase/migrations/001_security_hardening.sql), [002](supabase/migrations/002_fix_create_group_invite.sql)).
- Gestión de múltiples vehículos con colores populares/personalizados, iconos y sincronización en tiempo real.
- Historial privado limitado estrictamente a los **últimos 5 estacionamientos** por vehículo.
- Ruta a pie integrada en el mapa (Valhalla pedestrian / FOSSGIS OSRM foot) con pasos detallados.
- Personalización local de avatar del usuario, pantalla de carga con icono propio y modo demo visual.
