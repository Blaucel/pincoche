# TODO antes de publicar pinCoche en Google Play

Lista de tareas pendientes antes de pasar de fase alfa privada a publicación pública.

- [ ] **Firma propia de `release` (`android/key.properties` + keystore):**
  - Generar un keystore de subida (`upload-keystore.jks`) con `keytool`.
  - Crear `android/key.properties` (mantenerlo ignorado por Git) y guardar una copia de seguridad cifrada fuera del PC.
  - Verificar que `flutter build appbundle --release` firma con la clave de release y no con `debug`.
- [ ] **Desactivar o hacer opcional la subida de logs alfa (`device_debug_logs`):**
  - Desactivar por defecto la sincronización remota en builds `release` (o añadir interruptor explícito *«Compartir logs de diagnóstico»* en ajustes, desactivado por defecto).
  - Revisar y limpiar los registros antiguos de `device_debug_logs` en Supabase.
- [ ] **Mantenimiento y backups de Supabase (plan gratuito):**
  - Tener en cuenta que el plan gratuito de Supabase pausa el proyecto si pasa **7 días seguidos sin actividad** y no incluye copias automáticas diarias.
  - Exportar periódicamente el esquema y una copia de seguridad si aumenta el uso o valorar un plan de pago / respaldo automático al publicar.
- [ ] **Requisitos de Google Play Console:**
  - Publicar la URL pública de [PRIVACY.md](PRIVACY.md) y una página web de solicitud de borrado de cuenta (requeridas por Google Play Data Safety).
  - Grabar un vídeo breve demostrando la divulgación destacada y el uso de `ACCESS_BACKGROUND_LOCATION`.
  - Comprobar iconos adaptativos, capturas de pantalla de la ficha y clasificación de edad.
- [ ] **Revisar menús de desarrollador en `release`:**
  - Confirmar que *Menú de desarrollador* permanece oculto cuando `kDebugMode` y `DEMO_MODE` son `false`.
