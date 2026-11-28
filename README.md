# NovaMusic — iOS Pro starter

Este paquete es una base de proyecto SwiftUI más elaborada para iPhone.

## Incluye en el código
- Interfaz oscura con capas de vidrio y fondo ambiental animado.
- Fondo dinámico derivado del color promedio de la portada incrustada.
- Carrusel de álbumes con profundidad 3D, desplazamiento táctil y animación spring.
- Reproductor con seek, anterior/siguiente y play/pausa.
- Biblioteca local con búsqueda y eliminación.
- Importación múltiple de MP3 desde la app Archivos.
- Copia de archivos al contenedor privado de Nova.
- Mini-player, pantalla de reproducción ampliada y navegación animada.
- Audio session `.playback` y metadatos Now Playing básicos.

## Crear el proyecto en Xcode
1. En macOS, instala Xcode.
2. Crea iOS > App, Product Name `NovaMusic`, Interface `SwiftUI`, Language `Swift`.
3. Deployment Target: iOS 17.0 o posterior (usa iOS 17 para `symbolEffect` y APIs de animación utilizadas).
4. Sustituye los archivos Swift generados por los de esta carpeta y añade todos al target.
5. En Signing & Capabilities añade **Background Modes** y activa **Audio, AirPlay, and Picture in Picture**.
6. En el target > Info, confirma `UIBackgroundModes` contiene `audio`.
7. Selecciona tu iPhone 13, configura Team de firma y pulsa Run.

## Importante
Este ZIP contiene código fuente, no una IPA compilada ni firmada.
La compilación y firma de iOS requieren Xcode en macOS. El código debe compilarse y probarse en Xcode; esta entrega no sustituye esa validación.
La importación se limita a archivos `.mp3` que el usuario selecciona manualmente. Las portadas dependen de los metadatos incrustados en cada MP3.
El color de fondo se obtiene de un promedio de la portada y se transforma en una paleta aproximada; no es una extracción profesional de múltiples colores.
