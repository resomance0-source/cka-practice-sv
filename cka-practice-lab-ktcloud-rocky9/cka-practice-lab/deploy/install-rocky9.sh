#!/usr/bin/env bash
set -Eeuo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "관리자 권한으로 실행하세요: sudo bash deploy/install-rocky9.sh" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${APP_DIR}"

if [[ ! -f docker-compose.yml || ! -f deploy/kind-config.yaml ]]; then
  echo "프로젝트 루트에서 실행해야 합니다." >&2
  exit 1
fi

if ! grep -qE 'Rocky Linux release 9|Rocky Linux 9' /etc/os-release; then
  echo "이 설치 스크립트는 Rocky Linux 9 기준입니다." >&2
  cat /etc/os-release
  exit 1
fi

command -v dnf >/dev/null || { echo "dnf를 찾을 수 없습니다." >&2; exit 1; }
if [[ "$(uname -m)" != "x86_64" ]]; then
  echo "현재 설치 스크립트는 x86_64 VM 기준입니다. 감지된 아키텍처: $(uname -m)" >&2
  exit 1
fi
TOTAL_MEM_GB="$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo)"
ROOT_FREE_GB="$(df -BG --output=avail / | tail -1 | tr -dc '0-9')"
if (( TOTAL_MEM_GB < 14 )); then
  echo "주의: RAM ${TOTAL_MEM_GB}GiB 감지. Kind 3노드와 웹앱 동시 실행에는 16GiB 이상 권장."
fi
if (( ROOT_FREE_GB < 80 )); then
  echo "주의: 루트 파일시스템 여유 공간 ${ROOT_FREE_GB}GiB. 100GiB 이상 디스크 권장."
fi

echo "[1/7] 필수 패키지 설치"
dnf install -y dnf-plugins-core curl ca-certificates openssl firewalld python3

echo "[2/7] Docker Engine 및 Compose 플러그인 설치"
if ! dnf repolist --enabled | grep -q docker-ce-stable; then
  dnf config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo
fi
dnf install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker
# Bound Docker json-file logs so repeated lab runs cannot silently fill the VM disk.
python3 - <<'PYDOCKER'
import json
from pathlib import Path
p = Path('/etc/docker/daemon.json')
try:
    data = json.loads(p.read_text()) if p.exists() else {}
except json.JSONDecodeError as exc:
    raise SystemExit(f'/etc/docker/daemon.json JSON 오류: {exc}')
data.setdefault('log-driver', 'json-file')
data.setdefault('log-opts', {})
data['log-opts'].setdefault('max-size', '10m')
data['log-opts'].setdefault('max-file', '3')
data.setdefault('live-restore', True)
p.write_text(json.dumps(data, indent=2) + '\n')
PYDOCKER
systemctl restart docker

# Do not add the login user to the docker group: membership is effectively root access.

echo "[3/7] 방화벽 설정"
systemctl enable --now firewalld
firewall-cmd --permanent --add-service=ssh
firewall-cmd --permanent --add-service=http
firewall-cmd --permanent --add-service=https
firewall-cmd --reload

# Kind and Docker binaries are installed system-wide.
echo "[4/7] kubectl 및 Kind 설치"
KUBECTL_VERSION="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"
curl -fsSLo /usr/local/bin/kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"
chmod 0755 /usr/local/bin/kubectl
KIND_VERSION="$(curl -fsSL https://api.github.com/repos/kubernetes-sigs/kind/releases/latest | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])')"
curl -fsSLo /usr/local/bin/kind "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-amd64"
chmod 0755 /usr/local/bin/kind

# Create a dedicated cluster; it is not connected to a production cluster.
echo "[5/7] Kind 실습 클러스터 생성"
mkdir -p secrets/tls secrets/acme secrets/nginx
chmod 700 secrets
chgrp 101 secrets/tls
chmod 750 secrets/tls
chmod 755 secrets/acme secrets/nginx
if ! kind get clusters 2>/dev/null | grep -qx cka; then
  kind create cluster --config deploy/kind-config.yaml --wait 180s
