# Historial de cambios (`pinCoche`)

Todos los cambios relevantes de este proyecto se documentan aquí siguiendo [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/) y [Semantic Versioning](https://semver.org/lang/es/).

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
