# Publicar PlugDrop en la Mac App Store

## 1. Crear la ficha

En App Store Connect, *Apps → + → Nueva app*:

| Campo | Valor |
| --- | --- |
| Plataforma | macOS |
| Nombre | PlugDrop |
| Idioma principal | Español (España) |
| ID del paquete | `com.edefrutos.plugdrop` |
| SKU | `plugdrop` |

Si el ID no aparece en la lista, regístralo en *Certificates, Identifiers & Profiles → Identifiers*. No hace falta marcar ninguna capacidad.

Copia los textos de [ficha-es.md](ficha-es.md). Después añade el idioma inglés y copia los de [ficha-en.md](ficha-en.md).

## 2. Datos generales

- **Categoría:** Herramientas para desarrolladores.
- **Precio:** gratis.
- **Copyright:** `2026` y tu nombre legal.
- **Clasificación por edades:** responde que no a todo.
- **Privacidad de la app:** «No recopilamos datos».
- **Capturas:** las de [capturas](capturas), `es-*` para español y `en-*` para inglés (1440 × 900).
- **Derechos sobre el contenido:** la app accede al contenido del propio usuario en su servidor, no a contenido de terceros que tú proporciones.
- **Ley de Servicios Digitales (UE):** indica si actúas como comerciante, igual que en tus otras apps.

## 3. Cifrado

PlugDrop incluye su propia implementación de SSH, así que **no** vale responder que solo usa el cifrado de Apple. La respuesta es: *algoritmos de cifrado estándar en lugar del cifrado del sistema operativo de Apple, o además de él*.

Con esa respuesta, Apple [solo pide un documento](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption), y únicamente si la app se distribuye en Francia: la declaración francesa de cifrado (ANSSI). Hay dos opciones:

- **Publicar sin Francia** (la más rápida): desmárcala en *Precios y disponibilidad*. Se puede añadir después.
- **Tramitar la declaración** ante la ANSSI y subirla a App Store Connect.

Apple deja en manos del desarrollador el cumplimiento de la normativa de exportación de EE. UU. Consulta la página de la [BIS](https://www.bis.gov) sobre cifrado.

## 4. Servidor para el revisor

El revisor no puede probar la app sin un servidor. Hay un script para cada caso; los dos crean un `wp-content` de ejemplo, un usuario y una clave solo para la revisión.

- **Servidor propio que ya está en uso:** `jaula-revision.sh`. El usuario queda encerrado en una carpeta de solo lectura y no ve el resto del servidor. Si algo falla, deshace los cambios.
- **VPS nuevo y temporal:** `servidor-revision.sh`. No lo uses en un servidor con sitios reales, porque no crea la jaula.

```bash
scp AppStore/jaula-revision.sh root@SERVIDOR:
ssh root@SERVIDOR bash jaula-revision.sh crear
scp root@SERVIDOR:plugdrop-revision ~/Downloads/
```

El puerto SSH debe estar abierto para cualquier país. Prueba el acceso con PlugDrop antes de enviar la app.

En *Información para la revisión de la app*, adjunta la clave en un ZIP. No la subas al repositorio.

Cuando la app esté aprobada, ejecuta `bash jaula-revision.sh borrar` (o borra el VPS). Cada versión nueva necesitará el acceso otra vez.

Desmarca *Se requiere inicio de sesión*, porque la app no tiene cuentas, y pega estas notas con los datos que muestra el script:

```
PlugDrop downloads WordPress plugins and themes from the user's own server over SSH. It has no accounts. The interface is in Spanish.

We have set up a test server for this review. The private key is in the attached ZIP file; please unzip it first.

1. Click "Nuevo sitio…" (New site).
2. Dominio (Domain): demo.example
3. Host o IP: [HOST]
4. Puerto (Port): [PUERTO]
5. Usuario (Username): [USUARIO]
6. Clave SSH (SSH key): click "Elegir…" and choose the file "plugdrop-revision". It has no passphrase.
7. Ruta de wp-content (Path): /var/www/html/{domain}/wp-content
8. Click "Guardar" (Save), then "Conectar" (Connect).
9. The app shows the server's fingerprint. It should be [HUELLA]. Click "Confiar" (Trust).
10. Select a plugin, click "Descargar" (Download) and choose a folder.

The app only reads from the server. It accesses only the key file and the folder chosen by the user.
```

## 5. Subir la app

1. En Xcode, elige tu equipo en *Signing & Capabilities* y *Any Mac* como destino.
2. *Product → Archive*.
3. *Distribute App → App Store Connect → Upload*.
4. Cuando la compilación termine de procesarse, selecciónala en la ficha, responde a las preguntas de cifrado y envíala a revisión.

Cada subida necesita un número de compilación mayor (*General → Identity → Build*).

## Si Apple pone pegas a la marca

El subtítulo usa «WordPress» de forma descriptiva. Si lo rechazan, usa `Plugins y temas por SSH` y `Plugins and themes over SSH`.
