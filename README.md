# PlugDrop

App nativa para macOS que descarga plugins y temas de WordPress desde tu servidor por SSH. Gratuita y de código abierto.

> **En desarrollo.** La app ya compila y tiene su primera interfaz, pero aún no está probada a fondo. Mientras tanto puedes usar [WP Asset Downloader](https://github.com/edfrutos/wp-downloader), la versión anterior en Python y Bash.

## Estado

- [x] Conexión SSH, comprobación de la identidad del servidor, listado y descarga ([DownloaderKit](DownloaderKit))
- [x] Proyecto de Xcode y primera interfaz SwiftUI
- [x] Perfiles de servidor y acceso a clave y carpeta con los permisos del *sandbox*
- [ ] Claves protegidas con contraseña
- [ ] Icono redibujado a 1024 px reales (el actual está ampliado)
- [ ] Declaración de cifrado y política de privacidad para App Store Connect
- [ ] Publicación en la Mac App Store

## Requisitos

- macOS 14 o superior
- Para compilar: Xcode 27
- Acceso SSH al servidor con clave Ed25519 o ECDSA

## Compilar

Abre `PlugDrop.xcodeproj`, elige tu equipo en *Signing & Capabilities* y pulsa ⌘R.

## Licencia

[MIT](LICENSE)
