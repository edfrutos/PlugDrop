# PlugDrop

App nativa para macOS que descarga plugins y temas de WordPress desde tu servidor por SSH. Gratuita y de código abierto.

> **En revisión.** La versión 1.0 está enviada a la Mac App Store y pendiente de la aprobación de Apple. Mientras tanto puedes usar [WP Asset Downloader](https://github.com/edfrutos/wp-downloader), la versión anterior en Python y Bash.

## Estado

- [x] Conexión SSH, comprobación de la identidad del servidor, listado y descarga ([DownloaderKit](DownloaderKit))
- [x] Proyecto de Xcode y primera interfaz SwiftUI
- [x] Perfiles de servidor y acceso a clave y carpeta con los permisos del *sandbox*
- [x] Claves protegidas con contraseña
- [x] Interfaz en español e inglés
- [ ] Icono redibujado a 1024 px reales (el actual está ampliado)
- [x] [Privacidad](PRIVACIDAD.md), [soporte](SOPORTE.md) y textos de App Store Connect en español e inglés
- [x] Servidor de prueba para el revisor, declaración de cifrado y envío ([guía](AppStore/guia.md))
- [ ] Publicación en la Mac App Store

## Requisitos

- macOS 14 o superior
- Para compilar: Xcode 27
- Acceso SSH al servidor con clave Ed25519 o ECDSA, con o sin contraseña

## Compilar

Abre `PlugDrop.xcodeproj`, elige tu equipo en *Signing & Capabilities* y pulsa ⌘R.

## Licencia

[MIT](LICENSE). Los avisos de las bibliotecas incluidas están en *Acerca de PlugDrop*.
