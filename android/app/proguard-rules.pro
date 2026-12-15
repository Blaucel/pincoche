# Reglas ProGuard / R8 para pinCoche
-keep class com.pincoche.app.** { *; }

# Flutter wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.embedding.** { *; }

# MapLibre GL & plugins nativos
-keep class org.maplibre.** { *; }
-dontwarn org.maplibre.**

# Background service & activity recognition
-keep class id.flutter.flutter_background_service.** { *; }
-dontwarn com.google.android.gms.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**
