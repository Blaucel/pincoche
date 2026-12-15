# Configuración de Supabase (Capa Gratuita) y Google OAuth para `pinCoche`

## 1. Crear proyecto en Supabase
1. Entra en [Supabase](https://supabase.com) y crea un proyecto nuevo (plan Free).
2. Ve a **SQL Editor**, copia el contenido completo de [`supabase/schema.sql`](../supabase/schema.sql) y ejecútalo.
3. Copia tu **Project URL** y tu **anon public key** desde **Project Settings → API**.

## 2. Configurar Google OAuth
1. En Google Cloud Console, crea un proyecto y configura la pantalla de consentimiento OAuth.
2. Crea dos IDs de cliente OAuth:
   - **Web application**: copia su `Client ID` (`GOOGLE_WEB_CLIENT_ID`) y `Client Secret`.
   - **Android**: añade el nombre de paquete `com.pincoche.app` y el SHA-1 de tu keystore de debug/release (`keytool -list -v -keystore ...`).
3. En Supabase, abre **Authentication → Providers → Google**, pega el Web Client ID y Client Secret, y guarda.

## 3. Ejecutar o compilar `pinCoche`

```powershell
flutter run `
  --dart-define=SUPABASE_URL=https://TU-PROYECTO.supabase.co `
  --dart-define=SUPABASE_ANON_KEY=TU-ANON-KEY `
  --dart-define=GOOGLE_WEB_CLIENT_ID=TU-WEB-CLIENT-ID.apps.googleusercontent.com
```

Para generar un APK de prueba:

```powershell
flutter build apk --release `
  --dart-define=SUPABASE_URL=https://TU-PROYECTO.supabase.co `
  --dart-define=SUPABASE_ANON_KEY=TU-ANON-KEY `
  --dart-define=GOOGLE_WEB_CLIENT_ID=TU-WEB-CLIENT-ID.apps.googleusercontent.com
```

