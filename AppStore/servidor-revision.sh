#!/bin/bash
# Prepara un servidor de prueba para el revisor de Apple: un wp-content de ejemplo y un usuario sin privilegios.
#
# Ejecútalo como root en un Debian o Ubuntu NUEVO y temporal, nunca en un servidor con sitios reales:
#   bash servidor-revision.sh
#
# Al terminar deja la clave en ./plugdrop-revision. Borra el servidor cuando Apple apruebe la app.
set -euo pipefail

USUARIO=revisor
DOMINIO=demo.example
CONTENT="/var/www/html/$DOMINIO/wp-content"
CLAVE="$PWD/plugdrop-revision"

[ "$(id -u)" = 0 ] || { echo "Ejecútalo como root." >&2; exit 1; }
if id "$USUARIO" &>/dev/null || [ -e "$CLAVE" ] || [ -e "/var/www/html/$DOMINIO" ]; then
  echo "Ya existe el usuario, la clave o la carpeta de prueba. No cambio nada." >&2
  exit 1
fi

apt-get update -q
apt-get install -qy curl openssh-server unzip zip

mkdir -p "$CONTENT/plugins" "$CONTENT/themes"
TMP=$(mktemp -d)
for plugin in hello-dolly classic-editor classic-widgets health-check; do
  curl -fsSL "https://downloads.wordpress.org/plugin/$plugin.latest-stable.zip" -o "$TMP/$plugin.zip"
  unzip -q "$TMP/$plugin.zip" -d "$CONTENT/plugins"
done
for theme in twentytwentyfour twentytwentyfive; do
  curl -fsSL "https://downloads.wordpress.org/theme/$theme.latest-stable.zip" -o "$TMP/$theme.zip"
  unzip -q "$TMP/$theme.zip" -d "$CONTENT/themes"
done
rm -r "$TMP"
chmod -R a+rX "/var/www/html/$DOMINIO"

# Sin contraseña ni sudo; «restrict» impide usar el servidor como puente hacia otros
useradd --create-home --shell /bin/bash "$USUARIO"
ssh-keygen -q -t ed25519 -N '' -C plugdrop-revision -f "$CLAVE"
install -d -m 700 -o "$USUARIO" -g "$USUARIO" "/home/$USUARIO/.ssh"
echo "restrict $(cat "$CLAVE.pub")" > "/home/$USUARIO/.ssh/authorized_keys"
chown "$USUARIO:$USUARIO" "/home/$USUARIO/.ssh/authorized_keys"
chmod 600 "/home/$USUARIO/.ssh/authorized_keys"

echo
echo "✅ Listo. Datos para las notas de revisión:"
echo "   Dominio:            $DOMINIO"
echo "   Host:               la IP pública de este servidor"
echo "   Puerto:             22"
echo "   Usuario:            $USUARIO"
echo "   Ruta de wp-content: /var/www/html/{domain}/wp-content"
echo "   Huella:             $(ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub | awk '{print $2}')"
echo "   Clave privada:      $CLAVE"
