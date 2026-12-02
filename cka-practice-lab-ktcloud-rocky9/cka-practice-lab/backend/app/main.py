from __future__ import annotations

import asyncio
import fcntl
import json
import os
import pty
import select
import shutil
import struct
import termios
import time
from typing import Any

from fastapi import FastAPI, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from kubernetes import client, config
from kubernetes.config.config_exception import ConfigException

app = FastAPI(title="CKA Practice Lab API", version="0.1.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=["http://localhost:3000", "http://127.0.0.1:3000"],
    allow_credentials=False,
    allow_methods=["GET", "POST"],
    allow_headers=["*"],
)

QUESTIONS: dict[str, dict[str, Any]] = {
    "pod-create-001": {
        "id": "pod-create-001",
        "category": "Workloads & Scheduling",
        "difficulty": "초급",
        "title": "nginx Pod 생성",
        "description": "default 네임스페이스에 다음 조건을 만족하는 Pod를 생성하세요.",
        "requirements": [
            {"id": "exists", "label": "Pod 이름이 nginx-pod인지 확인"},
            {"id": "image", "label": "컨테이너 이미지가 nginx인지 확인"},
            {"id": "namespace", "label": "네임스페이스가 default인지 확인"},
            {"id": "port", "label": "컨테이너 포트가 80인지 확인"},
            {"id": "running", "label": "Pod 상태가 Running인지 확인"},
        ],
        "hint": "kubectl run nginx-pod --image=nginx --port=80",
    }
}


def core_v1() -> client.CoreV1Api:
    try:
        config.load_incluster_config()
    except ConfigException:
        config.load_kube_config()
    return client.CoreV1Api()


@app.get("/api/health")
def health():
    return {"status": "ok", "kubectl": shutil.which("kubectl") is not None}


@app.get("/api/questions")
def list_questions():
    return list(QUESTIONS.values())


@app.post("/api/grade/{question_id}")
def grade(question_id: str):
    question = QUESTIONS.get(question_id)
    if not question:
        return {"error": "문제를 찾을 수 없습니다."}

    checks: list[dict[str, Any]] = []
    try:
        pod = core_v1().read_namespaced_pod(name="nginx-pod", namespace="default")
        containers = pod.spec.containers or []
        image_ok = any(c.image == "nginx" for c in containers)
        port_ok = any(
            p.container_port == 80
            for c in containers
            for p in (c.ports or [])
        )
        conditions = {
            "exists": (True, "Pod nginx-pod가 존재합니다."),
            "image": (image_ok, "컨테이너 이미지 nginx 확인" if image_ok else "이미지가 nginx가 아닙니다."),
            "namespace": (pod.metadata.namespace == "default", "default 네임스페이스 확인"),
            "port": (port_ok, "컨테이너 포트 80 확인" if port_ok else "컨테이너 포트 80이 없습니다."),
            "running": (pod.status.phase == "Running", f"현재 상태: {pod.status.phase}"),
        }
        for requirement in question["requirements"]:
            passed, detail = conditions[requirement["id"]]
            checks.append({**requirement, "passed": passed, "detail": detail})
    except client.exceptions.ApiException as exc:
        if exc.status == 404:
            checks = [{**r, "passed": False, "detail": "Pod를 찾을 수 없습니다."} for r in question["requirements"]]
        else:
            return {"error": f"Kubernetes API 오류: {exc.reason}"}
    except Exception as exc:
        return {"error": f"클러스터 연결 또는 채점 오류: {str(exc)}"}

    passed_count = sum(1 for c in checks if c["passed"])
    total = len(checks)
    return {
        "question_id": question_id,
        "score": round(passed_count / total * 100) if total else 0,
        "passed": passed_count,
        "total": total,
        "checks": checks,
        "graded_at": int(time.time()),
    }


@app.websocket("/ws/terminal")
async def terminal(websocket: WebSocket):
    await websocket.accept()
    shell = shutil.which("bash") or shutil.which("sh")
    if not shell:
        await websocket.send_text("터미널 오류: bash/sh를 찾을 수 없습니다.\r\n")
        await websocket.close()
        return

    master_fd, slave_fd = pty.openpty()
    env = os.environ.copy()
    env.setdefault("TERM", "xterm-256color")
    try:
        import subprocess
        proc = subprocess.Popen(
            [shell, "--noprofile", "--norc"] if shell.endswith("bash") else [shell],
            stdin=slave_fd,
            stdout=slave_fd,
            stderr=slave_fd,
            cwd=os.path.expanduser("~"),
            env=env,
            close_fds=True,
        )
        os.close(slave_fd)
        os.set_blocking(master_fd, False)

        async def read_pty():
            while proc.poll() is None:
                ready, _, _ = select.select([master_fd], [], [], 0.05)
                if ready:
                    try:
                        data = os.read(master_fd, 4096)
                        if not data:
                            break
                        await websocket.send_text(data.decode(errors="replace"))
                    except OSError:
                        break
                await asyncio.sleep(0.01)

        reader = asyncio.create_task(read_pty())
        try:
            while proc.poll() is None:
                message = await websocket.receive_text()
                try:
                    payload = json.loads(message)
                    if payload.get("type") == "resize":
                        rows = max(10, min(int(payload.get("rows", 24)), 200))
                        cols = max(40, min(int(payload.get("cols", 80)), 300))
                        fcntl.ioctl(master_fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
                    elif payload.get("type") == "input":
                        os.write(master_fd, payload.get("data", "").encode())
                except (ValueError, OSError, TypeError):
                    pass
        except WebSocketDisconnect:
            pass
        finally:
            if proc.poll() is None:
                proc.terminate()
            reader.cancel()
    finally:
        try:
            os.close(master_fd)
        except OSError:
            pass
