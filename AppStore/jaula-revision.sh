#!/bin/bash
# Acceso SSH enjaulado para el revisor de Apple, en un servidor propio que ya está en uso.
#
#   bash jaula-revision.sh crear     # como root
#   bash jaula-revision.sh borrar    # cuando Apple apruebe la app
#
# El usuario solo ve /srv/plugdrop-revision: un wp-content de ejemplo y los programas que usa PlugDrop.
# No puede escribir en ningún sitio, abrir una terminal ni usar el servidor como puente.
set -euo pipefail

USUARIO=plugdrop-revisor
JAULA=/srv/plugdrop-revision
CONFIG=/etc/ssh/sshd_config.d/00-plugdrop-revision.conf
CLAVES=/etc/ssh/plugdrop-revision.keys
CLAVE=/root/plugdrop-revision
CONTENT="$JAULA/var/www/html/demo.example/wp-content"

salir() { echo "❌ $*" >&2; exit 1; }
recargar() { systemctl reload ssh 2>/dev/null || systemctl reload sshd; }

borrar() {
  rm -f "$CONFIG"
  sshd -t
  recargar
  if id "$USUARIO" &>/dev/null; then
    pkill -u "$USUARIO" || true
    sleep 1
    userdel "$USUARIO"
  fi
  rm -f "$CLAVES" "$CLAVE" "$CLAVE.pub"
  rm -rf /srv/plugdrop-revision
  echo "✅ Eliminado."
}

crear() {
  local cosa programa lib allow
  for cosa in "$JAULA" "$CONFIG" "$CLAVES" "$CLAVE"; do
    [ ! -e "$cosa" ] || salir "Ya existe $cosa. Usa «borrar» primero."
  done
  ! id "$USUARIO" &>/dev/null || salir "Ya existe el usuario $USUARIO."
  # dash y no bash: bash puede abrir conexiones de red por sí solo
  for programa in dash find basename tar gzip curl unzip ssh-keygen sshd; do
    command -v "$programa" >/dev/null || salir "Falta «$programa». Instálalo y repite. No se ha cambiado nada."
  done
  grep -qiE '^\s*Include\s+"?/etc/ssh/sshd_config\.d/\*\.conf' /etc/ssh/sshd_config ||
    salir "sshd_config no incluye /etc/ssh/sshd_config.d/*.conf. No se ha cambiado nada."
  sshd -t || salir "La configuración actual de SSH ya tiene errores. No se ha cambiado nada."

  trap 'echo "❌ Algo ha fallado: deshago los cambios." >&2; borrar' ERR

  mkdir -p "$JAULA/usr/bin" "$CONTENT/plugins" "$CONTENT/themes"
  ln -s usr/bin "$JAULA/bin"  # según el sistema, sshd busca en una u otra
  copiar() { mkdir -p "$JAULA$(dirname "$2")"; cp -L "$1" "$JAULA$2"; }
  for programa in dash find basename tar gzip zip; do
    command -v "$programa" >/dev/null || continue  # sin zip, PlugDrop descarga en TAR.GZ
    copiar "$(command -v "$programa")" "/usr/bin/$programa"
    while read -r lib; do copiar "$lib" "$lib"; done < <(ldd "$(command -v "$programa")" | grep -oE '/[^ ]+' | sort -u)
  done
  ln -s dash "$JAULA/usr/bin/sh"

  local tmp nombre
  tmp=$(mktemp -d)
  for nombre in hello-dolly classic-editor classic-widgets health-check; do
    curl -fsSL "https://downloads.wordpress.org/plugin/$nombre.latest-stable.zip" -o "$tmp/a.zip"
    unzip -qo "$tmp/a.zip" -d "$CONTENT/plugins"
  done
  for nombre in twentytwentyfour twentytwentyfive; do
    curl -fsSL "https://downloads.wordpress.org/theme/$nombre.latest-stable.zip" -o "$tmp/a.zip"
    unzip -qo "$tmp/a.zip" -d "$CONTENT/themes"
  done
  rm -r "$tmp"
  chown -R root:root "$JAULA"
  chmod -R u=rwX,go=rX "$JAULA"

  # Lo mismo que hará PlugDrop, para no descubrir el problema en plena revisión
  local dentro="cd /var/www/html/demo.example/wp-content/plugins"
  chroot "$JAULA" /bin/sh -c "$dentro && find . -maxdepth 1 -type d -exec basename {} \\;" | grep -x classic-editor >/dev/null
  chroot "$JAULA" /bin/sh -c "$dentro && tar -czf - -- classic-editor" | tar -tzf - >/dev/null
  if command -v zip >/dev/null; then
    chroot "$JAULA" /bin/sh -c "$dentro && zip -qr - -- classic-editor" >/dev/null
  fi

  useradd --system --user-group --no-create-home --home-dir / --shell /bin/sh "$USUARIO"
  usermod -p '*' "$USUARIO"  # sin contraseña posible
  ssh-keygen -q -t ed25519 -N '' -C plugdrop-revision -f "$CLAVE"
  echo "restrict $(cat "$CLAVE.pub")" > "$CLAVES"
  chmod 644 "$CLAVES"

  cat > "$CONFIG" <<CONF
Match User $USUARIO
    ChrootDirectory $JAULA
    AuthorizedKeysFile $CLAVES
    AuthenticationMethods publickey
    PasswordAuthentication no
    PermitTTY no
    DisableForwarding yes
CONF
  sshd -t
  recargar
  trap - ERR

  local efectiva
  efectiva=$(sshd -T -C "user=$USUARIO,host=apple,addr=17.0.0.1")
  allow=$(grep -E '^(allowusers|allowgroups|denyusers|denygroups) ' <<< "$efectiva" || true)
  echo
  echo "✅ Listo. Datos para PlugDrop y para las notas de revisión:"
  echo "   Dominio:            demo.example"
  echo "   Host:               la IP o un subdominio de este servidor"
  echo "   Puerto:             $(awk '$1 == "port" {print $2; exit}' <<< "$efectiva")"
  echo "   Usuario:            $USUARIO"
  echo "   Ruta de wp-content: /var/www/html/{domain}/wp-content"
  echo "   Huella:             $(ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub | awk '{print $2}')"
  echo "   Clave privada:      $CLAVE"
  [ -z "$allow" ] || printf '\n⚠️  Tu SSH limita quién puede entrar. Comprueba que permita a %s:\n%s\n' "$USUARIO" "$allow"
}

[ "$(id -u)" = 0 ] || salir "Ejecútalo como root."
case "${1:-}" in
  crear | borrar) "$1" ;;
  *) salir "Uso: bash $0 crear|borrar" ;;
esac
