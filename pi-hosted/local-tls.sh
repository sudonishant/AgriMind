#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || exit 1
TLS=/etc/agrimind/tls
install -d -o root -g agrimind -m 0750 "$TLS"
if [[ -s $TLS/localhost.crt ]] && openssl x509 -checkend 2592000 -noout -in "$TLS/localhost.crt" >/dev/null; then
  exit 0
fi
umask 077
openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 365 -subj '/CN=localhost' -addext 'subjectAltName=DNS:localhost,IP:127.0.0.1' -addext 'basicConstraints=critical,CA:TRUE' -keyout "$TLS/localhost.key.new" -out "$TLS/localhost.crt.new" >/dev/null 2>&1
cat /etc/ssl/certs/ca-certificates.crt "$TLS/localhost.crt.new" > "$TLS/requests-ca-bundle.pem.new"
for file in localhost.key localhost.crt requests-ca-bundle.pem; do
  chown root:agrimind "$TLS/$file.new"
  chmod 0640 "$TLS/$file.new"
  mv "$TLS/$file.new" "$TLS/$file"
done
if systemctl is-active --quiet agrimind-edge.service; then systemctl restart agrimind-edge.service; fi