else
  echo "Kind cluster 'cka' already exists; reuse it."
fi

# Rebuild kubeconfig endpoint to use the Kind node DNS name on Docker's private 'kind' network.
kind get kubeconfig --name cka > secrets/kubeconfig
python3 - <<'PY'
from pathlib import Path
import re
p = Path('secrets/kubeconfig')
s = p.read_text()
s, n = re.subn(r'(?m)^(\s*server:\s*)https://[^\s]+', r'\1https://cka-control-plane:6443', s, count=1)
if n != 1:
    raise SystemExit('kubeconfig server endpoint could not be rewritten safely')
p.write_text(s)
PY
chown 10001:10001 secrets/kubeconfig
chmod 600 secrets/kubeconfig

# Verify the private API endpoint from a temporary container on the Kind network.
docker run --rm --network kind alpine:3.21 sh -c 'apk add --no-cache curl >/dev/null && curl -kfsS https://cka-control-plane:6443/readyz'

echo "[6/7] 웹 호스트 및 Basic Auth 설정"
read -r -p "접속할 도메인 또는 서버 공인 IP (예: cka.example.com): " APP_HOST
if [[ ! "${APP_HOST}" =~ ^[A-Za-z0-9.-]+$ || "${APP_HOST}" == .* || "${APP_HOST}" == *..* ]]; then
  echo "올바른 도메인 또는 IP를 입력하세요." >&2
  exit 1
fi
read -r -p "웹 로그인 ID [cka]: " AUTH_USER
AUTH_USER="${AUTH_USER:-cka}"
if [[ ! "${AUTH_USER}" =~ ^[A-Za-z0-9_.-]{1,32}$ ]]; then
  echo "로그인 ID는 영문/숫자/._- 조합 1~32자로 입력하세요." >&2
  exit 1
fi
read -r -s -p "웹 로그인 비밀번호 (최소 12자): " AUTH_PASS
printf '\n'
if [[ ${#AUTH_PASS} -lt 12 ]]; then
  echo "비밀번호는 12자 이상이어야 합니다." >&2
  exit 1
fi

HASH="$(printf '%s' "${AUTH_PASS}" | openssl passwd -apr1 -stdin)"
printf '%s:%s\n' "${AUTH_USER}" "${HASH}" > secrets/nginx/.htpasswd
chmod 644 secrets/nginx/.htpasswd
unset AUTH_PASS HASH
sed "s/__APP_HOST__/${APP_HOST}/g" deploy/nginx/default.conf.template > deploy/nginx/default.conf

# Self-signed certificate allows the stack to start before a trusted certificate is issued.
if [[ "${APP_HOST}" =~ ^[0-9]+(\.[0-9]+){3}$ ]]; then
  SAN="IP:${APP_HOST}"
else
  SAN="DNS:${APP_HOST}"
fi
openssl req -x509 -nodes -newkey rsa:3072 -days 30 \
  -keyout secrets/tls/privkey.pem -out secrets/tls/fullchain.pem \
  -subj "/CN=${APP_HOST}" -addext "subjectAltName=${SAN}"
chgrp 101 secrets/tls/privkey.pem
chmod 640 secrets/tls/privkey.pem
chmod 644 secrets/tls/fullchain.pem

cat > .env <<ENV
APP_HOST=${APP_HOST}
ENV
chmod 600 .env

# SELinux labels for bind-mounted application secrets/configuration.
if command -v restorecon >/dev/null 2>&1; then
  restorecon -RF secrets deploy/nginx || true
fi

echo "[7/7] 애플리케이션 빌드 및 기동"
docker compose build
docker compose up -d

echo
echo "설치가 완료되었습니다."
echo "URL: https://${APP_HOST}"
echo "초기 TLS 인증서는 자체 서명 인증서입니다. 브라우저 경고가 표시되며, 운영 전 Let's Encrypt 인증서로 교체하세요."
echo "상태 확인: docker compose ps"
echo "로그 확인: docker compose logs -f"
echo "Kind 확인: kubectl --kubeconfig secrets/kubeconfig get nodes"
echo "프로젝트 경로: ${APP_DIR}"
