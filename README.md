# NovaMusic — iOS Pro (v1.1)

Reproductor de música local para iOS hecho en SwiftUI, con interfaz oscura estilo glassmorphism, carrusel 3D y fondos dinámicos derivados de cada portada.

## Funcionalidades
- **Motor de reproducción completo:** auto-avance de canciones, modos **Aleatorio (Shuffle)** y **Repetir** (desactivado / lista / canción), control de velocidad (`0.75x` – `2x`) y **Sleep Timer** integrado.
- **Cola de reproducción interactiva:** reordenar pistas, *Reproducir a continuación*, *Añadir a la cola*, saltar y limpiar cola.
- **Pantalla de bloqueo & Dynamic Island:** integración completa con `MPRemoteCommandCenter` (play/pausa, siguiente, anterior y barra de progreso / scrubbing) e interrupciones de audio + pausa automática al desconectar audífonos.
- **Biblioteca inteligente:** soporte para **MP3, M4A, AAC, WAV, FLAC y ALAC**, detección automática de duplicados por hash SHA-256, favoritos, playlists personalizadas, ordenación, búsqueda y editor de metadatos (título, artista, álbum).
- **Portadas optimizadas:** extracción y compresión en caché en disco (`NovaArtwork/`) para carga instantánea sin sobrecargar la memoria.
- **Importación flexible:** selector desde Archivos, **"Abrir en Nova"** desde apps externas (`CFBundleDocumentTypes`), y carpeta **Nova** visible en *Archivos > En mi iPhone* (`UIFileSharingEnabled`).
- **App Icon propio (1024×1024)** y CI/CD con GitHub Actions para generar el `.ipa` y publicarlo en **GitHub Releases**.

## Compilación automática (IPA)
Cada push a `main` ejecuta `.github/workflows/build-ipa.yml` en `macos-15`, genera `NovaMusic.ipa` (sin firmar) y lo publica tanto en Artifacts como en [Releases](../../releases).

Para instalarlo en un iPhone físico, fírmalo con **Sideloadly**, **AltStore**, **SideStore** o **TrollStore**.
