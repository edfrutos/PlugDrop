#!/bin/bash
# Ejecuta todos los tests contra un sshd temporal en 127.0.0.1, sin tocar tu configuración SSH.
# Uso: Scripts/test.sh [argumentos de `swift test`]
set -euo pipefail
cd "$(dirname "$0")/.."

DIR=$(cd "$(mktemp -d)" && pwd -P)
PORT=${SSH_TEST_PORT:-22922}
PIDS=()
trap 'kill "${PIDS[@]}" 2>/dev/null || true; rm -rf "${DIR:?}"' EXIT

ssh-keygen -q -t ed25519 -N '' -f "$DIR/ed25519"
for bits in 256 384 521; do ssh-keygen -q -t ecdsa -b $bits -N '' -f "$DIR/ecdsa$bits"; done
cat "$DIR"/*.pub > "$DIR/authorized"
ssh-keygen -q -t ed25519 -N '' -f "$DIR/intrusa"
for cipher in aes256-ctr aes128-ctr aes256-cbc aes256-gcm@openssh.com; do
  ssh-keygen -q -t ed25519 -N 'contraseña' -Z $cipher -f "$DIR/$cipher"
done
ssh-keygen -q -t ecdsa -b 521 -N 'contraseña' -a 40 -f "$DIR/ecdsa-cifrada"
ssh-keygen -q -t rsa -b 2048 -N 'contraseña' -f "$DIR/rsa-cifrada"
cat "$DIR"/aes256-ctr.pub >> "$DIR/authorized"
ssh-keygen -q -t rsa -b 2048 -N '' -f "$DIR/rsa"
ssh-keygen -q -t ed25519 -N '' -f "$DIR/host"
ssh-keygen -lf "$DIR/host.pub" | awk '{print $2}' > "$DIR/host.fingerprint"

CONTENT="$DIR/www/prueba.com/wp-content"
mkdir -p "$CONTENT/themes/astra" "$CONTENT/plugins"
echo suelto > "$CONTENT/plugins/index.php"
for name in woo "con 'comillas' y \$HOME" -raro; do
  mkdir -p "$CONTENT/plugins/$name/inc"
  echo '<?php // principal' > "$CONTENT/plugins/$name/main.php"
  head -c 300000 /dev/urandom > "$CONTENT/plugins/$name/inc/datos.bin"
  mkdir -p "$DIR/unpacked/$name"
  cp -R "$CONTENT/plugins/$name" "$DIR/unpacked/$name/"
done

# Sin PerSourcePenalties, sshd bloquea 127.0.0.1 tras los fallos que provocan los propios tests
cat > "$DIR/sshd_config" <<CONFIG
Port $PORT
ListenAddress 127.0.0.1
HostKey $DIR/host
AuthorizedKeysFile $DIR/authorized
PidFile none
StrictModes no
UsePAM no
PasswordAuthentication no
MaxStartups 100
PerSourcePenalties no
CONFIG
/usr/sbin/sshd -D -f "$DIR/sshd_config" -E "$DIR/sshd.log" & PIDS+=($!)
# Acepta conexiones y nunca responde
python3 -c "
import socket, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('127.0.0.1', $PORT + 1)); s.listen(); time.sleep(3600)" & PIDS+=($!)

for _ in $(seq 50); do nc -z 127.0.0.1 "$PORT" 2>/dev/null && break; sleep 0.1; done

SSH_TEST_DIR="$DIR" SSH_TEST_PORT="$PORT" SSH_TEST_MUTE_PORT=$((PORT + 1)) SSH_TEST_USER="$(id -un)" \
  swift test "$@" || { status=$?; tail -20 "$DIR/sshd.log"; exit $status; }
