#!/usr/bin/env bash
# setup-vps-public-vhost.sh — publica um subdomínio na VPS via WireGuard.
#
# Uso (na VPS, como root):
#   sudo bash setup-vps-public-vhost.sh thisdev.space draw
#
# O script:
#   1. testa o vhost correspondente no shatterdome via 10.88.88.2:80;
#   2. cria /etc/nginx/sites-available/<sub>.<dominio>;
#   3. emite o certificado Let's Encrypt e ativa HTTPS/redirect.
#
# Ele NÃO toca no WireGuard, no stream 2096 do Habbo nem em outros vhosts.
# O backend real (ExcaliDash, etc.) fica atrás do nginx do shatterdome; a VPS
# só encaminha o Host.

set -euo pipefail

DOMAIN="${1:?uso: $0 <dominio> <sub> [email]}"
SUB="${2:?uso: $0 <dominio> <sub> [email]}"
EMAIL="${3:-admin@${DOMAIN}}"

BACKEND_HOST="10.88.88.2"
BACKEND_PORT="80"
SITE="/etc/nginx/sites-available/${SUB}.${DOMAIN}"
LINK="/etc/nginx/sites-enabled/${SUB}.${DOMAIN}"

command -v nginx >/dev/null || { echo "nginx não instalado"; exit 1; }
command -v certbot >/dev/null || { echo "certbot não instalado"; exit 1; }
command -v curl >/dev/null || { echo "curl não instalado"; exit 1; }

echo "== Testando ${SUB}.${DOMAIN} no shatterdome =="
if ! curl -fsS --max-time 10 \
  -H "Host: ${SUB}.${DOMAIN}" \
  "http://${BACKEND_HOST}:${BACKEND_PORT}/api/health" >/dev/null; then
  echo "ERRO: o vhost ${SUB}.${DOMAIN} não respondeu em http://${BACKEND_HOST}:${BACKEND_PORT}/api/health"
  echo "Aplique a configuração NixOS no shatterdome primeiro."
  exit 1
fi

echo "== Criando vhost ${SITE} =="
cat > "$SITE" <<EOF
server {
    listen 80;
    server_name ${SUB}.${DOMAIN};

    client_max_body_size 50m;

    proxy_http_version 1.1;
    proxy_set_header Host \$host;
    proxy_set_header X-Real-IP \$remote_addr;
    # Sobrescreve qualquer X-Forwarded-For enviado pelo cliente.
    proxy_set_header X-Forwarded-For \$remote_addr;
    proxy_set_header X-Forwarded-Proto \$scheme;
    proxy_set_header Upgrade \$http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_read_timeout 3600s;
    proxy_send_timeout 3600s;

    location / {
        proxy_pass http://${BACKEND_HOST}:${BACKEND_PORT};
        proxy_redirect off;
    }
}
EOF

ln -sfn "$SITE" "$LINK"
nginx -t
systemctl reload nginx

echo "== Emitindo certificado =="
certbot --nginx \
  -d "${SUB}.${DOMAIN}" \
  --redirect \
  --non-interactive \
  --agree-tos \
  -m "$EMAIL"

echo "== Verificando =="
curl -fsSI "https://${SUB}.${DOMAIN}/" | head -n 1

echo
echo "Pronto: https://${SUB}.${DOMAIN}/"
echo "Rollback: rm -f ${LINK} ${SITE} && nginx -t && systemctl reload nginx"
