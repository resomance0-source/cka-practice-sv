#!/usr/bin/env bash
set -Eeuo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "sudo bash deploy/issue-letsencrypt.sh <domain> <email>" >&2
  exit 1
fi
DOMAIN="${1:-}"
EMAIL="${2:-}"
if [[ -z "$DOMAIN" || -z "$EMAIL" ]]; then
  echo "사용법: sudo bash deploy/issue-letsencrypt.sh cka.example.com admin@example.com" >&2
  exit 1
fi
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
if [[ ! -f deploy/nginx/default.conf || ! -d secrets/acme ]]; then
  echo "먼저 install-rocky9.sh를 실행하세요." >&2
  exit 1
fi

# HTTP-01 validation uses the Nginx webroot location. Ensure DNS points to this VM and TCP/80 is reachable.
docker run --rm \
  -v "$ROOT/secrets/letsencrypt:/etc/letsencrypt" \
  -v "$ROOT/secrets/acme:/var/www/certbot" \
  certbot/certbot:latest certonly --webroot -w /var/www/certbot \
  -d "$DOMAIN" --email "$EMAIL" --agree-tos --no-eff-email --non-interactive

install -m 600 -o root -g root "/dev/null" secrets/tls/privkey.pem
cp -L "secrets/letsencrypt/live/${DOMAIN}/privkey.pem" secrets/tls/privkey.pem
cp -L "secrets/letsencrypt/live/${DOMAIN}/fullchain.pem" secrets/tls/fullchain.pem
chgrp 101 secrets/tls/privkey.pem
chmod 640 secrets/tls/privkey.pem
chmod 644 secrets/tls/fullchain.pem
docker compose restart nginx
echo "Let's Encrypt 인증서를 적용했습니다. 갱신 후 동일한 인증서 복사 및 nginx 재시작이 필요합니다."
