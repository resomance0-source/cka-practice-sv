# KT Cloud / Rocky Linux 9 배포 가이드

이 배포 구성은 개인 학습용입니다. Rocky Linux 9 VM 한 대에 Docker Compose 웹앱과 Kind Kubernetes 실습 클러스터를 함께 올립니다.

## 권장 VM 사양

- 최소 시작: 4 vCPU / 16 GiB RAM / 100 GiB SSD
- 여유 있는 실습: 8 vCPU / 32 GiB RAM / 150 GiB SSD
- Rocky Linux 9 최신 업데이트
- 공인 IP 및 도메인(신뢰할 HTTPS 인증서 사용 시 권장)

Kind는 control-plane 1개와 worker 2개로 구성합니다. Kind와 Next.js 빌드를 한 VM에서 수행하므로 8 vCPU / 32 GiB를 권장합니다. 작은 VM에서는 동시 실행 Pod 수를 제한하세요.

## KT Cloud 보안 그룹

인바운드는 아래만 허용합니다.

| 포트 | 소스 | 목적 |
|---|---|---|
| TCP 22 | 관리자 고정 IP만 | SSH |
| TCP 80 | 전체 또는 필요한 대역 | HTTP 리다이렉트 및 Let's Encrypt HTTP-01 |
| TCP 443 | 본인 공인 IP 권장 | 웹사이트 |

6443, 3000, 8000, 2375, 2376 포트는 외부에 열지 마세요. SSH 키 인증을 사용하고 비밀번호 로그인은 비활성화하는 것을 권장합니다.

## 설치

1. Rocky Linux 9 VM 생성 후 SSH 접속
2. 프로젝트 ZIP을 서버로 복사하고 압축 해제
3. 프로젝트 디렉터리에서 실행:

```bash
sudo bash deploy/install-rocky9.sh
```

스크립트가 Docker Engine/Compose, kubectl, Kind를 설치하고 `cka`라는 Kind 클러스터를 생성합니다. 이어서 도메인 또는 공인 IP, Basic Auth 계정과 비밀번호를 입력하면 이미지를 빌드하고 서비스를 시작합니다.

접속 주소는 `https://입력한-도메인-또는-IP`입니다. 최초 인증서는 30일짜리 자체 서명 인증서이므로 브라우저 경고가 발생합니다. 신뢰할 수 있는 인증서로 교체하기 전에는 개인 학습용으로만 사용하세요.

## Let's Encrypt 인증서 적용

도메인의 A 레코드가 VM 공인 IP를 가리키고, TCP/80 및 TCP/443이 도달 가능해야 합니다.

```bash
sudo bash deploy/issue-letsencrypt.sh cka.example.com admin@example.com
```

인증서 갱신 후에는 `secrets/letsencrypt/live/<도메인>/`의 인증서를 `secrets/tls/`로 복사하고 Nginx를 재시작해야 합니다. 갱신 자동화는 별도 cron/systemd timer로 구성하세요.

## 운영 확인

```bash
docker compose ps
docker compose logs -f --tail=100
kubectl --kubeconfig secrets/kubeconfig get nodes
```

## 아키텍처와 보안 경계

- Nginx만 호스트 80/443 포트를 공개합니다(컨테이너 내부 8080/8443). Nginx는 non-root UID 101로 실행합니다.
- Frontend와 Backend는 Docker 내부 네트워크에서만 접근합니다.
- Backend는 Kind의 Docker 네트워크 `kind`에만 추가 연결되어 Kubernetes API에 접근합니다.
- Kind API는 호스트 loopback에만 바인딩되며 외부 공개하지 않습니다.
- kubeconfig는 `secrets/kubeconfig`에 저장하고 Backend에 읽기 전용으로 마운트합니다.
- Backend 컨테이너는 non-root, capability drop, read-only root filesystem, 제한된 CPU/RAM/PID로 실행합니다.
- Basic Auth는 TLS 뒤에서 사용합니다.

**중요한 개인 학습용 한계:** 현재 터미널은 Backend 컨테이너 안에서 Bash를 실행하고, 그 컨테이너에 마운트된 kubeconfig를 사용합니다. 해당 kubeconfig는 전용 Kind 학습 클러스터의 cluster-admin 권한입니다. 따라서 터미널 사용자는 Kind 클러스터 전체를 변경할 수 있습니다. 이 kubeconfig를 운영/공용 Kubernetes에 연결하지 마세요. 웹앱을 다른 사람에게 공개하거나 다중 사용자로 운영하기 전에는 터미널을 사용자별 격리 컨테이너/클러스터로 분리하고 인증, 감사, 세션 제한을 추가해야 합니다.

## 초기 실습

브라우저 터미널에서:

```bash
kubectl get nodes
kubectl run nginx-pod --image=nginx --port=80
```

문제 화면에서 채점하기를 누르면 Kubernetes API의 실제 Pod 상태를 검사합니다.

## 백업

중요한 학습 결과 및 설정은 별도로 백업하세요. `secrets/`에는 kubeconfig와 TLS 개인키가 있으므로 접근 권한을 제한하고 Git에 커밋하지 마세요.
