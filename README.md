# pinCoche

Aplicación familiar open-source para localizar automáticamente dónde ha quedado aparcado cada vehículo del grupo, desarrollada con **Flutter**, **MapLibre GL**, **OpenStreetMap** y **Supabase** por **Blaucel**.

## Características principales

- **Detección automática en segundo plano (Android):** identifica cuándo entras en el vehículo, inicias la conducción y aparcas, tolerando semáforos, atascos (`10–20 km/h`), paradas breves, garajes subterráneos y relevos de conductor.
- **Vinculación Bluetooth opcional por vehículo (Android):** al emparejar el manos libres del coche, identifica automáticamente qué vehículo conduces y detecta el aparcamiento al apagar el motor.
- **Grupos familiares privados:** comparte la última ubicación e historial (limitado estrictamente a los **últimos 5 estacionamientos** por vehículo) solo con miembros invitados por **código QR temporal**.
- **Desambiguación y anti-duplicados en viajes compartidos:** pregunta qué vehículo aparcaste cuando había varios coches juntos (con opción *"No he cogido ningún vehículo"*) y deduplica registros simultáneos de acompañantes tanto en cliente como en base de datos.
- **Control manual y navegación a pie integrada:** permite fijar la ubicación por GPS o tocando/marcando directamente sobre el mapa, ver la dirección aproximada (Nominatim OSM) y seguir la ruta a pie hasta el coche dentro de la propia app.
- **Privacidad y ahorro:** modo **«De viaje (pausado)»** para detener temporalmente la detección, sin guardar recorridos ni compartir ubicación en tiempo real.

## Stack Open Source

- **App:** Flutter (Android y Web)
- **Mapas:** `maplibre_gl` + OpenFreeMap Liberty / OpenStreetMap
- **Rutas a pie y geocodificación inversa:** Valhalla / FOSSGIS OSRM (`pedestrian`/`foot`) y OpenStreetMap Nominatim
- **Backend, Auth y Realtime:** Supabase (PostgreSQL + RLS + Realtime) + Google OAuth

## Configuración local

1. **Variables locales de entorno:**
   Copia `dart_defines.example.json` a `dart_defines.local.json` (archivo ignorado por Git) y rellena tus valores de Supabase y Google Web Client ID:

   ```powershell
   Copy-Item dart_defines.example.json dart_defines.local.json
   ```

2. **Base de datos Supabase:**
   - Para un proyecto nuevo, ejecuta completo [`supabase/schema.sql`](supabase/schema.sql) en el **SQL Editor** de Supabase.
   - Si ya creaste el proyecto previamente, aplica en orden las migraciones pendientes dentro de [`supabase/migrations/`](supabase/migrations):
     - `001_security_hardening.sql`
     - `002_fix_create_group_invite.sql`
     - `003_deduplicate_cotravel_parking.sql`
     - `004_expand_cotravel_dedup_window.sql`

3. **Ejecución, pruebas y compilación:**

   ```powershell
   # Análisis estático y tests unitarios/widget
   flutter analyze
   flutter test

   # Modo visual demo (sin necesidad de Supabase)
   flutter run -d chrome --dart-define=DEMO_MODE=true

   # Compilar Web y APK con tus credenciales locales
   flutter build web --dart-define-from-file=dart_defines.local.json
   flutter build apk --debug --dart-define-from-file=dart_defines.local.json
   ```

## Versionado

Consulta el detalle de cada versión en [CHANGELOG.md](CHANGELOG.md).
