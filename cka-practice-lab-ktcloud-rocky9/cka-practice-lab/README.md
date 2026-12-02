# CKA Practice Lab (MVP)

개인 학습용 CKA 실습 웹앱 시작 프로젝트입니다.

## 구성
- `frontend/`: Next.js + xterm.js, 좌측 문제 / 우측 실제 터미널
- `backend/`: FastAPI, Kubernetes API 기반 자동 채점, WebSocket 터미널
- 첫 예제 문제: `default` 네임스페이스에 `nginx-pod` 생성 및 상태 확인

## 보안 주의
이 MVP 터미널은 백엔드 프로세스에서 셸을 실행합니다. **개인 PC의 localhost에서만 실행**하고 인터넷이나 사내망에 공개하지 마세요. 백엔드가 사용하는 kubeconfig 권한은 반드시 실습용 namespace에 한정된 Kubernetes ServiceAccount로 제한하는 것을 권장합니다. 운영/다중 사용자 배포 전에는 터미널을 별도 격리 컨테이너로 옮기고 인증, 자원 제한, 감사 로그를 추가해야 합니다.

## 사전 준비
- Node.js 20+
- Python 3.11+
- kubectl
- 접근 가능한 Kubernetes 클러스터 및 kubeconfig

먼저 `kubectl config current-context`와 `kubectl get nodes`가 정상 동작하는지 확인하세요.

## 실행

### 1) 백엔드
```bash
cd backend
python -m venv .venv
# Linux/macOS
source .venv/bin/activate
# Windows PowerShell: .venv\Scripts\Activate.ps1
pip install -r requirements.txt
uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

기본 kubeconfig는 현재 사용자 설정(`~/.kube/config`)을 사용합니다. 다른 경로라면 `KUBECONFIG=/path/to/config` 환경변수를 지정하세요.

### 2) 프론트엔드
새 터미널에서:
```bash
cd frontend
npm install
npm run dev
```
브라우저에서 http://localhost:3000 을 여세요.

## 첫 실습
문제 화면의 요구사항에 따라 터미널에서 실행:
```bash
kubectl run nginx-pod --image=nginx --port=80
```
그 다음 **채점하기**를 누릅니다. 채점은 Pod 존재 여부, 이미지, namespace, Running 상태, 컨테이너 포트를 Kubernetes API로 검사합니다.

## 다음 개발 단계
1. 문제 JSON/YAML 파일 분리 및 문제 목록/난이도/카테고리
2. 문제별 namespace 생성 및 초기화(Reset)
3. Deployment, Service, ConfigMap, PVC, RBAC, NetworkPolicy 등 평가기 확장
4. 사용자 풀이 이력 및 점수 저장
5. 격리된 터미널 컨테이너, 인증 및 리소스 제한
