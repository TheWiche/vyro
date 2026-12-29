<div align="center">
  <img src="assets/icon/vyro_logo.png" alt="VYRO Logo" width="96" />
  <h1>VYRO</h1>
  <p><strong>FIND IT. SAVE IT. PLAY IT.</strong></p>
  <p>
    Descargador multimedia, identificador musical y reproductor interno nativo para Android en <strong>Flutter + Material 3</strong>.<br/>
    100% local en tu dispositivo, con modal flotante al compartir desde YouTube, carpetas independientes y cola en segundo plano.
  </p>

  <p>
    <a href="https://github.com/TheWiche/vyro/releases/latest">
      <img src="https://img.shields.io/github/v/release/TheWiche/vyro?style=for-the-badge&color=42DDB5&labelColor=0C1117&label=Release" alt="Latest Release" />
    </a>
    <img src="https://img.shields.io/badge/Platform-Android%20ARM64-42DDB5?style=for-the-badge&labelColor=0C1117" alt="Platform Android ARM64" />
    <img src="https://img.shields.io/badge/Flutter-3.44%20%7C%20Dart%203.12-8D9BAA?style=for-the-badge&labelColor=0C1117" alt="Flutter & Dart" />
    <img src="https://img.shields.io/badge/Identity-VYRO%20Obsidian%20%2B%20Mint-151C24?style=for-the-badge&labelColor=0C1117" alt="VYRO Design System" />
  </p>
</div>

---

## ✨ Funcionalidades principales

### 🔎 Inicio: Enlaces y Reconocimiento Musical
* **Pegado y análisis rápido:** pega o comparte un enlace y consulta formatos al instante con análisis progresivo por etapas (`oEmbed` → `Innertube` → detalles en segundo plano).
* **¿Qué canción está sonando?:** captura audio del micrófono, detecta la canción mediante proxy Shazam y busca el enlace correspondiente en YouTube para descargar en un toque (`Descargar · MP3/M4A` o `Ver formatos`).
* **Atajos rápidos y Widget:** acciones directas desde el encabezado, accesos directos del sistema (`shortcuts.xml`) y widget de pantalla de inicio (`VYRO Acciones Rápidas`).

### ⬇️ Descargas unificadas y Modal rápido
* **Modal flotante al compartir (`ShareModalActivity`):** al compartir desde YouTube u otra app, descarga directo encima sin abrir toda la app.
* **Procesamiento nativo en Android (`MediaExtractor` + `MediaMuxer`):** combina pistas de video/audio hasta **4K (MP4 / WEBM)** y extrae audio limpio (**MP3 / M4A / OPUS**) sin depender de servidores de conversión.
* **Cola persistente en segundo plano (`ForegroundService`):** controla descargas con filtros (`En proceso`, `Completadas`, `Fallidas`), pausa/reanudación, reintentos y concurrencia configurable (`1`–`4`).

### 🎵 Reproductor interno (Música) y Biblioteca
* **Módulo nativo (`MediaPlayer` + `MediaMetadataRetriever`):** escucha tu música guardada en `Download/VYRO/Audio` sin salir de VYRO.
* **Controles completos y mini-reproductor:** progreso en tiempo real, aleatorio, repetición, cola de reproducción, favoritos y recientes.
* **Biblioteca organizada:** filtra tus descargas entre `Todo`, `Audio` y `Video`, busca por título o artista, reproduce al instante o comparte archivos.

### 🎨 Identidad Visual VYRO
* **Paleta oficial:** **Obsidian** (`#0C1117`), **Slate** (`#151C24`), **Graphite** (`#222C36`), **Mint Pulse** (`#42DDB5`), **Ice** (`#F1F5F7`) y **Mist** (`#8D9BAA`).
* **Tipografía offline:** **Manrope** (títulos), **Inter** (interfaz y controles) y **JetBrains Mono** (velocidades, tamaños y duraciones), con soporte opcional para modo **AMOLED** y tema **Claro**.

---

## 🌐 Sitio del proyecto

**https://thewiche.github.io/vyro/** detecta tu dispositivo (Android, Android TV o Windows) y recomienda la versión adecuada, con novedades, huellas SHA-256 e historial. Para instalar en un TV con Downloader usa siempre el enlace fijo `https://github.com/TheWiche/vyro/releases/download/tv-latest/vyro_tv_arm64.apk`.

## 📱 Descarga e instalación (APK ARM64)

Descarga el APK más reciente desde [Releases](https://github.com/TheWiche/vyro/releases/latest) e instálalo en Android ARM64.

---

## 🛠️ Compilación local

Compilar para Android necesita el NDK y CMake 3.22.1 (Gradle los descarga si las licencias del SDK están aceptadas).

```powershell
$env:JAVA_HOME = "<ruta-a-jdk-17>"
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
flutter pub get
flutter test --no-pub --exclude-tags=live
flutter build apk --release --target-platform android-arm64 --dart-define=SHAZAM_PROXY_URL=https://still-cherry-c45e.cotesyepez2.workers.dev
```

---

## ⚖️ Software de terceros

Las descargas MP3 en Android se codifican con [LAME](https://lame.sourceforge.io) 3.100 (GNU LGPL), incluido sin cambios en `android/app/src/main/cpp/lame` y enlazado como librería aparte.
