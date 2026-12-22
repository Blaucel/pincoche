# Política de privacidad de pinCoche

Última actualización: 22 de diciembre de 2026

**pinCoche** es una aplicación de código abierto desarrollada por **Blaucel** para ayudar a miembros de un mismo grupo familiar a recordar dónde quedó aparcado su vehículo compartido.

## 1. Qué datos recogemos
- **Cuenta (Google OAuth / Supabase Auth):** identificador de usuario, nombre visible y URL opcional de foto de perfil de Google.
- **Grupo familiar y vehículos:** nombre del grupo, alias/color/icono de cada vehículo y relación de miembros invitados mediante código QR.
- **Ubicaciones de aparcamiento:** únicamente la coordenada final (latitud, longitud, precisión aproximada, origen `auto`/`manual` y fecha) ligada al ID del vehículo. **El historial se limita estrictamente a los últimos 5 estacionamientos por vehículo.**
- **Datos procesados solo en tu dispositivo:**
  - Tu ubicación en tiempo real mientras conduces (para detectar el inicio y fin del trayecto). **No se envía ni almacena tu recorrido en vivo en nuestros servidores.**
  - Vinculaciones Bluetooth opcionales con la radio/manos libres del coche.
  - Avatar personalizado o foto elegida localmente desde la galería.
- **Registros técnicos en fase alfa (`device_debug_logs`):** durante el desarrollo alfa, la app puede sincronizar en tu espacio privado de Supabase (visible solo para tu cuenta gracias a Row Level Security) un registro técnico de diagnóstico para depurar la detección en segundo plano.

## 2. Cómo usamos y compartimos los datos
- Los datos de aparcamiento de un vehículo solo son visibles para los miembros autenticados de ese mismo grupo familiar.
- **No vendemos datos, no mostramos publicidad ni compartimos ubicaciones con usuarios anónimos o terceros comerciales.**
- Para mostrar mapas, direcciones legibles y rutas a pie se consultan servicios abiertos de **OpenStreetMap / OpenFreeMap / Nominatim / Valhalla / OSRM**.

## 3. Permiso de ubicación en segundo plano
pinCoche solicita `ACCESS_BACKGROUND_LOCATION` y `ACTIVITY_RECOGNITION` para detectar automáticamente cuándo empiezas a conducir y dónde estacionas aunque la pantalla esté apagada. Puedes pausar la detección en cualquier momento activando **«De viaje (pausado)»** o revocando el permiso desde los ajustes de Android.

## 4. Conservación y eliminación de datos
- Puedes borrar cualquier vehículo (eliminando sus últimos 5 aparcamientos) o limpiar tus registros de diagnóstico cuando quieras.
- Puedes **eliminar permanentemente tu cuenta y datos asociados** desde la propia app (**Avatar → Eliminar cuenta y datos**). Si eras el último miembro de un grupo, ese grupo se elimina; si había otros familiares, se transfiere automáticamente la administración para no borrar sus vehículos compartidos.

## 5. Contacto
Para dudas o solicitudes relacionadas con privacidad, abre una incidencia en el repositorio oficial: https://github.com/Blaucel/pincoche
