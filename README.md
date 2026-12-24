# PlugDrop

App nativa para macOS que descarga plugins y temas de WordPress desde tu servidor por SSH. Gratuita y de código abierto.

> **En desarrollo.** De momento existe el núcleo de conexión y descarga; todavía no hay interfaz. Mientras tanto puedes usar [WP Asset Downloader](https://github.com/edfrutos/wp-downloader), la versión anterior en Python y Bash.

## Estado

- [x] Conexión SSH, comprobación de la identidad del servidor, listado y descarga ([DownloaderKit](DownloaderKit))
- [ ] Interfaz SwiftUI y proyecto de Xcode
- [ ] Perfiles de servidor y acceso a clave y carpeta con los permisos del *sandbox*
- [ ] Claves protegidas con contraseña
- [ ] Icono en 1024 px
- [ ] Publicación en la Mac App Store

## Requisitos

- macOS 14 o superior
- Para compilar: Xcode 27
- Acceso SSH al servidor con clave Ed25519 o ECDSA

## Licencia

[MIT](LICENSE)
