#!/usr/bin/env bash
# fix-vps-vhost-cert.sh — garante vhost + certificado de um subdomínio na VPS.
#
# Uso (na VPS, como root):
#   sudo bash fix-vps-vhost-cert.sh thisdev.space draw
#
# Corrige o caso em que o vhost 443 existe mas o nginx entrega o cert de outro
# subdomínio (ex.: CN=hotel.thisdev.space em draw.thisdev.space) e/ou o bloco
# de :80 está ausente. Idempotente: se o vhost já existe, não sobrescreve.
#
# O backend real fica no nginx do shatterdome (10.88.88.2:80); a VPS só
# encaminha o Host pelo túnel WireGuard.

set -euo pipefail

DOM="${1:?uso: $0 <dominio> <sub> [email]}"
SUB="${2:?uso: $0 <dominio> <sub> [email]}"
EMAIL="${3:-admin@${DOM}}"
SITE="/etc/nginx/sites-available/${SUB}.${DOM}"
LINK="/etc/nginx/sites-enabled/${SUB}.${DOM}"

[ "$(id -u)" -eq 0 ] || { echo "rode como root (sudo bash $0)"; exit 1; }
command -v nginx   >/dev/null || { echo "nginx não instalado"; exit 1; }
command -v certbot >/dev/null || { echo "certbot não instalado"; exit 1; }

echo "== 1/5 vhost existente"
if [ -f "$SITE" ]; then
  echo "ok: $SITE"
  grep -nE "server_name|proxy_pass|listen" "$SITE" || true
else
  echo "vhost ausente; recriando"
  cat > "$SITE" <<EOF
server {
    listen 80;
    server_name ${SUB}.${DOM};

    client_max_body_size 50m;

    proxy_http_version 1.1;
    proxy_set_header Host \$host;
    proxy_set_header X-Real-IP \$remote_addr;
    proxy_set_header X-Forwarded-For \$remote_addr;
    proxy_set_header X-Forwarded-Proto \$scheme;
    proxy_set_header Upgrade \$http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_read_timeout 3600s;
    proxy_send_timeout 3600s;

    location / {
        proxy_pass http://10.88.88.2:80;
        proxy_redirect off;
    }
}
EOF
  ln -sfn "$SITE" "$LINK"
fi
ln -sfn "$SITE" "$LINK"

echo "== 2/5 nginx -t"
nginx -t

echo "== 3/5 backend pelo túnel"
curl -fsS --max-time 10 -H "Host: ${SUB}.${DOM}" http://10.88.88.2:80/api/health >/dev/null \
  && echo "ok: shatterdome responde" \
  || { echo "AVISO: /api/health não respondeu em 10.88.88.2:80"; }

echo "== 4/5 emitindo certificado"
certbot --nginx -d "${SUB}.${DOM}" \
  --redirect --non-interactive --agree-tos -m "$EMAIL" \
  --cert-name "${SUB}.${DOM}" || {
    echo "certbot falhou; tentando via webroot do hotel"
    certbot certonly --nginx -d "${SUB}.${DOM}" --non-interactive --agree-tos -m "$EMAIL"
  }

systemctl reload nginx

echo "== 5/5 validando (sem -k, TLS verificado)"
curl -fsSI "https://${SUB}.${DOM}/" | head -n 1
echo | openssl s_client -connect "${SUB}.${DOM}:443" -servername "${SUB}.${DOM}" 2>/dev/null \
  | openssl x509 -noout -subject -enddate
curl -fsS -o /dev/null -w "http80 -> %{http_code} (redirect esperado 301)\n" "http://${SUB}.${DOM}/" || true

echo
echo "Pronto: https://${SUB}.${DOM}/"
echo "Renovação: systemctl list-timers | grep certbot"
