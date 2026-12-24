# DownloaderKit

Núcleo de la app nativa para macOS 14 o superior: conexión SSH y descarga de plugins y temas de WordPress. No depende de `ssh`, Bash ni Python.

| Módulo | Contenido |
|---|---|
| `SSHTransport` | Claves, identidad del servidor, conexión y ejecución de comandos |
| `WordPressAssets` | Listado y descarga de plugins y temas |
| `sshprobe` | Herramienta de terminal para probar contra un servidor real |

## Probar con tu servidor

```bash
swift run sshprobe HOST PUERTO USUARIO ~/.ssh/id_ed25519 '/var/www/vhosts/{domain}/httpdocs/wp-content' midominio.com plugin
```

Añade `NOMBRE CARPETA [zip|tar.gz]` para descargar. La primera vez muestra la huella del servidor y pide confirmación.

## Tests

```bash
Scripts/test.sh                      # todos, contra un sshd temporal en 127.0.0.1
Scripts/test.sh --filter cancelar    # uno solo
swift test                           # solo los que no necesitan servidor
```

## Limitaciones

- Claves Ed25519 y ECDSA. RSA no es posible con swift-nio-ssh, ni para el usuario ni como única identidad del servidor.
- Las claves protegidas con contraseña todavía no se admiten.
