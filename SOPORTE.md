# Soporte de PlugDrop

*[English version](SUPPORT.md)*

¿Un problema o una idea? [Abre una incidencia en GitHub](https://github.com/edfrutos/PlugDrop/issues/new). Es un sitio público: no incluyas contraseñas, claves privadas ni datos de tu servidor.

## Preguntas frecuentes

**¿Qué necesito?** Un Mac con macOS 14 o posterior y acceso SSH a tu servidor con una clave privada.

**¿En qué idiomas está?** Español e inglés, según el idioma del Mac. Para cambiar solo PlugDrop, ve a *Ajustes del Sistema → General → Idioma y región → Aplicaciones*.

**¿Qué claves admite?** Ed25519 y ECDSA en formato OpenSSH, con o sin contraseña. Las claves RSA no se admiten; puedes crear otra en Terminal con `ssh-keygen -t ed25519` y añadir el archivo `.pub` a tu servidor.

**No encuentro mi clave.** Suele estar en la carpeta oculta `.ssh` de tu carpeta de inicio. Elige el archivo sin `.pub`.

**«El servidor rechazó el usuario o la clave».** Comprueba el usuario y que la clave pública esté autorizada en el servidor. Tras varios intentos fallidos, algunos servidores bloquean la conexión durante un rato.

**«La identidad del servidor ha cambiado».** Puede que lo hayan reinstalado, o que alguien lo esté suplantando. Continúa solo si conoces el motivo.

**He pedido ZIP y he recibido TAR.GZ.** Tu servidor no tiene instalado `zip`. El contenido es el mismo.

**¿Modifica algo en mi servidor?** No. PlugDrop solo lee.

[Política de privacidad](PRIVACIDAD.md)
